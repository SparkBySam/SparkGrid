import Foundation
import SparkGridCore
import UIKit

/// Export, AutoSum, Goal Seek and fonts on iPad (Nov 23), with the engine code the Mac uses.
extension WorkbookDocument {
  // MARK: - Export

  /// The kinds of file Share can make, as the Mac's Save As offers them.
  enum ExportKind: String, CaseIterable, Identifiable {
    case xlsx, csv, tsv, ods, html
    var id: String { rawValue }

    var title: String {
      switch self {
      case .xlsx: String(localized: "Workbook (.xlsx)")
      case .csv: String(localized: "CSV, this sheet (.csv)")
      case .tsv: String(localized: "Tab-separated text, this sheet (.tsv)")
      case .ods: String(localized: "OpenDocument (.ods)")
      case .html: String(localized: "Web page (.html)")
      }
    }
  }

  /// Writes the workbook as `kind` into a temporary file named after `name`, for Share. Results
  /// are saved with formulas, as the Mac's save writes them.
  func exportFile(_ kind: ExportKind, name: String) throws -> URL {
    let prepared = FormulaCacheWriter.prepare(workbook, stamp: engine.formulaSaveStamp())
    let data: Data
    switch kind {
    case .xlsx: data = try XLSXCodec.exportWorkbook(prepared, includeFormulaCaches: true)
    case .csv: data = Data(CSVCodec.exportCSV(from: prepared.activeSheet).utf8)
    case .tsv: data = Data(CSVCodec.exportTSV(from: prepared.activeSheet).utf8)
    case .ods: data = try ODSExporter.exportWorkbook(prepared)
    case .html: data = Data(HTMLExporter.export(prepared, title: name).utf8)
    }
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let safe = name.replacingOccurrences(of: "/", with: "-")
    let url = folder.appendingPathComponent(safe.isEmpty ? "Workbook" : safe)
      .appendingPathExtension(kind.rawValue)
    try data.write(to: url, options: .atomic)
    return url
  }

  // MARK: - AutoSum (the Mac's `autoSum`)

  enum AutoSumFunction: String, CaseIterable {
    case sum = "SUM"
    case average = "AVERAGE"
    case count = "COUNT"
    case max = "MAX"
    case min = "MIN"

    var title: String {
      switch self {
      case .sum: String(localized: "Sum")
      case .average: String(localized: "Average")
      case .count: String(localized: "Count Numbers")
      case .max: String(localized: "Max")
      case .min: String(localized: "Min")
      }
    }
  }

  /// One cell: a total of the numbers above it, or else to its left. A range: a total under each
  /// column with numbers. Returns the cell the last total went in, to select.
  @discardableResult
  func autoSum(_ function: AutoSumFunction, over range: CellRange, undoManager: UndoManager?)
    -> CellAddress?
  {
    let sheet = activeSheet
    if range.start == range.end {
      let target = range.start
      guard
        let block = numberRun(from: target, rowStep: -1, colStep: 0)
          ?? numberRun(from: target, rowStep: 0, colStep: -1)
      else { return nil }
      return setCell(
        "=\(function.rawValue)(\(block.a1Label))", at: target, undoManager: undoManager)
        ? target : nil
    }
    // A whole column or row stops at the filled part of the sheet, so the total goes under it.
    let n = range.normalized
    guard let filled = sheet.populatedBounds?.normalized else { return nil }
    let lastRow = min(n.maxRow, filled.maxRow)
    let lastCol = min(n.maxCol, filled.maxCol)
    guard n.minRow <= lastRow, n.minCol <= lastCol else { return nil }
    var last: CellAddress?
    undoManager?.beginUndoGrouping()
    defer {
      undoManager?.endUndoGrouping()
      undoManager?.setActionName(String(localized: "AutoSum"))
    }
    for col in n.minCol...lastCol {
      let top = CellAddress(row: n.minRow, col: col)
      let bottom = CellAddress(row: lastRow, col: col)
      let hasNumber = (n.minRow...lastRow).contains {
        value(at: CellAddress(row: $0, col: col)).asNumber != nil
      }
      guard hasNumber else { continue }
      var below = lastRow + 1
      while !activeSheet.cell(at: CellAddress(row: below, col: col)).raw.isEmpty { below += 1 }
      let target = CellAddress(row: below, col: col)
      if setCell(
        "=\(function.rawValue)(\(CellRange(start: top, end: bottom).a1Label))", at: target,
        undoManager: undoManager)
      {
        last = target
      }
    }
    return last
  }

  private func numberRun(from start: CellAddress, rowStep: Int, colStep: Int) -> CellRange? {
    var end: CellAddress?
    var first: CellAddress?
    var row = start.row + rowStep
    var col = start.col + colStep
    while row >= 0, col >= 0 {
      let address = CellAddress(row: row, col: col)
      guard value(at: address).asNumber != nil else { break }
      if end == nil { end = address }
      first = address
      row += rowStep
      col += colStep
    }
    guard let first, let end else { return nil }
    return CellRange(start: first, end: end)
  }

  // MARK: - Goal Seek

  /// The sheet and cell `text` names: `B2` on the sheet in front, or `Sales!B2`.
  func locate(_ text: String) -> (sheet: Int, address: CellAddress)? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let expr = try? FormulaParser.parse("=" + trimmed), case .cellRef(let ref) = expr,
      !ref.isRowOpen, !ref.isColOpen
    else { return nil }
    guard let sheetName = ref.sheet else {
      return (workbook.activeSheetIndex, CellAddress(row: ref.row, col: ref.col))
    }
    guard
      let index = workbook.sheets.firstIndex(where: {
        $0.name.caseInsensitiveCompare(sheetName) == .orderedSame
      })
    else { return nil }
    return (index, CellAddress(row: ref.row, col: ref.col))
  }

  /// Finds the input that makes `setCell` reach `goal`, as the Mac's Goal Seek does. Nil with a
  /// message when the cells can't be used.
  func goalSeek(setCell: String, goal: Double, changingCell: String) -> Result<
    GoalSeek.Outcome, GoalSeekProblem
  > {
    guard let target = locate(setCell), let input = locate(changingCell) else {
      return .failure(
        .message(String(localized: "Give cells such as B5 or Sheet2!B5, and a number to reach.")))
    }
    let book = workbook
    switch GoalSeek.run(
      workbook: book, setSheet: book.sheets[target.sheet].name, setCell: target.address,
      goal: goal, changingSheet: book.sheets[input.sheet].name, changingCell: input.address)
    {
    case .success(let found): return .success(found)
    case .failure(.setCellHasNoFormula):
      return .failure(
        .message(
          String(
            localized: "\(setCell.uppercased()) needs a formula that depends on the cell to change."
          )))
    case .failure(.changingCellHasFormula):
      return .failure(
        .message(
          String(
            localized:
              "\(changingCell.uppercased()) holds a formula; pick a cell with a number in it.")))
    case .failure(.notANumber):
      return .failure(
        .message(String(localized: "The formula doesn't give a number. Check the cells.")))
    }
  }

  struct GoalSeekProblem: Error {
    let text: String
    static func message(_ text: String) -> GoalSeekProblem { GoalSeekProblem(text: text) }
  }

  /// Writes Goal Seek's answer into its cell, as typing it would: one Undo step.
  func keepGoalSeek(_ value: Double, at cellText: String, undoManager: UndoManager?) -> CellAddress?
  {
    guard let place = locate(cellText) else { return nil }
    if place.sheet != workbook.activeSheetIndex { selectSheet(place.sheet) }
    let text =
      value == value.rounded() && abs(value) < 1e15
      ? String(Int(value)) : String(format: "%.15g", value)
    setCell(text, at: place.address, undoManager: undoManager)
    return place.address
  }

  // MARK: - Fonts

  /// Font families on this iPad and those added to Spark Grid, for the format bar, sorted by
  /// name. Read each time, so fonts added show at once.
  @MainActor static var fontFamilies: [String] {
    CellFormatRenderer.installedFontFamilies.sorted()
  }
}
