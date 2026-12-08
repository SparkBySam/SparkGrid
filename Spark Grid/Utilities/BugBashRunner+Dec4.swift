import AppKit
import Foundation
import SparkGridCore

#if DEBUG
  /// Checks for the bugs Sam found on Dec 4: a pasted formula lost the quotes around its text,
  /// and Cut in the formula bar cleared the cell instead of cutting the selected text. Also
  /// Sam's Dec 4 request: an earlier version's window shades what changed since.
  extension BugBashRunner {
    @MainActor
    static func dec4Checks() -> [Result] {
      [
        pastedFormulaKeepsQuotes(),
        formulaBarTakesCutAndCopy(),
        versionPreviewShadesChanges(),
      ]
    }

    /// `=IF(A1="x","yes","")` copied as text (from the formula bar or another app) and pasted
    /// into a cell keeps every quote. Fields that open with a quote are still read as quoted.
    @MainActor
    private static func pastedFormulaKeepsQuotes() -> Result {
      let name = "pasted formula keeps its quotes"
      let formula = #"=IF(A1="x","yes","")"#
      let parsed = SpreadsheetClipboard.parseGrid(formula + "\t" + #"say "hi""#)
      guard parsed == [[formula, #"say "hi""#]] else {
        return Result(name: name, passed: false, detail: "parsed \(parsed)")
      }
      let quoted = SpreadsheetClipboard.parseGrid("\"a\tb\"\t\"say \"\"hi\"\"\"")
      guard quoted == [["a\tb", #"say "hi""#]] else {
        return Result(name: name, passed: false, detail: "quoted \(quoted)")
      }

      var sheet = Sheet(name: "Q")
      sheet.setCell(Cell(raw: "x"), at: .origin)
      sheet.setCell(Cell(raw: formula), at: CellAddress(row: 0, col: 1))
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))

      // Plain text, as the formula bar's Copy or another app puts it on the pasteboard.
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(formula, forType: .string)
      vm.selectRange(from: CellAddress(row: 2, col: 1), to: CellAddress(row: 2, col: 1))
      vm.pasteFromPasteboard()
      let pasted = vm.activeSheet.cell(at: CellAddress(row: 2, col: 1)).raw
      guard pasted == formula else {
        return Result(name: name, passed: false, detail: "plain paste \(pasted)")
      }

      // A cell copied in Spark Grid comes back the same.
      vm.selectRange(from: CellAddress(row: 0, col: 1), to: CellAddress(row: 0, col: 1))
      guard vm.copySelectionToPasteboard() else {
        return Result(name: name, passed: false, detail: "copy failed")
      }
      vm.selectRange(from: CellAddress(row: 3, col: 1), to: CellAddress(row: 3, col: 1))
      vm.pasteFromPasteboard()
      let copied = vm.activeSheet.cell(at: CellAddress(row: 3, col: 1)).raw
      guard copied == formula else {
        return Result(name: name, passed: false, detail: "cell paste \(copied)")
      }
      return Result(name: name, passed: true, detail: "plain text and cell copies keep quotes")
    }

    /// With the formula bar's text focused, the grid's Cut and Copy shortcuts (whatever keys
    /// they are set to) act on the selected text, and the cell is left alone.
    @MainActor
    private static func formulaBarTakesCutAndCopy() -> Result {
      let name = "formula bar takes Cut and Copy"
      let frame = NSRect(x: 0, y: 0, width: 900, height: 560)
      let content = NSView(frame: frame)
      let grid = SpreadsheetGridNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
      let bar = NSTextView(frame: NSRect(x: 0, y: 510, width: 900, height: 40))
      content.addSubview(grid)
      content.addSubview(bar)
      let window = Dec4Window(
        contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = content
      window.setFrameOrigin(NSPoint(x: -4200, y: -4200))
      window.makeKeyAndOrderFront(nil)
      defer {
        window.contentView = nil
        window.orderOut(nil)
        window.close()
      }

      var sheet = Sheet(name: "F")
      sheet.setCell(Cell(raw: "=SUM(A2:A3)"), at: .origin)
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      grid.viewModel = vm
      vm.selectRange(from: .origin, to: .origin)
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))

      bar.string = "=SUM(A2:A3)"
      guard window.makeFirstResponder(bar) else {
        return Result(name: name, passed: false, detail: "bar did not focus")
      }

      bar.setSelectedRange(NSRange(location: 8, length: 2))
      guard let copy = shortcutEvent(.copy, in: window), grid.performKeyEquivalent(with: copy)
      else {
        return Result(name: name, passed: false, detail: "copy not handled")
      }
      let copiedText = NSPasteboard.general.string(forType: .string)
      guard copiedText == "A3" else {
        return Result(name: name, passed: false, detail: "copied \(copiedText ?? "nil")")
      }

      guard let cut = shortcutEvent(.cut, in: window), grid.performKeyEquivalent(with: cut)
      else {
        return Result(name: name, passed: false, detail: "cut not handled")
      }
      let cell = vm.activeSheet.cell(at: .origin).raw
      guard bar.string == "=SUM(A2:)", cell == "=SUM(A2:A3)",
        NSPasteboard.general.string(forType: .string) == "A3"
      else {
        return Result(name: name, passed: false, detail: "bar \(bar.string) cell \(cell)")
      }
      return Result(name: name, passed: true, detail: "text cut and copied, cell kept")
    }

    /// A key-down event for the shortcut the person has set for `action`.
    private static func shortcutEvent(_ action: HotkeyAction, in window: NSWindow) -> NSEvent? {
      let shortcut = AppSettings.shared.shortcut(for: action)
      return NSEvent.keyEvent(
        with: .keyDown, location: .zero,
        modifierFlags: NSEvent.ModifierFlags(rawValue: shortcut.modifiers),
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, characters: shortcut.key, charactersIgnoringModifiers: shortcut.key,
        isARepeat: false, keyCode: 0)
    }

    private final class Dec4Window: NSWindow {
      override var canBecomeKey: Bool { true }
      override var canBecomeMain: Bool { true }
    }

    /// A version with Rent 900 and Food, against now with Rent 950 and Gas: B1, A2 and A3 are
    /// shaded, the arrows step through them in order, and the bar says what B1 holds now.
    @MainActor
    private static func versionPreviewShadesChanges() -> Result {
      let name = "version preview shades what changed"
      func sheet(_ cells: [(Int, Int, String)]) -> Sheet {
        var sheet = Sheet(name: "Budget")
        for (row, col, raw) in cells {
          sheet.setCell(Cell(raw: raw), at: CellAddress(row: row, col: col))
        }
        return sheet
      }
      let earlier = Workbook(sheets: [sheet([(0, 0, "Rent"), (0, 1, "900"), (1, 0, "Food")])])
      let now = Workbook(sheets: [sheet([(0, 0, "Rent"), (0, 1, "950"), (2, 0, "Gas")])])
      let preview = VersionPreview(
        title: "Today at 9:00 AM", source: nil,
        versionURL: FileManager.default.temporaryDirectory.appendingPathComponent("none.xlsx"),
        sheets: WorkbookComparison.compare(earlier: earlier, later: now))
      let vm = SpreadsheetViewModel(workbook: earlier)
      vm.showVersionPreview(preview)

      let shaded = vm.versionPreviewCells.map(\.a1).sorted()
      guard shaded == ["A2", "A3", "B1"] else {
        return Result(name: name, passed: false, detail: "shaded \(shaded)")
      }
      guard vm.versionPreviewSummary?.contains("3 cells differ from now") == true else {
        return Result(name: name, passed: false, detail: vm.versionPreviewSummary ?? "no bar")
      }
      var visited: [String] = []
      for _ in 0..<4 {
        vm.stepVersionChange(forward: true)
        visited.append(vm.selectionAnchor.a1)
      }
      guard visited == ["B1", "A2", "A3", "B1"] else {
        return Result(name: name, passed: false, detail: "next went \(visited)")
      }
      guard vm.versionPreviewNowText == "B1 now: 950" else {
        return Result(name: name, passed: false, detail: vm.versionPreviewNowText ?? "no now text")
      }
      vm.stepVersionChange(forward: false)
      guard vm.selectionAnchor.a1 == "A3" else {
        let went = vm.selectionAnchor.a1
        return Result(name: name, passed: false, detail: "previous went to \(went)")
      }
      vm.closeVersionPreview()
      guard vm.versionPreviewCells.isEmpty, vm.versionPreviewSummary == nil else {
        return Result(name: name, passed: false, detail: "still shaded after closing")
      }
      return Result(name: name, passed: true, detail: "B1, A2, A3 shaded; arrows step; now text")
    }
  }
#endif
