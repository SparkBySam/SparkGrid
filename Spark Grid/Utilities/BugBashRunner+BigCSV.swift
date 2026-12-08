import AppKit
import Foundation
import SparkGridCore

#if DEBUG
  /// Opening big CSVs (Nov 28): early rows while the rest is read, Cancel putting the window
  /// back, and a file with more rows than a sheet holds opening as a new workbook.
  extension BugBashRunner {
    @MainActor
    static func bigCSVChecks() -> [Result] {
      [
        bigCSVShowsEarlyRowsReadOnly(),
        bigCSVCancelPutsTheWindowBack(),
        bigCSVPastTheRowLimitOpensAsACopy(),
        millionRowSheetStaysQuick(),
      ]
    }

    /// A 1 GB CSV opened its first 1,048,576 rows, then each click blocked the main thread for
    /// 0.5 to 2.8 s (Dec 1): row edges were worked out row by row on every reload, and the
    /// menus and toolbar walked the whole block around the selection on every redraw to see
    /// whether Insert › Table applies. Row edges must match asking every row and take a small
    /// part of the time; the menus' question must match the full answer and not walk the block.
    @MainActor
    private static func millionRowSheetStaysQuick() -> Result {
      let name = "million-row sheet stays quick"
      let rows = InputBounds.maxStructureCount
      var sheet = Sheet(name: "Big")
      var cells: [CellAddress: Cell] = [:]
      cells.reserveCapacity(rows * 2)
      for row in 0..<rows {
        cells[CellAddress(row: row, col: 0)] = Cell(raw: "r\(row)")
        cells[CellAddress(row: row, col: 1)] = Cell(raw: "\(row % 97)")
      }
      sheet.replaceCells(cells)
      // Rows that are not the default height: stored, hidden, and wrapped text.
      sheet.rowHeights[10] = 44
      sheet.rowHeights[rows - 3] = 9
      sheet.fileExtras.hiddenRows = [20, 500_000]
      var wrap = CellFormat()
      wrap.textDisplay = .wrap
      sheet.setCell(
        Cell(raw: String(repeating: "long words wrap here ", count: 12), format: wrap),
        at: CellAddress(row: 30, col: 1))
      let frame = NSRect(x: 0, y: 0, width: 820, height: 520)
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
      let started = CFAbsoluteTimeGetCurrent()
      let edges = grid.testingRowOffsetsBothWays()
      let slowSeconds = CFAbsoluteTimeGetCurrent() - started - edges.seconds
      let edgesMatch = edges.fast == edges.slow && edges.fast.count > rows

      var answersMatch = true
      var slowestAsk = 0.0
      let probes = [
        CellAddress(row: 400_000, col: 0), CellAddress(row: 0, col: 1),
        CellAddress(row: rows - 1, col: 0), CellAddress(row: 5, col: 4),
        CellAddress(row: 30, col: 2), CellAddress(row: rows + 5, col: 0),
      ]
      for address in probes {
        viewModel.select(address)
        let askStarted = CFAbsoluteTimeGetCurrent()
        let quick = viewModel.canCreateTable
        slowestAsk = max(slowestAsk, CFAbsoluteTimeGetCurrent() - askStarted)
        answersMatch = answersMatch && quick == (viewModel.newTableRange != nil)
      }
      let ok =
        edgesMatch && answersMatch && edges.seconds < 0.25 && edges.seconds * 4 < slowSeconds
        && slowestAsk < 0.05
      return Result(
        name: name, passed: ok,
        detail: String(
          format:
            "row edges match %@, %.3f s vs %.3f s row by row; table answers match %@, slowest %.4f s",
          edgesMatch ? "yes" : "no", edges.seconds, slowSeconds, answersMatch ? "yes" : "no",
          slowestAsk))
    }

    private static func writeTemporaryCSV(_ name: String, rows: Int, line: (Int) -> String) -> URL?
    {
      let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("bugbash-\(UUID().uuidString)-\(name).csv")
      var text = ""
      text.reserveCapacity(rows * 16)
      for row in 0..<rows {
        text += line(row)
        text += "\n"
      }
      do {
        try Data(text.utf8).write(to: url)
      } catch {
        return nil
      }
      return url
    }

    /// Runs the main loop until `done` or `seconds` pass.
    @MainActor
    private static func pump(seconds: Double, until done: () -> Bool) -> Bool {
      let deadline = Date().addingTimeInterval(seconds)
      while !done() {
        if Date() > deadline { return false }
        RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
      }
      return true
    }

    @MainActor
    private static func bigCSVShowsEarlyRowsReadOnly() -> Result {
      let name = "big CSV shows early rows read-only"
      let rows = 400_000
      guard
        let url = writeTemporaryCSV(
          "early", rows: rows, line: { "row \($0),\($0),12.5%,$\($0).25" })
      else { return Result(name: name, passed: false, detail: "couldn't write the CSV") }
      defer { try? FileManager.default.removeItem(at: url) }
      let store = SpreadsheetDocumentStore()
      let vm = store.attachedViewModel()
      do {
        try store.load(from: url)
      } catch {
        return Result(name: name, passed: false, detail: error.localizedDescription)
      }
      var sawEarly = 0
      var editRefused = false
      let finished = pump(seconds: 120) {
        let count = store.document.workbook.activeSheet.cells.count
        if store.isLoadingRemainder, count > 0, count < rows * 4 {
          sawEarly = max(sawEarly, count)
          // What the window does when the workbook changes under it.
          vm.setAwaitingRemainder(store.isLoadingRemainder)
          vm.withoutRecordingEdit { vm.workbook = store.document.workbook }
          if !editRefused {
            editRefused =
              !vm.applyCommand("cell.set", ["address": "A1", "raw": "typed"], incremental: true)
              && vm.activeSheet.cell(at: .origin).raw == "row 0"
          }
        }
        return !store.isOpening
      }
      let sheet = store.document.workbook.activeSheet
      let ok =
        finished && sawEarly > 0 && editRefused && sheet.cells.count == rows * 4
        && store.fileURL == url && store.importedName == nil && !store.isDirty
        && !store.isLoadingRemainder
        && sheet.cell(at: CellAddress(row: 7, col: 2)).format?.numberFormat == .percent
      return Result(
        name: name, passed: ok,
        detail:
          "finished \(finished), early cells \(sawEarly), edit refused \(editRefused), cells \(sheet.cells.count), file \(store.fileURL?.lastPathComponent ?? "none")"
      )
    }

    @MainActor
    private static func bigCSVCancelPutsTheWindowBack() -> Result {
      let name = "big CSV cancel puts the window back"
      guard
        let url = writeTemporaryCSV("cancel", rows: 1_000_000, line: { "c\($0),\($0),\($0 % 7)" })
      else { return Result(name: name, passed: false, detail: "couldn't write the CSV") }
      defer { try? FileManager.default.removeItem(at: url) }
      let store = SpreadsheetDocumentStore()
      var before = Sheet(name: "Before")
      before.setCell(Cell(raw: "kept"), at: .origin)
      store.document = SpreadsheetDocument(workbook: Workbook(sheets: [before]))
      do {
        try store.load(from: url)
      } catch {
        return Result(name: name, passed: false, detail: error.localizedDescription)
      }
      let showed = pump(seconds: 60) {
        store.document.workbook.activeSheet.name != "Before" || !store.isOpening
      }
      let wasOpening = store.isOpening
      store.cancelOpening()
      _ = pump(seconds: 1) { false }
      let sheet = store.document.workbook.activeSheet
      let ok =
        showed && wasOpening && !store.isOpening && !store.isLoadingRemainder
        && sheet.name == "Before" && sheet.cell(at: .origin).raw == "kept" && sheet.cells.count == 1
        && store.fileURL == nil && store.importedName == nil
      return Result(
        name: name, passed: ok,
        detail:
          "early rows \(showed), still opening \(wasOpening), sheet \(sheet.name) with \(sheet.cells.count) cells, file \(store.fileURL?.lastPathComponent ?? "none")"
      )
    }

    @MainActor
    private static func bigCSVPastTheRowLimitOpensAsACopy() -> Result {
      let name = "big CSV past the row limit opens as a copy"
      let limit = InputBounds.maxStructureCount
      guard
        let url = writeTemporaryCSV("long", rows: limit + 5, line: { _ in "1234" })
      else { return Result(name: name, passed: false, detail: "couldn't write the CSV") }
      defer { try? FileManager.default.removeItem(at: url) }
      let originalSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
      var details: [String] = []
      var ok = true
      for background in [true, false] {
        let store = SpreadsheetDocumentStore()
        do {
          try store.load(from: url, finishesInBackground: background)
        } catch {
          return Result(name: name, passed: false, detail: error.localizedDescription)
        }
        let finished = pump(seconds: 120) { !store.isOpening }
        // A save goes nowhere without a new name; the CSV keeps every row.
        try? store.save()
        _ = pump(seconds: 1) { false }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? -1
        let cells = store.document.workbook.activeSheet.cells.count
        let thisOK =
          finished && cells == limit && store.fileURL == nil && store.importedName != nil
          && store.openingNotice != nil && size == originalSize
        ok = ok && thisOK
        details.append(
          "\(background ? "background" : "at once"): \(cells) cells, file \(store.fileURL?.lastPathComponent ?? "none"), note \(store.openingNotice != nil), CSV size kept \(size == originalSize)"
        )
      }
      return Result(name: name, passed: ok, detail: details.joined(separator: "; "))
    }
  }
#endif
