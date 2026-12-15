import SparkGridCore
import UIKit

/// Tables and banded rows on iPad (Nov 24), as the Mac's Insert › Table and Format › Alternating
/// Row Colors, with the engine's `SheetTables` writing the table part as the Mac does.
extension WorkbookDocument {
  func tableIndex(containing address: CellAddress) -> Int? {
    activeSheet.fileExtras.tables.firstIndex { $0.range.contains(address) }
  }

  /// The block a new table covers: the selection, or the cells in use around one cell; nil when
  /// it has no rows under its header or overlaps a table.
  func newTableRange(_ selection: CellRange) -> CellRange? {
    guard let block = sortBlock(selection) else { return nil }
    let n = block.normalized
    let overlaps = activeSheet.fileExtras.tables.contains { table in
      let t = table.range.normalized
      return t.minRow <= n.maxRow && n.minRow <= t.maxRow && t.minCol <= n.maxCol
        && n.minCol <= t.maxCol
    }
    return overlaps ? nil : block
  }

  /// Makes a table with the block's first row as headers, filling in blank or repeated names.
  /// One Undo step.
  @discardableResult
  func createTable(_ selection: CellRange, undoManager: UndoManager?) -> Bool {
    guard let range = newTableRange(selection),
      refusal([range], structural: true, permission: .formatCells) == nil
    else { return false }
    let n = range.normalized
    let shown = (n.minCol...n.maxCol).map {
      displayText(at: CellAddress(row: n.minRow, col: $0))
    }
    let names = SheetTables.headerNames(shown)
    var copy = workbook
    var sheet = copy.activeSheet
    var filled: [SheetTable.FilledHeader] = []
    for (offset, name) in names.enumerated() where name != shown[offset] {
      let address = CellAddress(row: n.minRow, col: n.minCol + offset)
      filled.append(.init(column: offset, previous: sheet.cell(at: address).raw, filled: name))
      var cell = sheet.cell(at: address)
      cell.raw = name
      sheet.setCell(cell, at: address)
    }
    let identity = SheetTables.nextIdentity(in: copy)
    sheet.fileExtras.tables.append(
      SheetTable(
        range: range,
        xml: SheetTables.xml(range: range, names: names, id: identity.id, name: identity.name),
        filledHeaders: filled.isEmpty ? nil : filled))
    copy.activeSheet = sheet
    let headers = filled.map { CellAddress(row: n.minRow, col: n.minCol + $0.column) }
    replaceKeepingCells(with: copy, changed: headers, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Create Table"))
    return true
  }

  /// Keeps the cells; header names filled in when the table was made go back to what they were.
  func removeTable(at index: Int, undoManager: UndoManager?) {
    guard activeSheet.fileExtras.tables.indices.contains(index),
      refusal([], structural: true, permission: .formatCells) == nil
    else { return }
    var copy = workbook
    var sheet = copy.activeSheet
    let table = sheet.fileExtras.tables[index]
    let n = table.range.normalized
    for header in table.filledHeaders ?? [] {
      let address = CellAddress(row: n.minRow, col: n.minCol + header.column)
      guard address.col <= n.maxCol, sheet.cell(at: address).raw == header.filled else { continue }
      var cell = sheet.cell(at: address)
      cell.raw = header.previous
      sheet.setCell(cell, at: address)
    }
    sheet.fileExtras.tables.remove(at: index)
    copy.activeSheet = sheet
    let headers = (table.filledHeaders ?? []).map {
      CellAddress(row: n.minRow, col: n.minCol + $0.column)
    }
    replaceKeepingCells(with: copy, changed: headers, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Remove Table"))
  }

  func tableStyleName(at index: Int) -> String? {
    guard activeSheet.fileExtras.tables.indices.contains(index) else { return nil }
    return SheetTables.styleName(in: activeSheet.fileExtras.tables[index].xml)
  }

  func setTableStyle(_ name: String, at index: Int, undoManager: UndoManager?) {
    guard activeSheet.fileExtras.tables.indices.contains(index),
      let xml = SheetTables.settingStyle(name, in: activeSheet.fileExtras.tables[index].xml),
      refusal([], structural: true, permission: .formatCells) == nil
    else { return }
    var copy = workbook
    copy.activeSheet.fileExtras.tables[index].xml = xml
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Table Style"))
  }

  /// Fills every other row of the selection, under its header row when it has one.
  func alternateRows(
    _ range: CellRange, color: CodableColor, header: Bool, undoManager: UndoManager?
  ) {
    let n = range.normalized
    let first = header ? n.minRow + 1 : n.minRow
    guard first <= n.maxRow else { return }
    let band = CellRange(
      start: CellAddress(row: first, col: n.minCol), end: CellAddress(row: n.maxRow, col: n.maxCol))
    updateFormat(band, actionName: "Alternating Row Colors", undoManager: undoManager) {
      address, format in
      format.fillColor = (address.row - first) % 2 == 0 ? color : nil
    }
  }
}
