import SparkGridCore
import UIKit

/// Pivot tables on iPad (Nov 25), as the Mac's Data › PivotTable: a summary of a range drawn as
/// cells on its own sheet, worked out by the engine's `PivotTable`. Its settings stay with that
/// sheet (`sparkPivots`), so it can be edited and refreshed from its source, on either app.
extension WorkbookDocument {
  /// The range a new pivot table would summarize: the selection, or the filled block around the
  /// cell. It needs a header row and at least one row of data.
  func newPivotSource(_ selection: CellRange) -> CellRange? {
    let n = selection.normalized
    let single = n.minRow == n.maxRow && n.minCol == n.maxCol
    guard
      let range = single
        ? contiguousRegion(around: CellAddress(row: n.minRow, col: n.minCol)) : selection
    else { return nil }
    let r = range.normalized
    guard r.maxRow > r.minRow, r.maxRow - r.minRow < 1_000_000 else { return nil }
    return CellRange(
      start: CellAddress(row: r.minRow, col: r.minCol),
      end: CellAddress(row: r.maxRow, col: r.maxCol))
  }

  /// The pivot table drawn under `cell` on this sheet, or the sheet's first.
  func pivot(at cell: CellAddress) -> SheetPivot? {
    let pivots = activeSheet.fileExtras.sparkPivots
    return pivots.first { $0.anchor == cell || $0.drawnRange?.contains(cell) == true }
      ?? pivots.first
  }

  /// Pivot tables on this sheet: Spark Grid's and ones another app saved.
  var hasPivots: Bool {
    !activeSheet.fileExtras.sparkPivots.isEmpty || !activeSheet.fileExtras.pivotTables.isEmpty
  }

  private func pivotSourceSheet(_ pivot: SheetPivot, in book: Workbook? = nil) -> Sheet? {
    (book ?? workbook).sheets.first {
      $0.name.caseInsensitiveCompare(pivot.sourceSheet) == .orderedSame
    }
  }

  /// The source's column names, in order; blank headers are named by position.
  func pivotFieldNames(_ pivot: SheetPivot) -> [String] {
    guard let sheet = pivotSourceSheet(pivot) else { return [] }
    let n = pivot.sourceRange.normalized
    return (n.minCol...n.maxCol).map { col in
      let name = PivotTable.label(
        for: engine.displayValue(at: CellAddress(row: n.minRow, col: col), sheet: sheet))
      return name == "(blank)" ? "Column \(col - n.minCol + 1)" : name
    }
  }

  /// The source rows under the header.
  func pivotRecords(_ pivot: SheetPivot) -> [[CellValue]] {
    guard let sheet = pivotSourceSheet(pivot) else { return [] }
    let n = pivot.sourceRange.normalized
    guard n.maxRow > n.minRow else { return [] }
    return ((n.minRow + 1)...n.maxRow).map { row in
      (n.minCol...n.maxCol).map { col in
        engine.displayValue(at: CellAddress(row: row, col: col), sheet: sheet)
      }
    }
  }

  /// A field's item labels, sorted as the Mac sorts them, for filter choices.
  func pivotItems(_ pivot: SheetPivot, field: Int, group: PivotDefinition.DateGroup?)
    -> [String]
  {
    // One item per label, whatever its case, as the table and Excel show them.
    PivotTable.items(records: pivotRecords(pivot), field: field, group: group)
  }

  /// Whether a field's cells are dates, so it can be grouped by year, quarter, month or day.
  func pivotFieldIsDate(_ pivot: SheetPivot, field: Int) -> Bool {
    guard let sheet = pivotSourceSheet(pivot) else { return false }
    let n = pivot.sourceRange.normalized
    let col = n.minCol + field
    guard col <= n.maxCol, n.maxRow > n.minRow else { return false }
    var dates = 0
    var others = 0
    for row in (n.minRow + 1)...min(n.maxRow, n.minRow + 200) {
      let cell = sheet.cell(at: CellAddress(row: row, col: col))
      guard !cell.raw.isEmpty else { continue }
      let format = cell.format ?? CellFormat()
      let isDate =
        format.numberFormat == .date
        || format.formatCode.map { ExcelFormatCode.numberFormatKind(for: $0) == .date } == true
      if isDate { dates += 1 } else { others += 1 }
    }
    return dates > 0 && dates >= others
  }

  /// Whether a field holds numbers (summed when added to Values) rather than text (counted).
  func pivotFieldIsNumeric(_ pivot: SheetPivot, field: Int) -> Bool {
    pivotRecords(pivot).contains { record in
      if field < record.count, case .number = record[field] { return true }
      return false
    }
  }

  /// A pivot table of `source`, not yet in the workbook: `addPivot` puts it on a new sheet once
  /// its fields are chosen, so Cancel leaves no empty "Pivot n" sheet (1.10 bug hunt, Dec 8).
  func newPivot(from source: CellRange) -> SheetPivot {
    SheetPivot(
      name: "PivotTable\(nextPivotNumber)", sourceSheet: activeSheet.name, sourceRange: source,
      anchor: CellAddress(row: 2, col: 0), definition: PivotDefinition())
  }

  private var nextPivotNumber: Int {
    let used = Set(workbook.sheets.map { $0.name.lowercased() })
    var number = 1
    while used.contains("pivot \(number)") { number += 1 }
    return number
  }

  /// Puts `pivot` (from `newPivot`) on a new sheet "Pivot n", drawn with `definition`, and shows
  /// it. One Undo step. False when the sheet can't be made.
  @discardableResult
  func addPivot(_ pivot: SheetPivot, definition: PivotDefinition, undoManager: UndoManager?)
    -> Bool
  {
    var copy = workbook
    guard commands.apply(id: "sheet.add", arguments: [:], to: &copy).ok else { return false }
    let index = copy.sheets.count - 1
    guard
      commands.apply(
        id: "sheet.rename",
        arguments: ["sheet": copy.sheets[index].name, "name": "Pivot \(nextPivotNumber)"],
        to: &copy
      ).ok
    else { return false }
    copy.sheets[index].fileExtras.sparkPivots.append(pivot)
    copy.sheets[index].setCell(
      Cell(raw: "Choose fields with Data › Edit PivotTable."), at: .origin)
    copy.activeSheetIndex = index
    draw(pivot.id, definition: definition, in: &copy)
    replaceRebuilding(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "PivotTable"))
    return true
  }

  /// Works out `pivot` with `definition` and draws it in place of what it drew before, bold where
  /// the engine says (totals and headers). One Undo step. The pivot is on this sheet.
  func applyPivot(_ id: UUID, definition: PivotDefinition, undoManager: UndoManager?) {
    var copy = workbook
    guard draw(id, definition: definition, in: &copy) else { return }
    replaceRebuilding(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "PivotTable"))
  }

  /// Draws one pivot table into `book`'s active sheet; false when it isn't there.
  @discardableResult
  private func draw(_ id: UUID, definition: PivotDefinition, in book: inout Workbook) -> Bool {
    var sheet = book.activeSheet
    guard let index = sheet.fileExtras.sparkPivots.firstIndex(where: { $0.id == id }) else {
      return false
    }
    var pivot = sheet.fileExtras.sparkPivots[index]
    let names = pivotFieldNames(pivot)
    let table = PivotTable.calculate(
      headers: names, records: pivotRecords(pivot), definition: definition)
    let grid = (table?.cells ?? []).map { $0.map(Self.pivotCellText) }
    let height = grid.count
    let width = grid.map(\.count).max() ?? 0
    // What the last drawing covered beyond the new one is cleared.
    let rows = max(pivot.drawnRows, height)
    let cols = max(pivot.drawnColumns, width)
    let bold = table?.boldRows ?? []
    for r in 0..<rows {
      for c in 0..<cols {
        let address = CellAddress(row: pivot.anchor.row + r, col: pivot.anchor.col + c)
        var cell = sheet.cell(at: address)
        cell.raw = r < grid.count && c < grid[r].count ? grid[r][c] : ""
        var format = cell.format ?? CellFormat()
        format.bold = bold.contains(r) && r < height
        cell.format = format == CellFormat() ? nil : format
        sheet.setCell(cell, at: address)
      }
    }
    // The note on a new, empty pivot table goes once fields are chosen.
    if table != nil, sheet.cell(at: .origin).raw.hasPrefix("Choose fields with") {
      sheet.setCell(Cell(), at: .origin)
    }
    pivot.definition = definition
    pivot.drawnRows = height
    pivot.drawnColumns = width
    pivot.fieldNames = names
    sheet.fileExtras.sparkPivots[index] = pivot
    syncLinkedFilePivot(pivot, sheet: &sheet, book: &book)
    book.activeSheet = sheet
    return true
  }

  /// Draws every pivot table on this sheet again from its source. One another app saved is
  /// worked out by Spark Grid and drawn where it was; that app's table stays in the file and
  /// rebuilds itself when the file next opens there. One Undo step. Returns the tables left as
  /// the file drew them, with why.
  @discardableResult
  func refreshPivots(undoManager: UndoManager?) -> [String] {
    var copy = workbook
    var skipped: [String] = []
    let linked = Set(copy.activeSheet.fileExtras.sparkPivots.compactMap(\.linkedFilePivot))
    for part in copy.activeSheet.fileExtras.pivotTables {
      let name = ExcelPivotReader.name(of: part.xml) ?? String(localized: "A pivot table")
      if linked.contains(name) { continue }
      guard let cache = copy.pivotCaches.first(where: { $0.cacheID == part.cacheID }) else {
        skipped.append("\(name): \(ExcelPivotReader.Unsupported.noSource.reason)")
        continue
      }
      switch ExcelPivotReader.read(
        pivotXML: part.xml, cacheDefinitionXML: cache.definitionXML, workbook: copy)
      {
      case .failure(let why):
        skipped.append("\(name): \(why.reason)")
      case .success(let info):
        let n = info.location.normalized
        copy.activeSheet.fileExtras.sparkPivots.append(
          SheetPivot(
            name: info.name, sourceSheet: info.sourceSheet, sourceRange: info.sourceRange,
            anchor: CellAddress(row: n.minRow, col: n.minCol), definition: info.definition,
            drawnRows: n.maxRow - n.minRow + 1, drawnColumns: n.maxCol - n.minCol + 1,
            linkedFilePivot: info.name))
      }
    }
    for pivot in copy.activeSheet.fileExtras.sparkPivots {
      draw(pivot.id, definition: pivot.definition, in: &copy)
    }
    if copy != workbook {
      replaceRebuilding(with: copy, undoManager: undoManager)
      undoManager?.setActionName(String(localized: "Refresh PivotTable"))
    }
    return skipped
  }

  /// Keeps another app's pivot table in step with Spark Grid's drawing of it, as on the Mac.
  private func syncLinkedFilePivot(_ pivot: SheetPivot, sheet: inout Sheet, book: inout Workbook) {
    guard let name = pivot.linkedFilePivot, let drawn = pivot.drawnRange,
      let index = sheet.fileExtras.pivotTables.firstIndex(where: {
        ExcelPivotReader.name(of: $0.xml) == name
      })
    else { return }
    sheet.fileExtras.pivotTables[index].xml = ExcelPivotReader.pivotXML(
      sheet.fileExtras.pivotTables[index].xml, coveringAlso: drawn)
    let cacheID = sheet.fileExtras.pivotTables[index].cacheID
    if let cache = book.pivotCaches.firstIndex(where: { $0.cacheID == cacheID }),
      !ExcelPivotReader.refreshesOnLoad(book.pivotCaches[cache].definitionXML)
    {
      book.pivotCaches[cache].definitionXML = ExcelPivotReader.cacheDefinitionXML(
        refreshingOnLoad: book.pivotCaches[cache].definitionXML)
    }
  }

  /// The part a chart shows: the header and item rows, without grand totals, as on the Mac.
  func pivotChartRange(_ pivot: SheetPivot) -> CellRange? {
    let definition = pivot.definition
    let totalColumns = definition.columns.isEmpty ? 0 : definition.values.count
    let height = pivot.drawnRows - (definition.values.isEmpty ? 0 : 1)
    let width = pivot.drawnColumns - totalColumns
    guard height >= 2, width >= 1 else { return nil }
    return CellRange(
      start: pivot.anchor,
      end: CellAddress(row: pivot.anchor.row + height - 1, col: pivot.anchor.col + width - 1))
  }

  /// Text a pivot cell is written as; whole numbers have no decimal point.
  static func pivotCellText(_ cell: PivotCell) -> String {
    switch cell {
    case .blank:
      return ""
    case .number(let n):
      if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
      return String(n)
    case .text(let text):
      return text.replacingOccurrences(of: "\t", with: " ")
        .replacingOccurrences(of: "\n", with: " ")
    }
  }
}
