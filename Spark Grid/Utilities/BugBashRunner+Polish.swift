import AppKit
import Foundation
import PDFKit
import SparkGridCore
import SwiftUI

#if DEBUG
  /// Checks from the 1.10 polish pass (Dec 8): things found by using Spark Grid for real tasks.
  extension BugBashRunner {
    @MainActor
    static func runPolish() -> [Result] {
      [
        returnOnASelectedCellEdits(),
        templateWorkbookIsNamedAfterIt(),
        printedChartsAppear(),
        repeatedCategoriesKeepTheirOwnBars(),
        cancellingANewPivotLeavesNoSheet(),
        statusBarSumSkipsDates(),
        insertChartDialogRenders(),
        everyCategoryIsLabelledWhenThereIsRoom(),
      ] + runRound2()
    }

    /// A grid in a real window, showing `workbook`, for sending it keys.
    @MainActor
    static func polishGrid(_ workbook: Workbook) -> (
      grid: SpreadsheetGridNSView, viewModel: SpreadsheetViewModel, window: NSWindow
    ) {
      let frame = NSRect(x: 0, y: 0, width: 900, height: 600)
      let grid = SpreadsheetGridNSView(frame: frame)
      let window = NSWindow(
        contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = grid
      window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
      window.orderFrontRegardless()
      let viewModel = SpreadsheetViewModel(workbook: workbook)
      grid.viewModel = viewModel
      grid.layoutSubtreeIfNeeded()
      grid.display()
      window.makeFirstResponder(grid)
      return (grid, viewModel, window)
    }

    @MainActor
    static func sendKey(_ code: UInt16, characters: String, to window: NSWindow) {
      for type in [NSEvent.EventType.keyDown, .keyUp] {
        if let event = NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, characters: characters,
          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        {
          window.sendEvent(event)
        }
      }
    }

    /// Return on a selected cell, not being typed in, starts typing in it. In a test copy driven
    /// from outside, Return selected the whole block around the cell instead (Dec 8).
    @MainActor
    private static func returnOnASelectedCellEdits() -> Result {
      let name = "return on a selected cell edits"
      let (grid, viewModel, window) = polishGrid(WorkbookTemplate.monthlyBudget.makeWorkbook())
      defer {
        grid.hideEditor(commit: false)
        window.orderOut(nil)
        window.close()
      }
      viewModel.select(CellAddress(row: 12, col: 2))
      sendKey(36, characters: "\r", to: window)
      let range = viewModel.selectionRange.normalized
      guard range.minRow == 12, range.maxRow == 12, range.minCol == 2, range.maxCol == 2 else {
        return Result(
          name: name, passed: false,
          detail: "selection became rows \(range.minRow + 1)…\(range.maxRow + 1), "
            + "columns \(range.minCol + 1)…\(range.maxCol + 1)"
        )
      }
      return Result(
        name: name, passed: true,
        detail: "C13 stays selected; editing \(viewModel.isEditing)")
    }

    /// A workbook made from a template is called after it, as on iPad; it was "Untitled".
    @MainActor
    private static func templateWorkbookIsNamedAfterIt() -> Result {
      let name = "template workbook is named after it"
      let store = SpreadsheetDocumentStore()
      store.newDocument(from: .monthlyBudget)
      let ok =
        store.titleName == "Monthly Budget" && store.fileURL == nil && !store.isDirty
        && store.shareFilename == "Monthly Budget.xlsx"
      return Result(
        name: name, passed: ok,
        detail: "title \(store.titleName), share \(store.shareFilename), dirty \(store.isDirty)")
    }

    /// Print and Export as PDF drew cells only, so charts were left off the page.
    @MainActor
    private static func printedChartsAppear() -> Result {
      let name = "printed charts appear"
      var sales = Sheet(name: "Sales")
      let rows = [["Region", "Amount"], ["West", "120"], ["East", "80"]]
      for (r, row) in rows.enumerated() {
        for (c, text) in row.enumerated() {
          sales.setCell(Cell(raw: text), at: CellAddress(row: r, col: c))
        }
      }
      let range = CellRange(start: .origin, end: CellAddress(row: 2, col: 1))
      sales.charts = [
        SheetChart(title: "Sales by Region", dataRange: range, anchorRow: 4, anchorCol: 0)
      ]
      var other = Sheet(name: "Only a chart")
      other.charts = [
        SheetChart(
          title: "Second Sheet Chart", dataRange: range, anchorRow: 1, anchorCol: 1, rowSpan: 8,
          colSpan: 5)
      ]
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sales, other]))
      var options = SpreadsheetPrintOptions.default(for: vm)
      options.scope = .workbook
      let pages = options.pages(for: vm)
      guard pages.count == 2, pages.allSatisfy({ $0.drawings.count == 1 }),
        pages[0].range.normalized.maxRow >= 15
      else {
        return Result(
          name: name, passed: false,
          detail: "pages \(pages.count), drawings \(pages.map(\.drawings.count)), "
            + "rows \(pages.map { $0.range.normalized.maxRow + 1 })")
      }
      do {
        let result = try SpreadsheetPDFExporter.pdfData(
          pages: pages, options: options, workbook: vm.workbook)
        if ProcessInfo.processInfo.environment["SPARK_GRID_PDF_DUMP"] != nil {
          try? result.data.write(
            to: FileManager.default.temporaryDirectory.appendingPathComponent("bugbash-charts.pdf"))
        }
        let pdf = PDFDocument(data: result.data)
        let text = (0..<(pdf?.pageCount ?? 0)).map { pdf?.page(at: $0)?.string ?? "" }
          .joined(separator: " ")
        let ok = text.contains("Sales by Region") && text.contains("Second Sheet Chart")
        return Result(
          name: name, passed: ok,
          detail: ok
            ? "both charts in the PDF as text"
            : "PDF text: \(text.replacingOccurrences(of: "\n", with: " ").prefix(120))")
      } catch {
        return Result(name: name, passed: false, detail: error.localizedDescription)
      }
    }

    /// Rows with the same category stacked on one bar while the axis fit one row (iPad, kept
    /// charts on Mac), so bars ran out of the chart.
    @MainActor
    private static func repeatedCategoriesKeepTheirOwnBars() -> Result {
      let name = "repeated categories keep their own bars"
      let keys = ImportedChartPlot.positionalLabels(["West", "East", "West", "West"])
      let shown = keys.map { $0.replacingOccurrences(of: "\u{200B}", with: "") }
      let ok = Set(keys).count == 4 && shown == ["West", "East", "West", "West"]
      return Result(name: name, passed: ok, detail: "\(Set(keys).count) distinct, shown \(shown)")
    }

    /// Cancel in the fields dialog of a new pivot left an empty "Pivot N" sheet.
    @MainActor
    private static func cancellingANewPivotLeavesNoSheet() -> Result {
      let name = "cancelling a new pivot leaves no sheet"
      var data = Sheet(name: "Data")
      for (row, values) in [["Region", "Amount"], ["West", "10"], ["East", "20"]].enumerated() {
        for (col, value) in values.enumerated() {
          data.setCell(Cell(raw: value), at: CellAddress(row: row, col: col))
        }
      }
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [data]))
      let undo = UndoManager()
      undo.groupsByEvent = false
      vm.undoManager = undo
      vm.select(CellAddress(row: 1, col: 0))
      // The step is deferred, so nothing is recorded yet (an empty group would itself count).
      let made = vm.createPivot(deferringUndo: true)
      guard let pivot = made, vm.workbook.sheets.count == 2 else {
        return Result(name: name, passed: false, detail: "pivot not made")
      }
      vm.discardNewPivot(pivot.id)
      let afterCancel =
        "\(vm.workbook.sheets.map(\.name)) undo \(undo.canUndo) redo \(undo.canRedo)"
      let cancelled =
        vm.workbook.sheets.map(\.name) == ["Data"] && !undo.canUndo && !undo.canRedo
      // Update keeps it, as one undo step that takes the sheet away.
      let kept = vm.createPivot(deferringUndo: true)
      guard let second = kept else {
        return Result(name: name, passed: false, detail: "second pivot not made")
      }
      undo.beginUndoGrouping()
      vm.keepNewPivot(second.id)
      undo.endUndoGrouping()
      let keptSheets = vm.workbook.sheets.count
      undo.undo()
      let undone = vm.workbook.sheets.map(\.name) == ["Data"]
      return Result(
        name: name, passed: cancelled && keptSheets == 2 && undone,
        detail:
          "cancelled \(cancelled) (\(afterCancel)), kept \(keptSheets) sheets, undone \(undone)")
    }

    /// Selecting a table with a Date column added the date serials into Sum.
    @MainActor
    private static func statusBarSumSkipsDates() -> Result {
      let name = "status bar sum skips dates"
      var date = CellFormat()
      date.numberFormat = .date
      date.formatCode = "m/d/yyyy"
      var sheet = Sheet(name: "S")
      for (row, serial) in [46329, 46330].enumerated() {
        var cell = Cell(raw: String(serial))
        cell.format = date
        sheet.setCell(cell, at: CellAddress(row: row, col: 0))
      }
      sheet.setCell(Cell(raw: "100"), at: CellAddress(row: 0, col: 1))
      sheet.setCell(Cell(raw: "50"), at: CellAddress(row: 1, col: 1))
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      vm.selectRange(from: .origin, to: CellAddress(row: 1, col: 1))
      guard let mixed = vm.selectionStats else {
        return Result(name: name, passed: false, detail: "no stats")
      }
      let sum = vm.selectionStatText(.sum, in: mixed)
      let average = vm.selectionStatText(.average, in: mixed)
      let numbers = vm.selectionStatText(.countNumbers, in: mixed)
      vm.selectRange(from: .origin, to: CellAddress(row: 1, col: 0))
      guard let dates = vm.selectionStats else {
        return Result(name: name, passed: false, detail: "no date stats")
      }
      let dateSum = vm.selectionStatText(.sum, in: dates)
      let latest = vm.selectionStatText(.maximum, in: dates)
      let ok =
        sum == "150" && average == "75" && numbers == "4" && dateSum == nil
        && latest == "11/4/2026"
      return Result(
        name: name, passed: ok,
        detail: "sum \(sum ?? "-") avg \(average ?? "-") numbers \(numbers ?? "-") "
          + "dates: sum \(dateSum ?? "-") max \(latest ?? "-")")
    }

    /// Insert Chart draws (its type tiles' labels were checked by eye; set
    /// SPARK_GRID_INSERT_CHART_PNG to keep insert-chart.png in the temporary folder).
    @MainActor
    private static func insertChartDialogRenders() -> Result {
      let name = "insert chart dialog renders"
      var sheet = Sheet(name: "S")
      for (row, values) in [["Region", "Amount"], ["West", "10"], ["East", "20"]].enumerated() {
        for (col, value) in values.enumerated() {
          sheet.setCell(Cell(raw: value), at: CellAddress(row: row, col: col))
        }
      }
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      vm.selectRange(from: .origin, to: CellAddress(row: 2, col: 1))
      let renderer = ImageRenderer(content: InsertChartSheet(viewModel: vm).fixedSize())
      renderer.scale = 2
      guard let image = renderer.cgImage else {
        return Result(name: name, passed: false, detail: "no image")
      }
      if ProcessInfo.processInfo.environment["SPARK_GRID_INSERT_CHART_PNG"] != nil {
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(
          to: FileManager.default.temporaryDirectory.appendingPathComponent("insert-chart.png"))
      }
      return Result(
        name: name, passed: image.width > 400, detail: "\(image.width)x\(image.height)")
    }

    /// Eight short names under a wide chart showed six: labels were thinned to about six.
    @MainActor
    private static func everyCategoryIsLabelledWhenThereIsRoom() -> Result {
      let name = "every category is labelled when there is room"
      let names = ["West", "East", "West", "North", "South", "East", "West", "North"]
      let wide = ChartCategoryLabelLayout.labelIndexes(labels: names, plotWidth: 420, fontSize: 8)
      let narrow = ChartCategoryLabelLayout.labelIndexes(
        labels: names, plotWidth: 120, fontSize: 8)
      let many = ChartCategoryLabelLayout.labelIndexes(
        labels: (1...40).map { "Week \($0)" }, plotWidth: 420, fontSize: 8)
      let ok =
        wide == Array(0..<8) && narrow.count == 6 && narrow.last == 7 && many.count < 40
        && many.last == 39
      return Result(
        name: name, passed: ok,
        detail: "wide \(wide.count), narrow \(narrow.count), 40 weeks \(many.count)")
    }
  }
#endif
