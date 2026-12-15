import AppKit
import Foundation
import SparkGridCore

#if DEBUG
  /// Checks from the second 1.10 bug hunt (Dec 8). `runPolish()` runs them, so
  /// `SPARK_GRID_BUG_BASH_ONLY` can pick them by name.
  extension BugBashRunner {
    @MainActor
    static func runRound2() -> [Result] {
      [
        replaceAllSkipsLockedCells(),
        gridlinesCanBeHidden(),
        copyPutsATableOnTheClipboard(),
        rowsToRepeatPrintOnEveryPage(),
        missingBracketIsClosedOnReturn(),
      ] + runRegional()
    }

    /// Replace All on a protected sheet changed nothing but said it replaced one cell, and left
    /// an empty step on Undo (round two, R2).
    @MainActor
    private static func replaceAllSkipsLockedCells() -> Result {
      let name = "replace all skips locked cells"
      var sheet = Sheet(name: "Orders")
      sheet.setCell(Cell(raw: "Open"), at: .origin)
      var free = Cell(raw: "Open")
      var unlocked = CellFormat()
      unlocked.locked = false
      free.format = unlocked
      sheet.setCell(free, at: CellAddress(row: 1, col: 0))
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let undo = UndoManager()
      undo.groupsByEvent = false
      vm.undoManager = undo
      func step(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
      }
      step { vm.protectSheet(password: "") }
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      vm.findQuery = "Open"
      vm.findReplaceText = "Closed"
      vm.showFindBar(replace: true)
      var replaced = 0
      step { replaced = vm.replaceAll() }
      let a1 = vm.activeSheet.cell(at: .origin).raw
      let a2 = vm.activeSheet.cell(at: CellAddress(row: 1, col: 0)).raw
      let ok = replaced == 1 && a1 == "Open" && a2 == "Closed" && vm.protectionNotice != nil
      return Result(
        name: name, passed: ok,
        detail: "replaced \(replaced), A1 \(a1), A2 \(a2), notice \(vm.protectionNotice != nil)")
    }

    /// View > Gridlines off hides the sheet's gridlines (headers keep theirs), Undo shows them,
    /// and the setting is saved (round two, X2).
    @MainActor
    private static func gridlinesCanBeHidden() -> Result {
      let name = "gridlines can be hidden"
      var sheet = Sheet(name: "Invoice")
      sheet.setCell(Cell(raw: "Total"), at: CellAddress(row: 1, col: 1))
      // Pixels that differ from the sheet's background (the most common color in the area),
      // light mode or dark.
      func offBackground(_ snap: GridSnapshot?, xs: StrideTo<Int>, ys: StrideTo<Int>) -> Int {
        guard let snap else { return -1 }
        var samples: [Double] = []
        for y in ys {
          for x in xs {
            let color = snap.color(at: NSPoint(x: x, y: y), fromTop: true)
            samples.append(Double((color.usingColorSpace(.deviceRGB) ?? color).brightnessComponent))
          }
        }
        var counts: [Int: Int] = [:]
        for value in samples { counts[Int((value * 100).rounded()), default: 0] += 1 }
        let background = Double(counts.max { $0.value < $1.value }?.key ?? 0) / 100
        return samples.filter { abs($0 - background) > 0.03 }.count
      }
      // Lines in the cell area, away from the text.
      func linePixels(_ snap: GridSnapshot?) -> Int {
        offBackground(
          snap, xs: stride(from: 300, to: 860, by: 7), ys: stride(from: 160, to: 500, by: 1))
      }
      // The column headers along the top keep their lines either way.
      func headerPixels(_ snap: GridSnapshot?) -> Int {
        offBackground(
          snap, xs: stride(from: 60, to: 860, by: 1), ys: stride(from: 2, to: 20, by: 3))
      }
      let shown = snapshotGrid(sheet: sheet)
      var hiddenSheet = sheet
      hiddenSheet.fileExtras.hidesGridlines = true
      let hidden = snapshotGrid(sheet: hiddenSheet)

      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let undo = UndoManager()
      undo.groupsByEvent = false
      vm.undoManager = undo
      undo.beginUndoGrouping()
      vm.toggleGridlines()
      undo.endUndoGrouping()
      let off = !vm.showsGridlines
      let saved =
        (try? XLSXCodec.importWorkbook(from: XLSXCodec.exportWorkbook(vm.workbook)))?
        .activeSheet.fileExtras.hidesGridlines == true
      undo.undo()
      let back = vm.showsGridlines
      let ok =
        linePixels(shown) > 100 && linePixels(hidden) == 0 && headerPixels(hidden) > 20
        && off && saved && back
      return Result(
        name: name, passed: ok,
        detail:
          "line pixels shown \(linePixels(shown)) hidden \(linePixels(hidden)), header pixels hidden \(headerPixels(hidden)), off \(off), saved \(saved), undo \(back)"
      )
    }

    /// Copy put only tab-separated text on the clipboard, so Mail, Notes and Pages pasted text
    /// rather than a table (round two, P1). The clipboard is put back as it was afterwards.
    @MainActor
    private static func copyPutsATableOnTheClipboard() -> Result {
      let name = "copy puts a table on the clipboard"
      let board = NSPasteboard.general
      let saved: [[NSPasteboard.PasteboardType: Data]] = (board.pasteboardItems ?? []).map { item in
        var types: [NSPasteboard.PasteboardType: Data] = [:]
        for type in item.types { types[type] = item.data(forType: type) }
        return types
      }
      defer {
        board.clearContents()
        let items = saved.map { types -> NSPasteboardItem in
          let item = NSPasteboardItem()
          for (type, data) in types { item.setData(data, forType: type) }
          return item
        }
        if !items.isEmpty { board.writeObjects(items) }
      }
      var sheet = Sheet(name: "Q3")
      sheet.setCell(Cell(raw: "Region"), at: .origin)
      sheet.setCell(Cell(raw: "Sales"), at: CellAddress(row: 0, col: 1))
      sheet.setCell(Cell(raw: "West"), at: CellAddress(row: 1, col: 0))
      sheet.setCell(Cell(raw: "1200"), at: CellAddress(row: 1, col: 1))
      sheet.setCell(Cell(raw: "Total"), at: CellAddress(row: 2, col: 0))
      sheet.setCell(Cell(raw: "=B2*2"), at: CellAddress(row: 2, col: 1))
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      // A new sheet is calculated just after it opens, as the grid shows it.
      let deadline = Date().addingTimeInterval(3)
      while vm.displayValue(at: CellAddress(row: 2, col: 1)) != .number(2400), Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }
      vm.selectRange(from: .origin, to: CellAddress(row: 2, col: 1))
      guard vm.copySelectionToPasteboard() else {
        return Result(name: name, passed: false, detail: "copy failed")
      }
      let html = board.string(forType: .html) ?? ""
      let text = board.string(forType: .string) ?? ""
      let rows = html.components(separatedBy: "<tr>").count - 1
      let ok =
        rows == 3 && html.contains(">2400</td>") && html.contains(">West</td>")
        && text.contains("=B2*2")
      return Result(
        name: name, passed: ok,
        detail:
          "html rows \(rows), total shown \(html.contains(">2400</td>")), text keeps formula \(text.contains("=B2*2"))"
      )
    }

    /// A file's rows to repeat (here rows 2–3, under a title in row 1, nothing frozen) printed on
    /// page 1 only (round two, P2). Set from the menu item, they now head every page.
    @MainActor
    private static func rowsToRepeatPrintOnEveryPage() -> Result {
      let name = "rows to repeat print on every page"
      var sheet = Sheet(name: "Long Report")
      sheet.setCell(Cell(raw: "Q3 orders"), at: .origin)
      for (col, header) in ["Order", "Region", "Amount"].enumerated() {
        sheet.setCell(Cell(raw: header), at: CellAddress(row: 1, col: col))
        sheet.setCell(Cell(raw: "(\(header))"), at: CellAddress(row: 2, col: col))
      }
      for row in 3..<400 {
        sheet.setCell(Cell(raw: "SO-\(row)"), at: CellAddress(row: row, col: 0))
        sheet.setCell(Cell(raw: String(row * 10)), at: CellAddress(row: row, col: 2))
      }
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let undo = UndoManager()
      undo.groupsByEvent = false
      vm.undoManager = undo
      vm.selectRange(from: CellAddress(row: 1, col: 0), to: CellAddress(row: 2, col: 2))
      let title = vm.rowsToRepeatTitle
      undo.beginUndoGrouping()
      vm.setRowsToRepeat()
      undo.endUndoGrouping()
      var options = SpreadsheetPrintOptions.default(for: vm)
      options.scale = .normal
      guard vm.printTitleRows == 1...2, options.repeatFrozenRows,
        let page = options.pages(for: vm).first
      else {
        return Result(
          name: name, passed: false, detail: "titles \(String(describing: vm.printTitleRows))")
      }
      let grid = SpreadsheetPrintNSView(
        sheet: page.sheet, range: page.range, showGridlines: true, showHeadings: true,
        hiddenRows: page.hiddenRows)
      let layout = SpreadsheetPrintLayout(gridView: grid, sheet: page.sheet, options: options)
      // Later pages: headings, the two title rows, then the page's own rows.
      let titleBand = grid.rowYs[1]
      let repeated = layout.pages.dropFirst().allSatisfy {
        $0.yBands.count == 3 && $0.yBands[1].origin == titleBand
      }
      undo.undo()
      let cleared = vm.printTitleRows == nil
      let ok =
        title == "Repeat Rows 2–3 on Each Page" && layout.pages.count >= 3 && repeated && cleared
      return Result(
        name: name, passed: ok,
        detail:
          "\(title); \(layout.pages.count) pages, titles on every later page \(repeated), undo clears \(cleared)"
      )
    }

    /// =SUM(A1:A3 typed and committed showed #ERROR! (round two, E1). It is closed now, and the
    /// formula bar shows the closed formula; Undo empties the cell.
    @MainActor
    private static func missingBracketIsClosedOnReturn() -> Result {
      let name = "missing bracket is closed on return"
      var sheet = Sheet(name: "S")
      for row in 0..<3 { sheet.setCell(Cell(raw: "\(row + 1)"), at: CellAddress(row: row, col: 0)) }
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let undo = UndoManager()
      undo.groupsByEvent = false
      vm.undoManager = undo
      let b1 = CellAddress(row: 0, col: 1)
      vm.select(b1)
      undo.beginUndoGrouping()
      _ = vm.beginTyping("=")
      vm.editText = "=SUM(A1:A3"
      vm.commitEdit()
      undo.endUndoGrouping()
      let deadline = Date().addingTimeInterval(2)
      while vm.displayValue(at: b1) != .number(6), Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }
      let raw = vm.activeSheet.cell(at: b1).raw
      let value = vm.displayValue(at: b1)
      vm.select(b1)
      let bar = vm.editText
      undo.undo()
      let undone = vm.activeSheet.cell(at: b1).raw
      let ok = raw == "=SUM(A1:A3)" && value == .number(6) && bar == "=SUM(A1:A3)" && undone.isEmpty
      return Result(
        name: name, passed: ok,
        detail: "B1 \(raw) = \(value.displayString), formula bar \(bar), after undo '\(undone)'")
    }
  }
#endif
