import AppKit
import SparkGridCore
import SwiftUI

/// Intercepts `print:` in the responder chain for SwiftUI apps that don't adopt NSDocument printing.
private final class PrintingResponder: NSResponder {
  weak var appDelegate: SparkGridAppDelegate?

  @objc func print(_ sender: Any?) {
    appDelegate?.printDocument(sender)
  }
}

private struct SparkGridAppDelegateKey: EnvironmentKey {
  static let defaultValue: SparkGridAppDelegate? = nil
}

extension EnvironmentValues {
  var sparkGridAppDelegate: SparkGridAppDelegate? {
    get { self[SparkGridAppDelegateKey.self] }
    set { self[SparkGridAppDelegateKey.self] = newValue }
  }
}

final class SparkGridAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  static weak var current: SparkGridAppDelegate?
  /// The front workbook window's document.
  var documentStore: SpreadsheetDocumentStore? { WorkbookWindows.shared.frontStore }
  var spreadsheetViewModel: SpreadsheetViewModel?
  /// Files asked for before any workbook window was up.
  private var pendingOpenURLs: [URL] = []
  private var offeredCrashRecovery = false

  private var printingResponder: PrintingResponder?
  private var printKeyMonitor: Any?
  private var saveKeyMonitor: Any?
  private lazy var cellFieldEditor: CellFieldEditor = {
    let editor = CellFieldEditor()
    editor.isFieldEditor = true
    return editor
  }()

  /// Files opened from Finder or `open` after launch arrive as an Apple Event. SwiftUI's own
  /// handler closed the spreadsheet window to open the file in a new one; with a single window,
  /// that quit the app. Once the window is up, the event comes here instead and the file opens
  /// in the window that is there. A file the app is launched with still goes through SwiftUI,
  /// which opens the window for it.
  private func takeOverOpenDocumentsEvent() {
    NSAppleEventManager.shared().setEventHandler(
      self,
      andSelector: #selector(handleOpenDocuments(_:withReply:)),
      forEventClass: AEEventClass(kCoreEventClass),
      andEventID: AEEventID(kAEOpenDocuments))
  }

  @objc private func handleOpenDocuments(
    _ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor
  ) {
    guard let list = event.paramDescriptor(forKeyword: keyDirectObject) else { return }
    var urls: [URL] = []
    if list.numberOfItems == 0, let url = list.fileURLValue {
      urls.append(url)
    } else if list.numberOfItems > 0 {
      for index in 1...list.numberOfItems {
        if let url = list.atIndex(index)?.fileURLValue { urls.append(url) }
      }
    }
    application(NSApp, open: urls)
  }

  /// Every file asked for opens: the first in the front window when it is unused, the rest in
  /// windows of their own.
  func application(_ application: NSApplication, open urls: [URL]) {
    guard WorkbookWindows.shared.openWindow != nil else {
      pendingOpenURLs += urls
      return
    }
    for url in urls { WorkbookWindows.shared.open(url) }
  }

  /// The first workbook window is up: offer crash recovery once, then open what was waiting.
  func workbookWindowIsReady() {
    if !offeredCrashRecovery {
      offeredCrashRecovery = true
      offerCrashRecoveryIfNeeded()
    }
    let waiting = pendingOpenURLs
    pendingOpenURLs = []
    for url in waiting { WorkbookWindows.shared.open(url) }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    Self.current = self
    ImportedFonts.registerSaved()
    takeOverOpenDocumentsEvent()
    installPrintKeyMonitor()
    installSaveKeyMonitor()
    configureMainWindow()
    configurePrintMenu()
  }

  func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
    guard client is CellEditorTextField else { return nil }
    return cellFieldEditor
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    configureMainWindow()
    configurePrintMenu()
  }

  func offerCrashRecoveryIfNeeded() {
    if ProcessInfo.processInfo.environment["SPARK_GRID_BENCHMARK"] == "1" { return }
    if CrashRecoveryStore.needsRestore() {
      let alert = NSAlert()
      alert.messageText = String(localized: "Restore unsaved work?")
      alert.informativeText =
        String(
          localized:
            "Spark Grid did not shut down cleanly. A recovery copy of the last edited workbook is available."
        )
      alert.alertStyle = .warning
      alert.addButton(withTitle: String(localized: "Restore"))
      alert.addButton(withTitle: String(localized: "Don't Restore"))
      if alert.runModal() == .alertFirstButtonReturn {
        do {
          try documentStore?.restoreCrashRecovery()
          CrashRecoveryStore.clear()
        } catch {
          let failed = NSAlert()
          failed.messageText = String(localized: "Couldn't Restore")
          failed.informativeText = error.localizedDescription
          failed.alertStyle = .warning
          failed.addButton(withTitle: String(localized: "OK"))
          failed.runModal()
        }
      } else {
        CrashRecoveryStore.clear()
      }
    }
    try? CrashRecoveryStore.beginSession()
  }

  func applicationWillTerminate(_ notification: Notification) {
    CrashRecoveryStore.noteCleanExit()
    if let printKeyMonitor {
      NSEvent.removeMonitor(printKeyMonitor)
      self.printKeyMonitor = nil
    }
    if let saveKeyMonitor {
      NSEvent.removeMonitor(saveKeyMonitor)
      self.saveKeyMonitor = nil
    }
  }

  private func installSaveKeyMonitor() {
    guard saveKeyMonitor == nil else { return }
    saveKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard AppSettings.shared.matches(.save, event: event) else { return event }
      // Leave save panels and alerts in control of their own keys.
      if NSApp.modalWindow != nil { return event }
      // Only eat the key when Save actually runs. Otherwise the File menu handles it.
      guard SparkGridSaveShortcut.perform() else { return event }
      return nil
    }
  }

  private func installPrintKeyMonitor() {
    guard printKeyMonitor == nil else { return }
    printKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self else { return event }
      guard event.modifierFlags.contains(.command),
        !event.modifierFlags.contains(.shift),
        !event.modifierFlags.contains(.option),
        event.charactersIgnoringModifiers?.lowercased() == "p"
      else {
        return event
      }
      self.printDocument(nil)
      return nil
    }
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    WorkbookWindows.shared.terminationReply()
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    // Settings and other windows close on their own. A workbook window asks to save its own
    // document; Settings used to take that path and quit the app.
    guard let store = WorkbookWindows.shared.store(for: sender) else { return true }
    return store.allowWindowToClose(sender)
  }

  func resolvedSpreadsheetViewModel() -> SpreadsheetViewModel? {
    // The front window's sheet, so Print and Export act on the workbook in front.
    if let front = documentStore?.activeViewModel { return front }
    if let spreadsheetViewModel { return spreadsheetViewModel }
    guard let documentStore else { return nil }
    if let activeViewModel = documentStore.activeViewModel { return activeViewModel }
    return SpreadsheetViewModel(workbook: documentStore.document.workbook)
  }

  func registerSpreadsheetViewModel(
    _ viewModel: SpreadsheetViewModel, store: SpreadsheetDocumentStore
  ) {
    spreadsheetViewModel = viewModel
    store.activeViewModel = viewModel
    // The store counts this view model's edits from now. Looked at first when asked to save, an
    // edit made before that, still being typed, was taken as the starting point and not asked about.
    store.documentDidChange()
  }

  func unregisterSpreadsheetViewModel(
    _ viewModel: SpreadsheetViewModel, store: SpreadsheetDocumentStore
  ) {
    if spreadsheetViewModel === viewModel {
      spreadsheetViewModel = nil
    }
    if store.activeViewModel === viewModel {
      store.activeViewModel = nil
    }
  }

  @objc func print(_ sender: Any?) {
    printDocument(sender)
  }

  @objc func printDocument(_ sender: Any?) {
    guard let spreadsheetViewModel = resolvedSpreadsheetViewModel() else {
      let alert = NSAlert()
      alert.messageText = String(localized: "Can’t Print")
      alert.informativeText = String(localized: "Open a spreadsheet window before printing.")
      alert.alertStyle = .warning
      alert.addButton(withTitle: String(localized: "OK"))
      alert.runModal()
      return
    }
    SpreadsheetPrintController.printActiveSheet(
      from: spreadsheetViewModel,
      in: NSApp.keyWindow ?? NSApp.mainWindow
    )
  }

  @objc func exportPDF(_ sender: Any?) {
    guard let spreadsheetViewModel = resolvedSpreadsheetViewModel() else {
      let alert = NSAlert()
      alert.messageText = String(localized: "Can’t Export")
      alert.informativeText = String(localized: "Open a spreadsheet window before exporting a PDF.")
      alert.alertStyle = .warning
      alert.addButton(withTitle: String(localized: "OK"))
      alert.runModal()
      return
    }
    SpreadsheetPrintController.presentPrintSetup(
      from: spreadsheetViewModel, in: NSApp.keyWindow ?? NSApp.mainWindow, exportsPDF: true)
  }

  private func configureMainWindow() {
    for window in NSApp.windows where window.canBecomeMain {
      adoptWindow(window)
    }
  }

  /// Makes this the window's delegate, so closing a workbook window asks to save and cells get
  /// Spark Grid's field editor. Called for every window at launch and on activation, and by each
  /// workbook window as it appears: SwiftUI gives a window its own delegate, and a window opened
  /// while the app was already active (New, Open) kept it until the app was next activated, so
  /// its close button closed it without asking.
  func adoptWindow(_ window: NSWindow) {
    if window.delegate !== self {
      window.delegate = self
    }
    installPrintingResponder(in: window)
    if window.identifier?.rawValue.hasPrefix("workbook") == true {
      // The title bar takes the toolbar's ground, so dark mode is one warm graphite band.
      window.titlebarAppearsTransparent = true
      window.backgroundColor = SparkTheme.chrome
    }
  }

  private func installPrintingResponder(in window: NSWindow) {
    if printingResponder == nil {
      let responder = PrintingResponder()
      responder.appDelegate = self
      printingResponder = responder
    }
    guard let printingResponder, window.nextResponder !== printingResponder else { return }
    printingResponder.nextResponder = window.nextResponder
    window.nextResponder = printingResponder
  }

  private func configurePrintMenu() {
    guard let mainMenu = NSApp.mainMenu else { return }
    for menuItem in mainMenu.items {
      guard let submenu = menuItem.submenu else { continue }
      for item in submenu.items {
        let isPrintKey =
          item.keyEquivalent == "p"
          && item.keyEquivalentModifierMask.contains(.command)
          && !item.keyEquivalentModifierMask.contains(.shift)
          && !item.keyEquivalentModifierMask.contains(.option)
          && !item.keyEquivalentModifierMask.contains(.control)
        let isPrintAction =
          item.action == Selector("print:")
          || item.action == #selector(printDocument(_:))
          || item.action == #selector(print(_:))
          || item.title == "Print…"
          || item.title == "Print..."
        guard isPrintKey || isPrintAction else { continue }
        item.target = self
        item.action = #selector(printDocument(_:))
      }
    }
  }
}
