import AppKit
import Foundation
import Observation
import SparkGridCore
import UniformTypeIdentifiers

@Observable
@MainActor
final class SpreadsheetDocumentStore {
  var document = SpreadsheetDocument()
  /// Live grid view model for the open window; used by print and menu commands.
  var activeViewModel: SpreadsheetViewModel?

  /// The window's view model. Created once and kept across dirty and title updates.
  func attachedViewModel() -> SpreadsheetViewModel {
    if let activeViewModel { return activeViewModel }
    let created = SpreadsheetViewModel(workbook: document.workbook)
    activeViewModel = created
    return created
  }
  var fileURL: URL? {
    didSet {
      if !isFollowingMove { viewIdentity = fileURL?.absoluteString ?? "untitled" }
    }
  }
  /// What the window's grid is built for: the file as loaded or saved as. A rename or move from
  /// the title bar keeps it, so the grid, selection and scroll stay as they are.
  private(set) var viewIdentity = "untitled"
  @ObservationIgnored private var isFollowingMove = false
  @ObservationIgnored private var recoveryWriteInFlight = false
  @ObservationIgnored private var recoveryNeedsRewrite = false
  /// Main-thread hook once the active sheet can be drawn. The other sheets may still be loading.
  var onActiveSheetReady: ((Workbook) -> Void)?
  /// True while sheets after the active one are still being read. Edits stay on the grid.
  private(set) var isLoadingRemainder = false
  /// A big CSV being read in the background, or nil.
  @ObservationIgnored private var opening: OpeningState?
  /// How much of a big CSV has been read, 0 to 1, while it is read; nil otherwise.
  private(set) var openingFraction: Double?
  /// Shown over the grid until closed, such as when a CSV had more rows than a sheet holds.
  var openingNotice: String?
  /// Bumped when a file load or new document replaces the workbook. Not an edit.
  private(set) var externalWorkbookToken: UInt64 = 0
  private(set) var isDirty = false
  private(set) var isAutosaving = false
  /// The write in flight is calculating every formula first (a big workbook after a sort, a moved
  /// block or an Undo of a whole step), so its file keeps results. The toolbar shows a spinner.
  private(set) var isCalculatingForSave = false
  /// Set while the save a close or Quit asked for is made: it leaves stale results out rather
  /// than calculating them, so quitting is not held up.
  private var savingToClose = false
  /// When autosave last kept a version, and the file whose opened state is already kept.
  private var lastVersionKept: Date?
  private var keptOpenedVersionFor: URL?

  /// Edits since the last load, save, or new document. Not a content hash.
  private var changeCount: UInt64 = 0
  private var savedChangeCount: UInt64 = 0
  /// Grid whose `editStamp` has been adopted. A replacement grid is a new baseline.
  private weak var observedViewModel: SpreadsheetViewModel?
  private var observedEditStamp: UInt64 = 0
  private var autosaveTask: Task<Void, Never>?
  private var isForceClosing = false
  /// Export and file write already running off the current frame.
  private var saveInFlight = false
  private var inFlightChangeCount: UInt64 = 0
  private var inFlightWorkbookToken: UInt64 = 0
  private var queuedSave: WorkbookSaveSnapshot?
  private var queuedSaveReportsErrors = false
  /// Quit asked to terminate while a save was still writing.
  private var waitingToTerminate = false
  /// Set while quitting waits on this window's save: called when it is written, with whether it
  /// was. Quitting waits for every window, so the app replies once all have finished.
  var onTerminationSaveFinished: ((Bool) -> Void)?
  /// Close asked to dismiss this window once the save in flight finishes.
  private weak var windowWaitingForSave: NSWindow?
  /// Close or Quit is waiting for a save to finish writing; the window says so.
  var isSavingBeforeClosing: Bool { waitingToTerminate || windowWaitingForSave != nil }
  /// Quit delivers `applicationShouldTerminate` and `windowShouldClose` for the same close.
  /// The second call reuses this answer so the save prompt appears once.
  private var answeredCloseAttempt: Bool?
  #if DEBUG
    /// BugBash sets this to count the save prompt without a modal alert.
    var unsavedPromptTestAnswer: UnsavedPromptTestAnswer?
    private(set) var unsavedPromptCount = 0

    enum UnsavedPromptTestAnswer {
      case save, discard, cancel
    }
  #endif

  /// The start screen fills the window: when Spark Grid opens with no file (Settings can turn
  /// that off), and from File > New from Template. Opening anything hides it.
  var showsStartScreen = SpreadsheetDocumentStore.opensToStartScreen

  /// Whether a new store starts on the start screen: as Settings says, except in the automated
  /// runs (BugBash, the benchmark), which drive the grid. Opening a file at launch hides it.
  static var opensToStartScreen: Bool {
    let environment = ProcessInfo.processInfo.environment
    let automated =
      environment["SPARK_GRID_BENCHMARK"] == "1" || environment["SPARK_GRID_BUG_BASH"] == "1"
    return AppSettings.shared.showStartScreen && !automated
  }
  /// Shown over a workbook from the File menu, so Escape and Cancel go back to it.
  private(set) var startScreenReturnsToDocument = false

  var displayTitle: String {
    let base = titleName
    if showsStartScreen && !startScreenReturnsToDocument { return base }
    return isDirty ? "\(base) — Edited" : base
  }

  /// The window's name without "Edited".
  var titleName: String {
    if showsStartScreen && !startScreenReturnsToDocument { return "Spark Grid" }
    return fileURL?.lastPathComponent ?? importedName ?? String(localized: "Untitled")
  }

  /// The file was renamed or moved from the title bar (`WorkbookTitleDocument`): later saves go
  /// to its new place, and Open Recent lists it there.
  func fileWasMoved(to url: URL) {
    guard url != fileURL else { return }
    isFollowingMove = true
    fileURL = url
    isFollowingMove = false
    noteRecent(url)
  }

  var hasOpenFile: Bool { fileURL != nil }

  /// The name of a file opened from another format (a Numbers document): the workbook has no
  /// file of its own until it is saved, so saving never writes over the original.
  private(set) var importedName: String?

  nonisolated static func isNumbersFile(_ url: URL) -> Bool {
    url.pathExtension.lowercased() == "numbers"
  }

  nonisolated static func isODSFile(_ url: URL) -> Bool {
    url.pathExtension.lowercased() == "ods"
  }

  /// A file from another format: it opens as a new workbook, so saving never writes over it.
  nonisolated static func isImportedFile(_ url: URL) -> Bool {
    isNumbersFile(url) || isODSFile(url)
  }

  var hasMultipleSheets: Bool {
    document.workbook.sheets.count > 1
  }

  var isXLSXFile: Bool {
    guard let fileURL else { return false }
    return fileURL.pathExtension.lowercased() == "xlsx"
  }

  /// CSV and tab-separated text hold one sheet; .xlsx, .ods and a web page keep them all.
  nonisolated static func keepsOneSheet(_ url: URL) -> Bool {
    let ext = url.pathExtension.lowercased()
    return !["xlsx", "ods", "html", "htm"].contains(ext)
  }

  /// Formats Spark Grid writes but doesn't open as a workbook again: a web page keeps only what
  /// the cells show.
  nonisolated static func isExportOnly(_ url: URL) -> Bool {
    ["html", "htm"].contains(url.pathExtension.lowercased())
  }

  func showStartScreen() {
    startScreenReturnsToDocument = fileURL != nil || !document.workbook.isEffectivelyEmpty
    showsStartScreen = true
  }

  /// Escape or Cancel: back to the workbook behind it, or to the blank one Spark Grid opened with.
  func dismissStartScreen() {
    showsStartScreen = false
    startScreenReturnsToDocument = false
  }

  /// A template opens as a new workbook named after it ("Monthly Budget", as on iPad and in
  /// other apps; it was "Untitled" until 1.10), its dates counted from today. Nothing is on disk
  /// until Save, which suggests that name.
  func newDocument(from template: WorkbookTemplate) {
    guard replaceWithNewDocument(SpreadsheetDocument(workbook: template.makeWorkbook())) else {
      return
    }
    importedName = template.name
  }

  func newDocument() {
    replaceWithNewDocument(SpreadsheetDocument())
  }

  /// False when the person kept the workbook that was there.
  @discardableResult
  private func replaceWithNewDocument(_ new: SpreadsheetDocument) -> Bool {
    guard confirmReplaceCurrentDocument() else { return false }
    dismissStartScreen()
    document = new
    fileURL = nil
    importedName = nil
    externalWorkbookToken &+= 1
    markClean()
    isAutosaving = false
    isForceClosing = false
    let generation = fileURL
    DispatchQueue.main.async { [weak self] in
      guard let self, self.fileURL == generation else { return }
      self.markClean()
    }
    return true
  }

  /// Imports every sheet before returning. The first paint must not run while
  /// another sheet is still absent, or cross-sheet formulas show `#REF!` and a
  /// tile thread can read column offsets for the wrong sheet.
  func load(from url: URL, finishesInBackground: Bool = true, copyNamed: String? = nil) throws {
    guard confirmReplaceCurrentDocument() else { return }
    cancelOpening()
    // A big CSV shows its first rows while the rest is read (SpreadsheetDocumentStore+OpenCSV).
    if finishesInBackground, copyNamed == nil, Self.opensProgressively(url) {
      loadProgressively(from: url)
      return
    }
    let accessing = url.startAccessingSecurityScopedResource()
    defer {
      if accessing {
        url.stopAccessingSecurityScopedResource()
      }
    }

    let loading = WorkbookLoadingWindow(filename: url.lastPathComponent)
    var closedLoading = false
    func closeLoading() {
      if closedLoading { return }
      closedLoading = true
      loading.close()
    }
    defer { closeLoading() }
    RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))

    final class Box: @unchecked Sendable {
      var document: SpreadsheetDocument?
      var error: Error?
    }
    let box = Box()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      defer { group.leave() }
      do {
        box.document = try Self.readDocument(at: url)
      } catch {
        box.error = error
      }
    }
    while group.wait(timeout: .now()) == .timedOut {
      RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
    }
    if let error = box.error, box.document == nil {
      isLoadingRemainder = false
      throw error
    }
    guard let loaded = box.document else {
      isLoadingRemainder = false
      throw box.error ?? CocoaError(.fileReadUnknown)
    }
    isLoadingRemainder = false
    dismissStartScreen()
    document = loaded
    // A copy of an earlier version opens as a new workbook, as an imported file does, and so
    // does a CSV with more rows than a sheet holds, so a save can't drop the rest.
    let imported = Self.isImportedFile(url) || copyNamed != nil || loaded.openedTruncated
    openingNotice =
      loaded.openedTruncated
      ? String(
        localized:
          "Only the first \((loaded.workbook.activeSheet.maxPopulatedRow + 1).formatted()) rows of \u{201C}\(url.lastPathComponent)\u{201D} opened, the most a sheet holds. It opened as a new workbook, so saving leaves the file as it is."
      )
      : nil
    fileURL = imported ? nil : url
    importedName = imported ? (copyNamed ?? url.deletingPathExtension().lastPathComponent) : nil
    externalWorkbookToken &+= 1
    lastVersionKept = nil
    keptOpenedVersionFor = nil
    markClean()
    isAutosaving = false
    if copyNamed == nil { noteRecent(url) }
    onActiveSheetReady?(loaded.workbook)
    if copyNamed == nil {
      checkForUncalculatedFormulas(in: loaded.workbook, from: url, imported: imported)
    }
    let loadedURL: URL? = imported ? nil : url
    DispatchQueue.main.async { [weak self] in
      guard let self, self.fileURL == loadedURL else { return }
      self.markClean()
    }
  }

  // MARK: Opening a big CSV (see SpreadsheetDocumentStore+OpenCSV.swift)

  struct OpeningState {
    let id: UUID
    let url: URL
    let cancel: OpeningCancel
    let loadingWindow: WorkbookLoadingWindow
    let before: StateBeforeOpening
    let accessingSecurityScope: Bool
    var showedEarlyRows = false
    var changeCount: UInt64 = 0
    var savedChangeCount: UInt64 = 0
    var wasDirty = false
  }

  /// True from the start of an open until the whole file is in, or the open is cancelled.
  var isOpening: Bool { openingFraction != nil }

  func beginOpening(_ state: OpeningState) {
    var state = state
    state.changeCount = changeCount
    state.savedChangeCount = savedChangeCount
    state.wasDirty = isDirty
    opening = state
    openingFraction = 0
    openingNotice = nil
    // Blocks edits and saves from now on: the window's workbook is about to be replaced.
    isLoadingRemainder = true
  }

  func openingDidProgress(_ id: UUID, done: Int, total: Int) {
    guard let state = opening, state.id == id else { return }
    openingFraction = total > 0 ? min(1, Double(done) / Double(total)) : 1
    state.loadingWindow.update(done: done, total: total)
  }

  /// The rows read so far, shown read-only. The first time, the progress window gives way to
  /// the progress shown over the grid.
  func openingShowsEarlyRows(_ id: UUID, _ workbook: Workbook, rows: Int) {
    guard var state = opening, state.id == id, !state.cancel.isCancelled else { return }
    _ = rows
    if !state.showedEarlyRows {
      state.showedEarlyRows = true
      opening = state
      state.loadingWindow.close()
      dismissStartScreen()
      importedName = nil
      // The title and the grid's identity; saving still waits for the whole file.
      fileURL = state.url
    }
    document = SpreadsheetDocument(workbook: workbook)
    externalWorkbookToken &+= 1
    markClean()
  }

  func openingFinished(
    _ id: UUID, outcome: Result<CSVImportResult, Error>, workbook: Workbook?
  ) {
    guard let state = opening, state.id == id else { return }
    opening = nil
    openingFraction = nil
    state.loadingWindow.close()
    defer {
      if state.accessingSecurityScope { state.url.stopAccessingSecurityScopedResource() }
    }
    let result: CSVImportResult
    switch outcome {
    case .failure(let error):
      putBack(state)
      let alert = NSAlert()
      alert.messageText = String(
        localized: "Couldn\u{2019}t Open \u{201C}\(state.url.lastPathComponent)\u{201D}")
      alert.informativeText = error.localizedDescription
      alert.alertStyle = .warning
      alert.runModal()
      return
    case .success(let read):
      result = read
    }
    guard let workbook, !result.cancelled else {
      putBack(state)
      return
    }
    isLoadingRemainder = false
    dismissStartScreen()
    document = SpreadsheetDocument(workbook: workbook)
    let name = state.url.deletingPathExtension().lastPathComponent
    if result.truncated {
      // Only part of the file is here, so it opens as a new workbook: Save can never write
      // fewer rows over the original.
      isFollowingMove = true
      fileURL = nil
      isFollowingMove = false
      importedName = name
      openingNotice =
        String(
          localized:
            "Only the first \(result.rowsRead.formatted()) rows of \u{201C}\(state.url.lastPathComponent)\u{201D} opened, the most a sheet holds. It opened as a new workbook, so saving leaves the file as it is."
        )
    } else {
      if fileURL != state.url {
        fileURL = state.url
      }
      importedName = nil
    }
    externalWorkbookToken &+= 1
    lastVersionKept = nil
    keptOpenedVersionFor = nil
    markClean()
    isAutosaving = false
    noteRecent(state.url)
    onActiveSheetReady?(workbook)
    checkForUncalculatedFormulas(in: workbook, from: state.url, imported: result.truncated)
    let loadedURL = fileURL
    DispatchQueue.main.async { [weak self] in
      guard let self, self.fileURL == loadedURL else { return }
      self.markClean()
    }
  }

  /// Cancel in the progress window or over the grid: stops reading and puts the window back
  /// as it was, with no alert.
  func cancelOpening() {
    guard let state = opening else { return }
    state.cancel.cancel()
    opening = nil
    openingFraction = nil
    state.loadingWindow.close()
    if state.accessingSecurityScope { state.url.stopAccessingSecurityScopedResource() }
    putBack(state)
  }

  private func putBack(_ state: OpeningState) {
    isLoadingRemainder = false
    guard state.showedEarlyRows else { return }
    let before = state.before
    document = before.document
    fileURL = before.fileURL
    importedName = before.importedName
    showsStartScreen = before.showsStartScreen
    startScreenReturnsToDocument = before.startScreenReturnsToDocument
    externalWorkbookToken &+= 1
    markClean()
    changeCount = state.changeCount
    savedChangeCount = state.savedChangeCount
    isDirty = state.wasDirty
  }

  /// The workbook in a file Spark Grid opens: a workbook, a CSV, a Numbers document or an
  /// OpenDocument spreadsheet. Off
  /// the main thread, as opening and Shortcuts read files.
  nonisolated static func readDocument(at url: URL) throws -> SpreadsheetDocument {
    if isNumbersFile(url) {
      return SpreadsheetDocument(workbook: try NumbersImporter.importWorkbook(from: url))
    }
    if isODSFile(url) {
      return SpreadsheetDocument(workbook: try ODSImporter.importWorkbook(from: url))
    }
    // The first four bytes say whether it is a zip, so a CSV is never read whole just to check.
    let ext = url.pathExtension.lowercased()
    if ext == "xlsx" || ext == "xlsm" || startsLikeZip(url) {
      return SpreadsheetDocument(
        workbook: try XLSXCodec.importWorkbook(from: Data(contentsOf: url)))
    }
    return try SpreadsheetDocument.load(from: url)
  }

  /// The first four bytes, read without reading the whole file.
  nonisolated static func startsLikeZip(_ url: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    let head = (try? handle.read(upToCount: 4)) ?? Data()
    return head.starts(with: [0x50, 0x4B, 0x03, 0x04])
      || head.starts(with: [0x50, 0x4B, 0x05, 0x06])
  }

  /// Copies the workbook and starts the write. The window returns before the export finishes.
  func save(to url: URL? = nil) throws {
    guard let snapshot = makeSaveSnapshot(to: url) else { return }
    enqueueBackgroundWrite(snapshot, reportErrors: true)
  }

  /// Direct workbook writes that do not go through the live grid (tests).
  func noteEdit() {
    changeCount &+= 1
    isDirty = true
    scheduleCrashRecovery()
  }

  func documentDidChange() {
    adoptAttachedEdits()
    let dirty = computeDirtyState()
    guard dirty != isDirty else { return }
    isDirty = dirty
  }

  func autosaveIfNeeded() {
    guard AppSettings.shared.autosaveEnabled, fileURL != nil, isDirty, !isLoadingRemainder
    else { return }
    performAutosave()
  }

  /// Quit and the last window. A save already in flight keeps the process until the file is written.
  func terminationReply() -> NSApplication.TerminateReply {
    guard attemptClose() else { return .terminateCancel }
    cancelOpening()
    if saveInFlight || queuedSave != nil, !discardsPendingAutosave {
      waitingToTerminate = true
      return .terminateLater
    }
    return .terminateNow
  }

  /// The close button stays interactive while an export finishes, then dismisses the window.
  /// Quit already deferred termination, so that close may proceed without waiting on this frame.
  func allowWindowToClose(_ window: NSWindow) -> Bool {
    guard attemptClose() else { return false }
    cancelOpening()
    if waitingToTerminate { return true }
    if saveInFlight || queuedSave != nil, !discardsPendingAutosave {
      windowWaitingForSave = window
      return false
    }
    return true
  }

  /// Don't Save was chosen and only an autosave is running. Quitting does not wait for it: the
  /// write is atomic, so a stopped autosave leaves the last complete save on disk.
  private var discardsPendingAutosave: Bool {
    isForceClosing && isAutosaving && queuedSave == nil
  }

  /// Prompts to save when closing with unsaved changes. Returns whether the app may close.
  /// A second call in the same quit reuses the first answer instead of asking again.
  @discardableResult
  func attemptClose() -> Bool {
    if isForceClosing { return true }
    if let answeredCloseAttempt { return answeredCloseAttempt }
    let allowed: Bool
    switch askToSaveUnsavedChanges() {
    case nil:
      allowed = true
    case .save:
      savingToClose = true
      allowed = saveInteractively()
      savingToClose = false
    case .discard:
      isForceClosing = true
      allowed = true
    case .cancel:
      allowed = false
    }
    answeredCloseAttempt = allowed
    DispatchQueue.main.async { [weak self] in
      self?.answeredCloseAttempt = nil
    }
    return allowed
  }

  @discardableResult
  func saveInteractively() -> Bool {
    SpreadsheetEditorFlush.commitForSave(
      in: WorkbookWindows.shared.window(of: self), viewModel: activeViewModel)
    if fileURL == nil && document.workbook.isEffectivelyEmpty {
      return true
    }

    if let url = fileURL {
      if Self.keepsOneSheet(url), hasMultipleSheets, !confirmActiveSheetOnlySave() {
        return false
      }
      do {
        try save(to: url)
        return true
      } catch {
        presentSaveError(error)
        return false
      }
    }

    let panel = NSSavePanel()
    panel.allowedContentTypes = [
      .spreadsheetML, .openDocumentSpreadsheet, .commaSeparatedText, .tabSeparatedText, .html,
    ]
    panel.nameFieldStringValue = suggestedSaveFilename()
    panel.canCreateDirectories = true
    panel.allowsOtherFileTypes = false
    panel.isExtensionHidden = false
    panel.title = String(localized: "Save Spreadsheet")
    if #available(macOS 15.0, *) {
      // A Format menu with .xlsx, .ods and CSV, so the choice shows (1.7).
      panel.showsContentTypes = true
    }
    panel.message =
      String(
        localized:
          "Excel Workbook (.xlsx) and OpenDocument (.ods) keep all sheets. CSV and tab-separated text keep the active sheet. A web page (.html) shows every sheet as it looks, for reading."
      )
    guard panel.runModal() == .OK, let url = panel.url else { return false }

    if Self.keepsOneSheet(url), hasMultipleSheets, !confirmActiveSheetOnlySave() {
      return false
    }

    do {
      try save(to: url)
      return true
    } catch {
      presentSaveError(error)
      return false
    }
  }

  func restartAutosave() {
    autosaveTask?.cancel()
    autosaveTask = nil
    guard AppSettings.shared.autosaveEnabled else { return }

    autosaveTask = Task { [weak self] in
      while !Task.isCancelled {
        let interval = max(5, AppSettings.shared.autosaveIntervalSeconds)
        try? await Task.sleep(for: .seconds(interval))
        guard !Task.isCancelled else { return }
        await self?.performAutosave()
      }
    }
  }

  func stopAutosave() {
    autosaveTask?.cancel()
    autosaveTask = nil
  }

  // MARK: - Private

  private enum UnsavedChangesChoice {
    case save
    case discard
    case cancel
  }

  /// Same dialog quit uses. Nil when there is nothing unsaved.
  /// An in-progress cell edit is committed first so it counts as a change.
  private func askToSaveUnsavedChanges() -> UnsavedChangesChoice? {
    SpreadsheetEditorFlush.commitForSave(
      in: WorkbookWindows.shared.window(of: self), viewModel: activeViewModel)
    if let viewModel = activeViewModel {
      viewModel.syncAutoFilterToActiveSheet()
      document.workbook = viewModel.workbook
    }
    documentDidChange()
    guard isDirty, !unfinishedSaveCoversCurrentChanges() else { return nil }
    return promptForUnsavedChanges()
  }

  /// New, Open, and a Finder open. Cancel leaves the current workbook in place.
  private func confirmReplaceCurrentDocument() -> Bool {
    if isForceClosing { return true }
    switch askToSaveUnsavedChanges() {
    case nil, .discard:
      return true
    case .save:
      return saveInteractively()
    case .cancel:
      return false
    }
  }

  private func promptForUnsavedChanges() -> UnsavedChangesChoice {
    #if DEBUG
      unsavedPromptCount += 1
      if let unsavedPromptTestAnswer {
        switch unsavedPromptTestAnswer {
        case .save: return .save
        case .discard: return .discard
        case .cancel: return .cancel
        }
      }
    #endif
    let alert = NSAlert()
    alert.messageText = String(localized: "Do you want to save the changes you made?")
    let documentName = fileURL?.lastPathComponent ?? String(localized: "Untitled")
    alert.informativeText = String(
      localized: "Your changes to \"\(documentName)\" will be lost if you don't save.")
    alert.alertStyle = .warning
    alert.addButton(withTitle: String(localized: "Save"))
    alert.addButton(withTitle: String(localized: "Don't Save"))
    alert.addButton(withTitle: String(localized: "Cancel"))

    switch alert.runModal() {
    case .alertFirstButtonReturn:
      return .save
    case .alertSecondButtonReturn:
      return .discard
    default:
      return .cancel
    }
  }

  private func performAutosave() {
    guard AppSettings.shared.autosaveEnabled, fileURL != nil, isDirty, !isAutosaving else { return }
    guard !saveInFlight, queuedSave == nil else { return }
    guard let snapshot = makeSaveSnapshot(to: nil) else { return }
    enqueueBackgroundWrite(snapshot, reportErrors: false)
  }

  // MARK: Share

  /// What File ▸ Share sends: the workbook as it is now, unsaved edits included, under the
  /// document's name. A CSV document is shared as CSV; anything else, a Numbers document
  /// included, as .xlsx.
  struct ShareCopy: Sendable {
    var workbook: Workbook
    var formulaStamp: FormulaSaveStamp
    var filename: String
    var csv: Bool
    /// The saved file, when it already holds everything: copied rather than written again,
    /// which for a large workbook is the difference between a moment and many seconds.
    var savedFile: URL?
  }

  /// Nothing to share: a new window with nothing typed in it.
  var canShare: Bool {
    !showsStartScreen
      && (fileURL != nil || importedName != nil || !document.workbook.isEffectivelyEmpty)
  }

  /// A CSV document is shared as CSV.
  var sharesAsCSV: Bool { fileURL?.pathExtension.lowercased() == "csv" }

  /// The name the shared file gets, shown in the share preview.
  var shareFilename: String {
    let csv = sharesAsCSV
    let base =
      fileURL?.deletingPathExtension().lastPathComponent ?? importedName
      ?? document.workbook.activeSheet.name
    return base + (csv ? ".csv" : ".xlsx")
  }

  func shareCopy() -> ShareCopy {
    SpreadsheetEditorFlush.commitForSave(
      in: WorkbookWindows.shared.window(of: self), viewModel: activeViewModel)
    if let viewModel = activeViewModel {
      viewModel.syncAutoFilterToActiveSheet()
      document.workbook = viewModel.workbook
    }
    documentDidChange()
    let unchanged = !isDirty && !saveInFlight && queuedSave == nil
    return ShareCopy(
      workbook: document.workbook,
      formulaStamp: activeViewModel?.formulaEngine.formulaSaveStamp() ?? .empty,
      filename: shareFilename,
      csv: sharesAsCSV,
      savedFile: unchanged ? fileURL : nil)
  }

  /// Writes the copy in a folder of its own in the app's temporary folder. Copies from earlier
  /// shares are removed after a day, once whatever they were sent with has long finished.
  nonisolated static func writeShareCopy(_ copy: ShareCopy) throws -> URL {
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appendingPathComponent("Shared", isDirectory: true)
    if let old = try? fileManager.contentsOfDirectory(
      at: root, includingPropertiesForKeys: [.creationDateKey])
    {
      for folder in old {
        let created = (try? folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate
        if let created, created < Date().addingTimeInterval(-86_400) {
          try? fileManager.removeItem(at: folder)
        }
      }
    }
    let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(copy.filename)
    if let saved = copy.savedFile {
      let accessing = saved.startAccessingSecurityScopedResource()
      defer { if accessing { saved.stopAccessingSecurityScopedResource() } }
      if (try? fileManager.copyItem(at: saved, to: url)) != nil { return url }
    }
    if copy.csv {
      let workbook = FormulaCacheWriter.prepare(copy.workbook, stamp: copy.formulaStamp)
      try CSVCodec.exportCSV(from: workbook.activeSheet)
        .write(to: url, atomically: true, encoding: .utf8)
    } else {
      let workbook = FormulaCacheWriter.prepare(copy.workbook, stamp: copy.formulaStamp)
      try XLSXCodec.exportWorkbook(workbook, includeFormulaCaches: true)
        .write(to: url, options: .atomic)
    }
    return url
  }

  /// Workbook copy taken on the main thread. Export and the file write run elsewhere.
  private struct WorkbookSaveSnapshot: Sendable {
    var workbook: Workbook
    var destination: URL
    var xlsx: Bool
    var ods = false
    var changeCount: UInt64
    var workbookToken: UInt64
    var accessingSecurityScope: Bool
    var formulaStamp: FormulaSaveStamp
    /// Keep the file as it was before this write (the first save after opening) and after it.
    var keepsPreviousVersion = false
    var keepsVersion = false
  }

  private func makeSaveSnapshot(to url: URL?) -> WorkbookSaveSnapshot? {
    // Half a file is never written anywhere, over the original least of all.
    if isLoadingRemainder { return nil }
    if let viewModel = activeViewModel {
      viewModel.syncAutoFilterToActiveSheet()
      document.workbook = viewModel.workbook
    }
    documentDidChange()
    let destination = url ?? fileURL
    guard let destination else { return nil }
    let accessing = destination.startAccessingSecurityScopedResource()
    var stamp = activeViewModel?.formulaEngine.formulaSaveStamp() ?? .empty
    // Results made stale by a sort or a moved block are calculated as the file is written, also
    // above 40,000 formulas, except for the save a close or Quit asked for.
    stamp.calculatesAboveLimit = !savingToClose
    return WorkbookSaveSnapshot(
      workbook: document.workbook,
      destination: destination,
      xlsx: destination.pathExtension.lowercased() == "xlsx",
      ods: destination.pathExtension.lowercased() == "ods",
      changeCount: changeCount,
      workbookToken: externalWorkbookToken,
      accessingSecurityScope: accessing,
      formulaStamp: stamp
    )
  }

  /// One write at a time. A newer save replaces the queued snapshot; the window does not wait.
  private func enqueueBackgroundWrite(_ snapshot: WorkbookSaveSnapshot, reportErrors: Bool) {
    if saveInFlight {
      if let queuedSave, queuedSave.accessingSecurityScope {
        queuedSave.destination.stopAccessingSecurityScopedResource()
      }
      queuedSave = snapshot
      queuedSaveReportsErrors = reportErrors
      return
    }
    beginBackgroundWrite(snapshot, reportErrors: reportErrors)
  }

  private func beginBackgroundWrite(_ snapshot: WorkbookSaveSnapshot, reportErrors: Bool) {
    var snapshot = snapshot
    let now = Date()
    snapshot.keepsVersion =
      reportErrors
      || lastVersionKept.map { now.timeIntervalSince($0) >= WorkbookVersions.autosaveInterval }
        ?? true
    snapshot.keepsPreviousVersion = keptOpenedVersionFor != snapshot.destination
    let exportOnly = Self.isExportOnly(snapshot.destination)
    if !AppSettings.shared.keepVersions || exportOnly {
      snapshot.keepsVersion = false
      snapshot.keepsPreviousVersion = false
    }
    if snapshot.keepsVersion { lastVersionKept = now }
    if !exportOnly { keptOpenedVersionFor = snapshot.destination }
    saveInFlight = true
    inFlightChangeCount = snapshot.changeCount
    inFlightWorkbookToken = snapshot.workbookToken
    if !reportErrors {
      isAutosaving = true
    }
    isCalculatingForSave =
      snapshot.formulaStamp.recalculateAllFormulas && snapshot.formulaStamp.calculatesAboveLimit
      && (snapshot.xlsx || snapshot.ods)
    let destination = snapshot.destination
    let generation = snapshot.changeCount
    let workbookToken = snapshot.workbookToken
    let accessingSecurityScope = snapshot.accessingSecurityScope
    Task.detached(priority: reportErrors ? .userInitiated : .utility) {
      var failure: String?
      do {
        try SpreadsheetDocumentStore.write(snapshot)
      } catch {
        failure = error.localizedDescription
      }
      let message = failure
      await MainActor.run { [weak self] in
        guard let self else {
          if accessingSecurityScope {
            destination.stopAccessingSecurityScopedResource()
          }
          return
        }
        self.finishBackgroundWrite(
          destination: destination,
          generation: generation,
          workbookToken: workbookToken,
          accessingSecurityScope: accessingSecurityScope,
          reportErrors: reportErrors,
          failure: message
        )
      }
    }
  }

  private func finishBackgroundWrite(
    destination: URL,
    generation: UInt64,
    workbookToken: UInt64,
    accessingSecurityScope: Bool,
    reportErrors: Bool,
    failure: String?
  ) {
    if accessingSecurityScope {
      destination.stopAccessingSecurityScopedResource()
    }
    let stillThisDocument = externalWorkbookToken == workbookToken
    let superseded = queuedSave != nil
    if let failure {
      if !superseded, reportErrors || waitingToTerminate || windowWaitingForSave != nil {
        presentSaveError(
          NSError(
            domain: "SparkGridSave",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: failure]
          ))
      }
    } else if stillThisDocument, !superseded, Self.isExportOnly(destination) {
      // A web page is a copy to read: the window keeps its own file and unsaved changes, so
      // the next Save doesn't write HTML in place of the workbook. Not in Open Recent either:
      // Spark Grid doesn't open web pages.
    } else if stillThisDocument, !superseded {
      fileURL = destination
      importedName = nil
      if changeCount == generation {
        markClean()
      }
      noteRecent(destination)
    }
    saveInFlight = false
    isCalculatingForSave = false
    if !reportErrors {
      isAutosaving = false
    }
    if let next = queuedSave {
      let report = queuedSaveReportsErrors
      queuedSave = nil
      beginBackgroundWrite(next, reportErrors: report)
      return
    }
    let savedCurrentDocument = failure == nil && !isDirty
    if waitingToTerminate {
      waitingToTerminate = false
      windowWaitingForSave = nil
      if let finished = onTerminationSaveFinished {
        onTerminationSaveFinished = nil
        finished(savedCurrentDocument)
      } else {
        NSApp.reply(toApplicationShouldTerminate: savedCurrentDocument)
      }
      return
    }
    if let window = windowWaitingForSave {
      windowWaitingForSave = nil
      if savedCurrentDocument {
        window.close()
      }
    }
  }

  /// True when the snapshot already running includes every edit now in the document.
  private func unfinishedSaveCoversCurrentChanges() -> Bool {
    let token = externalWorkbookToken
    if saveInFlight, inFlightChangeCount == changeCount, inFlightWorkbookToken == token {
      return true
    }
    if let queuedSave, queuedSave.changeCount == changeCount, queuedSave.workbookToken == token {
      return true
    }
    return false
  }

  nonisolated private static func write(_ snapshot: WorkbookSaveSnapshot) throws {
    try BackgroundWriteGuard.requireBackgroundThread()
    if snapshot.keepsPreviousVersion {
      WorkbookVersions.keep(snapshot.destination, unlessAlreadyKept: true)
    }
    defer { if snapshot.keepsVersion { WorkbookVersions.keep(snapshot.destination) } }
    if snapshot.xlsx {
      let workbook = FormulaCacheWriter.prepare(
        snapshot.workbook, stamp: snapshot.formulaStamp)
      let data = try XLSXCodec.exportWorkbook(workbook, includeFormulaCaches: true)
      try data.write(to: snapshot.destination, options: .atomic)
    } else if snapshot.ods {
      let workbook = FormulaCacheWriter.prepare(
        snapshot.workbook, stamp: snapshot.formulaStamp)
      try ODSExporter.exportWorkbook(workbook).write(to: snapshot.destination, options: .atomic)
    } else if isExportOnly(snapshot.destination) {
      let workbook = FormulaCacheWriter.prepare(
        snapshot.workbook, stamp: snapshot.formulaStamp)
      let title = snapshot.destination.deletingPathExtension().lastPathComponent
      try HTMLExporter.export(workbook, title: title)
        .write(to: snapshot.destination, atomically: true, encoding: .utf8)
    } else if ["tsv", "tab", "txt"].contains(snapshot.destination.pathExtension.lowercased()) {
      let workbook = FormulaCacheWriter.prepare(snapshot.workbook, stamp: snapshot.formulaStamp)
      let text = CSVCodec.exportTSV(from: workbook.activeSheet)
      try text.write(to: snapshot.destination, atomically: true, encoding: .utf8)
    } else {
      let workbook = FormulaCacheWriter.prepare(snapshot.workbook, stamp: snapshot.formulaStamp)
      let csv = CSVCodec.exportCSV(from: workbook.activeSheet)
      try csv.write(to: snapshot.destination, atomically: true, encoding: .utf8)
    }
  }

  private func markClean() {
    if let viewModel = activeViewModel {
      observedViewModel = viewModel
      observedEditStamp = viewModel.editStamp
    }
    changeCount = 0
    savedChangeCount = 0
    isDirty = false
  }

  /// Counts edit-stamp movement on the attached grid. A new grid is a baseline, not an edit.
  private func adoptAttachedEdits() {
    guard let viewModel = activeViewModel else { return }
    if observedViewModel !== viewModel {
      observedViewModel = viewModel
      observedEditStamp = viewModel.editStamp
      return
    }
    let stamp = viewModel.editStamp
    guard stamp != observedEditStamp else { return }
    if stamp > observedEditStamp {
      changeCount &+= stamp - observedEditStamp
    } else {
      changeCount &+= 1
    }
    observedEditStamp = stamp
    scheduleCrashRecovery()
  }

  private func computeDirtyState() -> Bool {
    changeCount != savedChangeCount
  }

  private var recoveryTask: Task<Void, Never>?

  /// Writes a recovery copy off the main thread after edits. A clean quit deletes it.
  private func scheduleCrashRecovery() {
    if ProcessInfo.processInfo.environment["SPARK_GRID_BENCHMARK"] == "1" { return }
    recoveryTask?.cancel()
    recoveryTask = Task { @MainActor in
      try? await Task.sleep(nanoseconds: 2_000_000_000)
      guard !Task.isCancelled else { return }
      if let viewModel = activeViewModel {
        viewModel.syncAutoFilterToActiveSheet()
        document.workbook = viewModel.workbook
      }
      // One recovery write at a time. Cancelling this task does not stop a write already
      // running, so edits used to stack several full recalculations at once.
      guard !recoveryWriteInFlight else {
        recoveryNeedsRewrite = true
        return
      }
      recoveryWriteInFlight = true
      let workbook = document.workbook
      let stamp = activeViewModel?.formulaEngine.formulaSaveStamp() ?? .empty
      let path = fileURL?.path
      let directory = CrashRecoveryStore.defaultDirectory()
      await Task.detached(priority: .utility) {
        // The copy only has to bring the cells back. When every result is stale (after a sort),
        // recalculating takes seconds to minutes, so the results are left out and a restore
        // calculates them.
        let prepared =
          stamp.recalculateAllFormulas
          ? FormulaCacheWriter.withoutFormulaResults(workbook)
          : FormulaCacheWriter.prepare(workbook, stamp: stamp)
        try? CrashRecoveryStore.write(workbook: prepared, documentPath: path, in: directory)
      }.value
      recoveryWriteInFlight = false
      if recoveryNeedsRewrite {
        recoveryNeedsRewrite = false
        scheduleCrashRecovery()
      }
    }
  }

  func restoreCrashRecovery() throws {
    let loaded = try CrashRecoveryStore.load()
    dismissStartScreen()
    document = SpreadsheetDocument(workbook: loaded.workbook)
    if let path = loaded.documentPath {
      let url = URL(fileURLWithPath: path)
      if FileManager.default.fileExists(atPath: url.path) {
        fileURL = url
        importedName = nil
      }
    }
    externalWorkbookToken &+= 1
    markClean()
  }

  private func noteRecent(_ url: URL) {
    NSDocumentController.shared.noteNewRecentDocumentURL(url)
  }

  private func suggestedSaveFilename() -> String {
    if let fileURL {
      return fileURL.lastPathComponent
    }
    if let importedName { return "\(importedName).xlsx" }
    let sheetName = document.workbook.activeSheet.name
    return "\(sheetName).xlsx"
  }

  private func confirmActiveSheetOnlySave() -> Bool {
    let sheetName = document.workbook.activeSheet.name
    let alert = NSAlert()
    alert.messageText = String(localized: "Save Active Sheet Only?")
    alert.informativeText =
      String(
        localized:
          "CSV files contain one sheet. Only \"\(sheetName)\" will be saved; other sheets in this workbook won't be included."
      )
    alert.alertStyle = .informational
    alert.addButton(withTitle: String(localized: "Save"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    return alert.runModal() == .alertFirstButtonReturn
  }

  private func presentOpenError(_ error: Error) {
    let alert = NSAlert()
    alert.messageText = String(localized: "Couldn't Open Spreadsheet")
    alert.informativeText = error.localizedDescription
    alert.alertStyle = .warning
    alert.runModal()
  }

  private func presentSaveError(_ error: Error) {
    let alert = NSAlert()
    alert.messageText = String(localized: "Couldn't Save Spreadsheet")
    alert.informativeText = error.localizedDescription
    alert.alertStyle = .warning
    alert.runModal()
  }
}

/// Shown on the main thread while a file is read off it. A big CSV's window has a progress bar,
/// how many megabytes are read and Cancel; others just spin.
final class WorkbookLoadingWindow {
  private var window: NSWindow?
  private var bar: NSProgressIndicator?
  private var detail: NSTextField?
  private let onCancel: (() -> Void)?

  init(filename: String, onCancel: (() -> Void)? = nil) {
    self.onCancel = onCancel
    let tall = onCancel != nil
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: tall ? 112 : 64))
    let label = NSTextField(labelWithString: String(localized: "Opening \(filename)\u{2026}"))
    label.lineBreakMode = .byTruncatingMiddle
    label.font = SparkBrandFonts.body(size: 13, weight: 500)
    label.textColor = SparkTheme.label
    content.addSubview(label)
    if tall {
      label.frame = NSRect(x: 18, y: 78, width: 344, height: 20)
      let bar = NSProgressIndicator(frame: NSRect(x: 18, y: 54, width: 344, height: 16))
      bar.style = .bar
      bar.isIndeterminate = false
      bar.minValue = 0
      bar.maxValue = 1
      content.addSubview(bar)
      self.bar = bar
      let detail = NSTextField(labelWithString: "")
      detail.frame = NSRect(x: 18, y: 18, width: 250, height: 18)
      detail.font = SparkBrandFonts.body(size: 11, weight: 400)
      detail.textColor = .secondaryLabelColor
      content.addSubview(detail)
      self.detail = detail
      let cancel = NSButton(title: "Cancel", target: nil, action: nil)
      cancel.frame = NSRect(x: 274, y: 12, width: 92, height: 28)
      cancel.bezelStyle = .rounded
      cancel.keyEquivalent = "\u{1b}"
      cancel.target = self
      cancel.action = #selector(cancelPressed)
      content.addSubview(cancel)
    } else {
      let spinner = NSProgressIndicator(frame: NSRect(x: 18, y: 22, width: 20, height: 20))
      spinner.style = .spinning
      spinner.controlSize = .small
      spinner.startAnimation(nil)
      content.addSubview(spinner)
      label.frame = NSRect(x: 48, y: 22, width: 312, height: 20)
    }

    let panel = NSWindow(
      contentRect: content.frame,
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    panel.title = String(localized: "Opening")
    panel.titlebarAppearsTransparent = true
    panel.backgroundColor = SparkTheme.chrome
    panel.contentView = content
    panel.isReleasedWhenClosed = false
    panel.center()
    panel.orderFrontRegardless()
    panel.displayIfNeeded()
    window = panel
  }

  /// "12.5 of 1,024 MB" under the bar.
  func update(done: Int, total: Int) {
    guard total > 0 else { return }
    bar?.doubleValue = min(1, Double(done) / Double(total))
    detail?.stringValue = Self.megabytes(done: done, total: total)
  }

  static func megabytes(done: Int, total: Int) -> String {
    let megabyte = 1_048_576.0
    let style = FloatingPointFormatStyle<Double>.number.precision(
      .fractionLength(total >= 100 * 1_048_576 ? 0 : 1))
    return
      "\((Double(done) / megabyte).formatted(style)) of \((Double(total) / megabyte).formatted(style)) MB"
  }

  @objc private func cancelPressed() {
    onCancel?()
  }

  func close() {
    window?.orderOut(nil)
    window?.close()
    window = nil
  }
}
