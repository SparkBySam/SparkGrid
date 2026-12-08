import AppKit
import Foundation
import SparkGridCore
import SwiftUI

#if DEBUG
  /// Checks for 1.9 (Dec 2).
  extension BugBashRunner {
    @MainActor
    static func v19Checks() -> [Result] {
      [
        blueInputTextReadable(),
        closingAWindowAsksToSave(),
        validationWarningAndInformationAlerts(),
        uncalculatedNoteSavesACopy(),
        typingSuggestionsSecondPass(),
        gridReadsTheActiveCellToVoiceOver(),
        flashFillFillsTheColumn(),
      ]
    }

    /// Blue input text (the Input style's #3F3F76, a file's #0000FF) was hard to read, above all
    /// on the dark canvas. With Readable text on filled cells on, the grid and the cell editor show
    /// a blue ink lighter or darker until it has 4.5:1 against what is behind it; a blue that
    /// already reads is unchanged.
    @MainActor
    private static func blueInputTextReadable() -> Result {
      let name = "blue input text readable"
      func color(_ hex: Int) -> CodableColor {
        CodableColor(
          red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
          blue: Double(hex & 0xFF) / 255, alpha: 1)
      }
      var sheet = Sheet(name: "Inputs")
      var input = CellFormat()
      input.textColor = color(0x3F3F76)
      input.fillColor = color(0xFFCC99)
      var inputNoFill = CellFormat()
      inputNoFill.textColor = color(0x3F3F76)
      var pureBlue = CellFormat()
      pureBlue.textColor = color(0x0000FF)
      for (col, format) in [input, inputNoFill, pureBlue].enumerated() {
        var cell = Cell(raw: "1200")
        cell.format = format
        sheet.setCell(cell, at: CellAddress(row: 0, col: col))
      }
      let frame = NSRect(x: 0, y: 0, width: 600, height: 300)
      let grid = SpreadsheetGridNSView(frame: frame)
      let window = NSWindow(
        contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
      let host = SpellFieldEditorHost()
      window.delegate = host
      window.isReleasedWhenClosed = false
      window.contentView = grid
      window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
      window.orderFrontRegardless()
      let savedSetting = SparkTheme.readableTextOnFills
      SparkTheme.readableTextOnFills = true
      defer {
        SparkTheme.readableTextOnFills = savedSetting
        window.orderOut(nil)
        window.close()
      }
      let viewModel = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      grid.viewModel = viewModel
      grid.layoutSubtreeIfNeeded()
      grid.display()
      RunLoop.main.run(until: Date().addingTimeInterval(0.2))

      func contrast(_ text: NSColor, _ ground: NSColor) -> Double {
        CodableColor.contrastRatio(
          CellFormatRenderer.codableColor(from: text), CellFormatRenderer.codableColor(from: ground)
        )
      }
      var problems: [String] = []
      var seen: [String] = []
      for (label, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
        window.appearance = NSAppearance(named: appearance)
        grid.display()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        var line: [String] = []
        for (col, cellName) in ["Input style", "Input text unfilled", "#0000FF unfilled"]
          .enumerated()
        {
          let format = sheet.cell(at: CellAddress(row: 0, col: col)).format
          // What the grid draws.
          let fill = CellFormatRenderer.fillColor(for: format)
          let ground = fill ?? grid.testingCanvasColor
          guard let ink = format?.textColor,
            let drawn = CellFormatRenderer.nsColor(grid.readableBlueInk(ink, over: fill))
          else {
            problems.append("\(label) \(cellName): no ink")
            continue
          }
          let gridContrast = contrast(drawn, ground)
          if gridContrast < 4.5 {
            problems.append(String(format: "%@ %@: grid %.2f:1", label, cellName, gridContrast))
          }
          // What the cell editor shows while typing.
          viewModel.selection = CellAddress(row: 0, col: col)
          viewModel.beginEditing()
          grid.showEditor(selectAll: true)
          RunLoop.main.run(until: Date().addingTimeInterval(0.05))
          if let field = window.firstResponder as? NSTextView, let text = field.textColor {
            let editorContrast = contrast(text, field.backgroundColor)
            if editorContrast < 4.5 {
              problems.append(
                String(format: "%@ %@: editor %.2f:1", label, cellName, editorContrast))
            }
          } else {
            problems.append("\(label) \(cellName): no field editor")
          }
          grid.hideEditor(commit: false)
          line.append(String(format: "%@ %.1f", cellName, gridContrast))
        }
        seen.append("\(label): " + line.joined(separator: ", "))
      }
      // The Input style on its own fill already reads and keeps its exact color.
      if grid.readableBlueInk(color(0x3F3F76), over: CellFormatRenderer.nsColor(color(0xFFCC99)))
        != color(0x3F3F76)
      {
        problems.append("Input style text on its own fill was changed")
      }
      guard problems.isEmpty else {
        return Result(name: name, passed: false, detail: problems.joined(separator: "; "))
      }
      return Result(name: name, passed: true, detail: seen.joined(separator: "; "))
    }

    /// The close button on a workbook window with unsaved changes asks Save / Don't Save /
    /// Cancel. SwiftUI gives each window its own delegate; a window opened while the app was
    /// already active kept it until the app was next activated, so closing it asked nothing
    /// (seen once in the 1.8 test, Dec 1). The window now takes the app's delegate as soon as its
    /// workbook view is in it.
    @MainActor
    private static func closingAWindowAsksToSave() -> Result {
      let name = "closing a window asks to save"
      let delegate = SparkGridAppDelegate.current ?? SparkGridAppDelegate()
      let previous = SparkGridAppDelegate.current
      SparkGridAppDelegate.current = delegate
      defer { SparkGridAppDelegate.current = previous }

      func makeWindow(store: SpreadsheetDocumentStore) -> (NSWindow, UUID) {
        let id = UUID()
        WorkbookWindows.shared.adopt(store, id: id)
        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        // As SwiftUI leaves a new window: a delegate of its own.
        let swiftUILike = PlainWindowDelegate()
        window.delegate = swiftUILike
        objc_setAssociatedObject(window, &plainDelegateKey, swiftUILike, .OBJC_ASSOCIATION_RETAIN)
        let binder = WorkbookWindowBinder.BinderView()
        binder.id = id
        window.contentView = binder
        window.orderFrontRegardless()
        return (window, id)
      }

      var problems: [String] = []
      // Cancel keeps the window and its changes.
      let cancelled = dirtyStore()
      cancelled.unsavedPromptTestAnswer = .cancel
      let (first, firstID) = makeWindow(store: cancelled)
      defer {
        first.orderOut(nil)
        WorkbookWindows.shared.closed(firstID)
      }
      if first.delegate !== delegate { problems.append("window kept SwiftUI's delegate") }
      first.performClose(nil)
      drainMainQueue()
      if !first.isVisible { problems.append("Cancel closed the window") }
      if cancelled.unsavedPromptCount != 1 {
        problems.append("Cancel: asked \(cancelled.unsavedPromptCount) times")
      }
      if !cancelled.isDirty { problems.append("Cancel lost the changes") }

      // Don't Save closes it, asking once.
      let discarded = dirtyStore()
      discarded.unsavedPromptTestAnswer = .discard
      let (second, secondID) = makeWindow(store: discarded)
      defer {
        second.orderOut(nil)
        WorkbookWindows.shared.closed(secondID)
      }
      second.performClose(nil)
      drainMainQueue()
      if second.isVisible { problems.append("Don't Save left the window open") }
      if discarded.unsavedPromptCount != 1 {
        problems.append("Don't Save: asked \(discarded.unsavedPromptCount) times")
      }

      // A window SwiftUI hands its delegate back to keeps asking once it is key again.
      let rekeyed = dirtyStore()
      rekeyed.unsavedPromptTestAnswer = .cancel
      let (third, thirdID) = makeWindow(store: rekeyed)
      defer {
        third.orderOut(nil)
        WorkbookWindows.shared.closed(thirdID)
      }
      let other = PlainWindowDelegate()
      third.delegate = other
      NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: third)
      drainMainQueue()
      third.performClose(nil)
      drainMainQueue()
      if !third.isVisible || rekeyed.unsavedPromptCount != 1 {
        problems.append(
          "after becoming key: open \(third.isVisible) asked \(rekeyed.unsavedPromptCount)")
      }

      guard problems.isEmpty else {
        return Result(name: name, passed: false, detail: problems.joined(separator: "; "))
      }
      return Result(
        name: name, passed: true,
        detail: "close button asks once; Cancel keeps the window, Don't Save closes it")
    }

    private final class PlainWindowDelegate: NSObject, NSWindowDelegate {}
    nonisolated(unsafe) private static var plainDelegateKey: UInt8 = 0

    /// Presses a dialog's default button (Return) or cancel button (Escape) with the key a person
    /// would use, sent to the sheet on `window`.
    @MainActor
    static func pressKey(_ key: DialogKey, on window: NSWindow) -> Bool {
      guard let sheet = window.attachedSheet else { return false }
      let characters = key == .defaultButton ? "\r" : "\u{1b}"
      guard
        let event = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
          windowNumber: sheet.windowNumber, context: nil, characters: characters,
          charactersIgnoringModifiers: characters, isARepeat: false,
          keyCode: key == .defaultButton ? 36 : 53)
      else { return false }
      if sheet.performKeyEquivalent(with: event) { return true }
      sheet.sendEvent(event)
      return true
    }

    enum DialogKey { case defaultButton, cancelButton }

    @MainActor
    static func waitFor(_ condition: () -> Bool, seconds: TimeInterval = 3) -> Bool {
      let deadline = Date().addingTimeInterval(seconds)
      while !condition(), Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
      }
      return condition()
    }

    /// A workbook window the way the app makes one, with a store that shows `viewModel`.
    @MainActor
    private static func workbookWindow(for viewModel: SpreadsheetViewModel) -> (
      NSWindow, UUID, SpreadsheetDocumentStore
    ) {
      let store = SpreadsheetDocumentStore()
      store.activeViewModel = viewModel
      let id = UUID()
      WorkbookWindows.shared.adopt(store, id: id)
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 700, height: 500),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
      let grid = SpreadsheetGridNSView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
      grid.viewModel = viewModel
      window.contentView = grid
      WorkbookWindows.shared.attach(window, to: id)
      window.orderFrontRegardless()
      return (window, id, store)
    }

    /// Data validation's Warning alert (Keep / Don't Keep) and Information alert (OK / Cancel),
    /// answered on the sheet with Return (Keep, OK) and Escape (Don't Keep, Cancel); 1.7 checked
    /// only Stop by hand. Clicked in a Debug test copy too (Dec 2).
    @MainActor
    private static func validationWarningAndInformationAlerts() -> Result {
      let name = "validation warning and information alerts"
      var sheet = Sheet(name: "Rules")
      var rules: [DataValidationRule] = []
      for (row, style) in [(0, DataValidationRule.AlertStyle.warning), (1, .information)] {
        var parts = DataValidationRule.Parts()
        parts.kind = .whole
        parts.formula1 = "1"
        parts.formula2 = "10"
        parts.alertStyle = style
        let cell = CellAddress(row: row, col: 1)
        rules.append(DataValidationRule(ranges: [CellRange(start: cell, end: cell)], parts: parts))
      }
      sheet.fileExtras.dataValidations = rules
      let viewModel = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let (window, id, _) = workbookWindow(for: viewModel)
      defer {
        if let attached = window.attachedSheet { window.endSheet(attached) }
        window.orderOut(nil)
        WorkbookWindows.shared.closed(id)
      }
      var problems: [String] = []
      /// Types `entry` into `cell`, presses `button` on the alert, and gives the cell's text.
      func type(_ entry: String, at cell: CellAddress, press button: DialogKey?) -> String {
        viewModel.selection = cell
        viewModel.beginEditing()
        viewModel.editText = entry
        viewModel.commitEdit()
        guard let button else {
          RunLoop.main.run(until: Date().addingTimeInterval(0.1))
          return viewModel.activeSheet.cell(at: cell).raw
        }
        guard waitFor({ window.attachedSheet != nil }) else {
          problems.append("\(entry) in \(cell.a1): no alert")
          return viewModel.activeSheet.cell(at: cell).raw
        }
        _ = pressKey(button, on: window)
        if !waitFor({ window.attachedSheet == nil }) {
          problems.append("\(entry) in \(cell.a1): the alert stayed")
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return viewModel.activeSheet.cell(at: cell).raw
      }
      let warning = CellAddress(row: 0, col: 1)
      let information = CellAddress(row: 1, col: 1)
      if type("50", at: warning, press: .cancelButton) != "" {
        problems.append("Warning: Don't Keep kept the entry")
      }
      if type("50", at: warning, press: .defaultButton) != "50" {
        problems.append("Warning: Keep did not keep the entry")
      }
      if type("77", at: information, press: .cancelButton) != "" {
        problems.append("Information: Cancel kept the entry")
      }
      if type("77", at: information, press: .defaultButton) != "77" {
        problems.append("Information: OK did not keep the entry")
      }
      if type("7", at: warning, press: nil) != "7" || window.attachedSheet != nil {
        problems.append("a valid entry asked or was refused")
      }
      guard problems.isEmpty else {
        return Result(name: name, passed: false, detail: problems.joined(separator: "; "))
      }
      return Result(
        name: name, passed: true,
        detail: "Warning: Don't Keep refuses, Keep keeps; Information: Cancel refuses, OK keeps")
    }

    /// The note about functions Spark Grid can't calculate, and Save a Copy…'s panel: beside the
    /// file, named "(original)", and the copy is the file as it is on disk. Clicked through in a
    /// sandboxed Debug test copy too (Dec 2), Replace included.
    @MainActor
    private static func uncalculatedNoteSavesACopy() -> Result {
      let name = "uncalculated note saves a copy"
      let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("SaveCopyCheck-\(UUID().uuidString)", isDirectory: true)
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let file = folder.appendingPathComponent("Uses PHONETIC.xlsx")
      var sheet = Sheet(name: "Sheet1")
      sheet.setCell(Cell(raw: "=PHONETIC(\"abc\")"), at: CellAddress(row: 0, col: 1))
      do {
        try XLSXCodec.exportWorkbook(Workbook(sheets: [sheet])).write(to: file)
      } catch {
        return Result(name: name, passed: false, detail: error.localizedDescription)
      }
      let viewModel = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let (window, id, store) = workbookWindow(for: viewModel)
      defer {
        while let attached = window.attachedSheet { window.endSheet(attached) }
        window.orderOut(nil)
        WorkbookWindows.shared.closed(id)
      }
      let uses = UnknownFunctions.uses(in: Workbook(sheets: [sheet]))
      guard uses.map(\.name) == ["PHONETIC"] else {
        return Result(name: name, passed: false, detail: "found \(uses.map(\.name))")
      }
      // The note comes up on the window, and Return (OK) puts it away.
      store.presentUncalculatedFormulas(uses, from: file, imported: false)
      guard waitFor({ window.attachedSheet != nil }) else {
        return Result(name: name, passed: false, detail: "the note did not come up")
      }
      _ = pressKey(.defaultButton, on: window)
      guard waitFor({ window.attachedSheet == nil }) else {
        return Result(name: name, passed: false, detail: "OK did not put the note away")
      }
      // What Save a Copy… does once the note is gone: a save panel on the window, beside the file.
      store.saveCopyOfOriginal(file, in: window)
      guard waitFor({ window.attachedSheet is NSSavePanel }),
        let panel = window.attachedSheet as? NSSavePanel
      else {
        return Result(
          name: name, passed: false,
          detail: "no save panel on the window (\(String(describing: window.attachedSheet)))")
      }
      let named = panel.nameFieldStringValue
      let place = panel.directoryURL?.standardizedFileURL.path
      guard named.hasPrefix("Uses PHONETIC (original)"),
        place == folder.standardizedFileURL.path
      else {
        panel.cancel(nil)
        return Result(
          name: name, passed: false, detail: "panel named \(named) in \(place ?? "nowhere")")
      }
      window.endSheet(panel, returnCode: .OK)
      let copy = folder.appendingPathComponent("Uses PHONETIC (original).xlsx")
      guard waitFor({ FileManager.default.contentsEqual(atPath: copy.path, andPath: file.path) })
      else {
        if window.attachedSheet != nil { panel.cancel(nil) }
        return Result(name: name, passed: false, detail: "Save wrote no copy of the file")
      }
      return Result(
        name: name, passed: true,
        detail: "note on the window, OK puts it away; the panel names the copy (original) beside "
          + "the file and Save copies it unchanged")
    }

    /// Typing suggestions, second pass (1.9): entries that differ only in case, numbers kept as
    /// text, Undo inside the cell's editor, and Undo of an entry before typing the next cell.
    @MainActor
    private static func typingSuggestionsSecondPass() -> Result {
      let name = "typing suggestions second pass"
      var sheet = Sheet(name: "Mixed")
      let column = ["Region", "West", "WEST", "North", "007", "0123A", "12 Main St"]
      for (row, raw) in column.enumerated() {
        var cell = Cell(raw: raw)
        cell.markTextIfNeeded()
        sheet.setCell(cell, at: CellAddress(row: row, col: 0))
      }
      let frame = NSRect(x: 0, y: 0, width: 600, height: 400)
      let grid = SpreadsheetGridNSView(frame: frame)
      let window = NSWindow(
        contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
      let host = SpellFieldEditorHost()
      window.delegate = host
      window.isReleasedWhenClosed = false
      window.contentView = grid
      window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
      window.orderFrontRegardless()
      defer {
        window.orderOut(nil)
        window.close()
      }
      let viewModel = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let undo = UndoManager()
      viewModel.undoManager = undo
      grid.viewModel = viewModel
      grid.layoutSubtreeIfNeeded()
      grid.display()
      let settings = AppSettings.shared
      let wasOn = settings.typingSuggestions
      settings.typingSuggestions = true
      defer { settings.typingSuggestions = wasOn }

      func type(_ keys: String, row: Int, then: (NSTextView) -> Void = { _ in }) -> (
        shown: String, stored: String
      ) {
        viewModel.selection = CellAddress(row: row, col: 0)
        viewModel.beginEditing()
        grid.showEditor(selectAll: true)
        guard let field = window.firstResponder as? NSTextView else { return ("", "") }
        // One key per turn of the run loop, as a keyboard sends them, so each is its own Undo
        // group as in the app.
        for key in keys {
          field.insertText(String(key), replacementRange: field.selectedRange)
          RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        let shown = field.string
        then(field)
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        return (shown, viewModel.activeSheet.cell(at: CellAddress(row: row, col: 0)).raw)
      }

      var problems: [String] = []
      let next = column.count
      // West and WEST are one entry; the one nearer above is offered, and its capitals stored.
      let mixed = type("we", row: next)
      if mixed.shown.lowercased() != "west" || !["West", "WEST"].contains(mixed.stored) {
        problems.append("mixed case: showed \(mixed.shown), stored \(mixed.stored)")
      }
      // Numbers kept as text are not offered for typed digits; text that starts with digits is,
      // once what is typed is no longer a number.
      let digits = type("0", row: next + 1)
      if digits.shown != "0" { problems.append("0 showed \(digits.shown)") }
      let twelve = type("12", row: next + 2)
      if twelve.shown != "12" { problems.append("12 showed \(twelve.shown)") }
      let street = type("12 M", row: next + 3)
      if street.shown != "12 Main St" || street.stored != "12 Main St" {
        problems.append("12 M: showed \(street.shown), stored \(street.stored)")
      }
      let letters = type("0123", row: next + 4)
      if letters.shown != "0123" { problems.append("0123 showed \(letters.shown)") }
      // Undo inside the editor after a suggestion: no crash, and what is stored is what shows.
      var afterUndo = ""
      let undone = type("No", row: next + 5) { field in
        field.undoManager?.undo()
        afterUndo = field.string
      }
      // The first Undo takes back the offered part only, and nothing is offered again.
      if afterUndo != "No" || undone.stored != "No" {
        problems.append("Undo in the editor showed '\(afterUndo)', stored '\(undone.stored)'")
      }
      var twice = ""
      let undoneTwice = type("No", row: next + 7) { field in
        field.undoManager?.undo()
        field.undoManager?.undo()
        twice = field.string
      }
      if !twice.isEmpty || !undoneTwice.stored.isEmpty {
        problems.append("two Undos showed '\(twice)', stored '\(undoneTwice.stored)'")
      }
      // An entry undone is no longer offered.
      _ = type("Southwest", row: next + 8)
      if viewModel.activeSheet.cell(at: CellAddress(row: next + 8, col: 0)).raw == "Southwest" {
        undo.undo()
      }
      let afterEntryUndo = type("Sou", row: next + 8)
      if afterEntryUndo.shown != "Sou" {
        problems.append("undone entry still offered: \(afterEntryUndo.shown)")
      }
      guard problems.isEmpty else {
        return Result(name: name, passed: false, detail: problems.joined(separator: "; "))
      }
      return Result(
        name: name, passed: true,
        detail: "we → \(mixed.stored); 0, 12 and 0123 offer nothing, 12 M → 12 Main St; Undo in "
          + "the editor takes back North's rth, a second Undo the typing; an undone entry is "
          + "not offered")
    }

    /// The grid is one accessibility element: VoiceOver reads the active cell's address, what it
    /// shows and its formula, and the visible headers are labelled (1.9, first step).
    @MainActor
    private static func gridReadsTheActiveCellToVoiceOver() -> Result {
      let name = "grid reads the active cell to VoiceOver"
      var sheet = Sheet(name: "Orders")
      sheet.setCell(Cell(raw: "40"), at: CellAddress(row: 0, col: 0))
      sheet.setCell(Cell(raw: "2"), at: CellAddress(row: 1, col: 0))
      sheet.setCell(Cell(raw: "=SUM(A1:A2)"), at: CellAddress(row: 1, col: 1))
      let frame = NSRect(x: 0, y: 0, width: 600, height: 300)
      let grid = SpreadsheetGridNSView(frame: frame)
      let window = NSWindow(
        contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = grid
      window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
      window.orderFrontRegardless()
      defer {
        window.orderOut(nil)
        window.close()
      }
      let viewModel = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      grid.viewModel = viewModel
      grid.layoutSubtreeIfNeeded()
      grid.display()
      var problems: [String] = []
      if !grid.isAccessibilityElement() { problems.append("not an accessibility element") }
      if grid.accessibilityLabel() != "Sheet Orders" {
        problems.append("label \(grid.accessibilityLabel() ?? "none")")
      }
      viewModel.select(CellAddress(row: 1, col: 1))
      // A workbook with no saved results paints blanks first and fills them in just after.
      _ = waitFor({
        grid.display()
        return viewModel.displayString(at: CellAddress(row: 1, col: 1)) == "42"
      })
      grid.refreshSelectionDisplay()
      let formulaCell = grid.accessibilityValue() as? String ?? ""
      if formulaCell != "B2, 42, formula =SUM(A1:A2)" {
        problems.append("B2 read '\(formulaCell)'")
      }
      viewModel.select(CellAddress(row: 4, col: 3))
      grid.refreshSelectionDisplay()
      let blank = grid.accessibilityValue() as? String ?? ""
      if blank != "D5, blank" { problems.append("D5 read '\(blank)'") }
      viewModel.selectRange(from: CellAddress(row: 0, col: 0), to: CellAddress(row: 1, col: 0))
      let range = grid.accessibilityValue() as? String ?? ""
      if !range.hasSuffix("A1 to A2 selected") { problems.append("range read '\(range)'") }
      let labels = (grid.accessibilityChildren() ?? []).compactMap {
        ($0 as? NSAccessibilityElement)?.accessibilityLabel()
      }
      for expected in ["Column A", "Column B", "Row 1", "Row 2"] where !labels.contains(expected) {
        problems.append("no header labelled \(expected)")
      }
      guard problems.isEmpty else {
        return Result(name: name, passed: false, detail: problems.joined(separator: "; "))
      }
      return Result(
        name: name, passed: true,
        detail: "'\(formulaCell)', '\(blank)', a range, and \(labels.count) labelled headers")
    }

    /// Data › Flash Fill (⌘E): one example under a header fills the column as one Undo step; an
    /// ambiguous example fills nothing and says so; the menu's shortcut is ⌘E.
    @MainActor
    private static func flashFillFillsTheColumn() -> Result {
      let name = "flash fill fills the column"
      var sheet = Sheet(name: "People")
      let people = ["Ava Brooks", "Liam Chen", "Maya Patel", "Noah Kim"]
      sheet.setCell(Cell(raw: "Name"), at: CellAddress(row: 0, col: 0))
      sheet.setCell(Cell(raw: "Last, First"), at: CellAddress(row: 0, col: 1))
      for (offset, person) in people.enumerated() {
        sheet.setCell(Cell(raw: person), at: CellAddress(row: offset + 1, col: 0))
      }
      sheet.setCell(Cell(raw: "Brooks, Ava"), at: CellAddress(row: 1, col: 1))
      let viewModel = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let undo = UndoManager()
      undo.groupsByEvent = false
      viewModel.undoManager = undo
      var problems: [String] = []
      viewModel.select(CellAddress(row: 1, col: 1))
      undo.beginUndoGrouping()
      let outcome = viewModel.flashFill()
      undo.endUndoGrouping()
      let column = (0...4).map { viewModel.activeSheet.cell(at: CellAddress(row: $0, col: 1)).raw }
      if outcome != .filled(3)
        || column != ["Last, First", "Brooks, Ava", "Chen, Liam", "Patel, Maya", "Kim, Noah"]
      {
        problems.append("filled \(outcome): \(column)")
      }
      undo.undo()
      let undone = (2...4).map { viewModel.activeSheet.cell(at: CellAddress(row: $0, col: 1)).raw }
      if undone != ["", "", ""] { problems.append("one Undo left \(undone)") }
      if viewModel.activeSheet.cell(at: CellAddress(row: 1, col: 1)).raw != "Brooks, Ava" {
        problems.append("Undo took the example too")
      }
      viewModel.undoManager = nil
      // "Chen" from "Liam Chen" could be the second or the last word; "Mary Ann Lee" tells them
      // apart, so nothing is filled until another example is typed.
      viewModel.setCellValue("Mary Ann Lee", at: CellAddress(row: 5, col: 0))
      viewModel.setCellValue("Brooks", at: CellAddress(row: 1, col: 1))
      viewModel.select(CellAddress(row: 1, col: 1))
      viewModel.flashFillNotice = nil
      let ambiguous = viewModel.flashFill()
      if ambiguous != .failed(.ambiguous) || viewModel.flashFillNotice == nil
        || !viewModel.activeSheet.cell(at: CellAddress(row: 2, col: 1)).raw.isEmpty
      {
        problems.append("ambiguous: \(ambiguous), note \(viewModel.flashFillNotice ?? "none")")
      }
      let shortcut = AppSettings.shared.keyEquivalent(for: .flashFill)
      let modifiers = AppSettings.shared.eventModifiers(for: .flashFill)
      if shortcut != KeyEquivalent("e") || modifiers != .command {
        problems.append("shortcut is not ⌘E")
      }
      guard problems.isEmpty else {
        return Result(name: name, passed: false, detail: problems.joined(separator: "; "))
      }
      return Result(
        name: name, passed: true,
        detail: "Brooks, Ava under a header fills 3 rows as one Undo; Brooks alone with a "
          + "three-word name is ambiguous and says so; ⌘E")
    }
  }
#endif
