import Calc
import FileFormats
import Formula
import Foundation
import Functions
import GridCore
import Model
import NumberFormat

public enum SheetStructureMutation {
  public static func insertRows(into sheet: inout Sheet, at index: Int, count: Int = 1) {
    guard count > 0, index >= 0 else { return }
    // Spilled values do not move with the cells: their formulas fill them in again after.
    SpillLayout.clearSpills(in: &sheet)

    var newCells: [CellAddress: Cell] = [:]
    newCells.reserveCapacity(sheet.cells.count)
    for (address, cell) in sheet.cells {
      if address.row >= index {
        newCells[CellAddress(row: address.row + count, col: address.col)] = cell
      } else {
        newCells[address] = cell
      }
    }
    sheet.cells = newCells
    sheet.recomputePopulatedExtents()
    sheet.rebuildFormulaIngestIndex()
    sheet.rowHeights = shiftKeyedValues(sheet.rowHeights, threshold: index, delta: count)
    if sheet.frozenRows > index {
      sheet.frozenRows += count
    }
    ensureRowCapacity(&sheet, through: index + count - 1)
    shiftSheetAnnotations(&sheet, axis: .row, change: .shift(index: index, delta: count))
  }

  public static func deleteRows(in sheet: inout Sheet, at index: Int, count: Int = 1) {
    guard count > 0, index >= 0 else { return }
    // Spilled values do not move with the cells: their formulas fill them in again after.
    SpillLayout.clearSpills(in: &sheet)

    var newCells: [CellAddress: Cell] = [:]
    for (address, cell) in sheet.cells {
      if address.row >= index && address.row < index + count {
        continue
      }
      if address.row >= index + count {
        newCells[CellAddress(row: address.row - count, col: address.col)] = cell
      } else {
        newCells[address] = cell
      }
    }
    sheet.cells = newCells
    sheet.recomputePopulatedExtents()
    sheet.rebuildFormulaIngestIndex()
    sheet.rowHeights = deleteKeyedValues(sheet.rowHeights, range: index..<(index + count))
    sheet.rowHeights = shiftKeyedValues(sheet.rowHeights, threshold: index + count, delta: -count)
    sheet.frozenRows = max(0, min(sheet.frozenRows, index))
    shiftSheetAnnotations(
      &sheet, axis: .row, change: .shift(index: index, delta: -count, deleteCount: count))
  }

  public static func insertColumns(into sheet: inout Sheet, at index: Int, count: Int = 1) {
    guard count > 0, index >= 0 else { return }
    // Spilled values do not move with the cells: their formulas fill them in again after.
    SpillLayout.clearSpills(in: &sheet)

    var newCells: [CellAddress: Cell] = [:]
    newCells.reserveCapacity(sheet.cells.count)
    for (address, cell) in sheet.cells {
      if address.col >= index {
        newCells[CellAddress(row: address.row, col: address.col + count)] = cell
      } else {
        newCells[address] = cell
      }
    }
    sheet.cells = newCells
    sheet.recomputePopulatedExtents()
    sheet.rebuildFormulaIngestIndex()
    sheet.columnWidths = shiftKeyedValues(sheet.columnWidths, threshold: index, delta: count)
    if sheet.frozenColumns > index {
      sheet.frozenColumns += count
    }
    ensureColumnCapacity(&sheet, through: index + count - 1)
    shiftSheetAnnotations(&sheet, axis: .column, change: .shift(index: index, delta: count))
  }

  public static func deleteColumns(in sheet: inout Sheet, at index: Int, count: Int = 1) {
    guard count > 0, index >= 0 else { return }
    // Spilled values do not move with the cells: their formulas fill them in again after.
    SpillLayout.clearSpills(in: &sheet)

    var newCells: [CellAddress: Cell] = [:]
    for (address, cell) in sheet.cells {
      if address.col >= index && address.col < index + count {
        continue
      }
      if address.col >= index + count {
        newCells[CellAddress(row: address.row, col: address.col - count)] = cell
      } else {
        newCells[address] = cell
      }
    }
    sheet.cells = newCells
    sheet.recomputePopulatedExtents()
    sheet.rebuildFormulaIngestIndex()
    sheet.columnWidths = deleteKeyedValues(sheet.columnWidths, range: index..<(index + count))
    sheet.columnWidths = shiftKeyedValues(
      sheet.columnWidths, threshold: index + count, delta: -count)
    sheet.frozenColumns = max(0, min(sheet.frozenColumns, index))
    shiftSheetAnnotations(
      &sheet, axis: .column, change: .shift(index: index, delta: -count, deleteCount: count))
  }

  /// Why `moveRows` or `moveColumns` changed nothing.
  public static let moveRefusal =
    "That move would split a merged cell or a table, or reorder a table's columns."

  /// Moves whole rows (see `AxisMove`). Returns false, changing nothing, when the move would
  /// pull a merged cell or a table apart.
  public static func moveRows(in sheet: inout Sheet, move: AxisMove) -> Bool {
    guard canMove(sheet, axis: .row, move: move) else { return false }
    SpillLayout.clearSpills(in: &sheet)
    var newCells: [CellAddress: Cell] = [:]
    newCells.reserveCapacity(sheet.cells.count)
    for (address, cell) in sheet.cells {
      newCells[CellAddress(row: move.map(address.row), col: address.col)] = cell
    }
    sheet.cells = newCells
    sheet.recomputePopulatedExtents()
    sheet.rebuildFormulaIngestIndex()
    sheet.rowHeights = movedKeys(sheet.rowHeights, move)
    ensureRowCapacity(&sheet, through: move.windowHigh - 1)
    shiftSheetAnnotations(&sheet, axis: .row, change: .move(move))
    return true
  }

  /// Moves whole columns (see `AxisMove`). Returns false, changing nothing, when the move would
  /// pull a merged cell or a table apart, or reorder a table's columns.
  public static func moveColumns(in sheet: inout Sheet, move: AxisMove) -> Bool {
    guard canMove(sheet, axis: .column, move: move) else { return false }
    SpillLayout.clearSpills(in: &sheet)
    var newCells: [CellAddress: Cell] = [:]
    newCells.reserveCapacity(sheet.cells.count)
    for (address, cell) in sheet.cells {
      newCells[CellAddress(row: address.row, col: move.map(address.col))] = cell
    }
    sheet.cells = newCells
    sheet.recomputePopulatedExtents()
    sheet.rebuildFormulaIngestIndex()
    sheet.columnWidths = movedKeys(sheet.columnWidths, move)
    ensureColumnCapacity(&sheet, through: move.windowHigh - 1)
    shiftSheetAnnotations(&sheet, axis: .column, change: .move(move))
    return true
  }

  /// False when the move would pull a merged cell or a table apart. A table's columns are listed
  /// in order in its saved part, so a move that reorders them is refused too; its rows can be
  /// reordered, but not its header row.
  private static func canMove(_ sheet: Sheet, axis: Axis, move: AxisMove) -> Bool {
    func span(_ range: CellRange) -> (Int, Int) {
      let n = range.normalized
      return axis == .row ? (n.minRow, n.maxRow) : (n.minCol, n.maxCol)
    }
    for merge in sheet.mergedRanges {
      let (low, high) = span(merge)
      if move.splits(low, high) { return false }
    }
    for table in sheet.fileExtras.tables {
      let (low, high) = span(table.range)
      if move.splits(low, high) { return false }
      let coversWindow = low <= move.windowLow && high >= move.windowHigh - 1
      guard coversWindow else { continue }
      if axis == .column { return false }
      if XLSXCodec.tableHasHeaderRow(table.xml), low >= move.windowLow { return false }
      // Nor its totals row: it must stay last (Dec 14: a SUBTOTAL row could be dropped into
      // the middle of the table, and the file still called the new last row its totals).
      if totalsRowCount(table.xml) > 0, high - totalsRowCount(table.xml) < move.windowHigh - 1 {
        return false
      }
    }
    return true
  }

  private static func totalsRowCount(_ xml: String) -> Int {
    guard let tag = xml.range(of: #"<(\w+:)?table\b[^>]*>"#, options: .regularExpression),
      let attribute = xml[tag].range(of: #"\btotalsRowCount="\d+""#, options: .regularExpression)
    else { return 0 }
    return Int(xml[attribute].filter(\.isNumber)) ?? 0
  }

  private static func movedKeys(_ values: [Int: CGFloat], _ move: AxisMove) -> [Int: CGFloat] {
    var result: [Int: CGFloat] = [:]
    for (key, value) in values { result[move.map(key)] = value }
    return result
  }

  private enum Axis { case row, column }

  /// What happens to row or column numbers: an insert or delete shifts those after `index`; a
  /// move reorders some of them.
  enum IndexChange {
    case shift(index: Int, delta: Int, deleteCount: Int = 0)
    case move(AxisMove)

    /// Where `value` ends up, or nil when it is deleted.
    func index(_ value: Int) -> Int? {
      switch self {
      case .shift(let index, let delta, let deleteCount):
        if delta < 0 {
          let end = index + deleteCount
          if value >= index && value < end { return nil }
          if value >= end { return value + delta }
          return value
        }
        if value >= index { return value + delta }
        return value
      case .move(let move):
        return move.map(value)
      }
    }

    /// Where the span `low...high` ends up, or nil when an end is deleted.
    func span(_ low: Int, _ high: Int) -> (Int, Int)? {
      switch self {
      case .shift:
        guard let a = index(low), let b = index(high) else { return nil }
        return (a, b)
      case .move(let move):
        return move.mapSpan(low, high)
      }
    }
  }

  private static func shiftSheetAnnotations(
    _ sheet: inout Sheet,
    axis: Axis,
    change: IndexChange
  ) {
    sheet.mergedRanges = sheet.mergedRanges.compactMap {
      shiftRange($0, axis: axis, change: change)
    }
    sheet.conditionalFormats = sheet.conditionalFormats.compactMap { rule in
      guard
        let range = shiftRange(
          rule.range, axis: axis, change: change)
      else { return nil }
      var next = rule
      next.range = range
      return next
    }
    if var filter = sheet.autoFilter {
      if let range = shiftRange(
        filter.range, axis: axis, change: change)
      {
        filter.range = range
        if axis == .column {
          var shiftedRules: [Int: ColumnFilterRules] = [:]
          for (col, rules) in filter.rulesByColumn {
            if let next = shiftIndex(col, change: change) {
              shiftedRules[next] = rules
            }
          }
          filter.rulesByColumn = shiftedRules
          filter.selectedValuesByColumn = shiftColumnMap(
            filter.selectedValuesByColumn, change: change)
          filter.excludedColumns = Set(
            filter.excludedColumns.compactMap { col -> Int? in
              shiftIndex(col, change: change)
            }
          )
        }
        sheet.autoFilter = filter
      } else {
        sheet.autoFilter = nil
      }
    }
    sheet.charts = sheet.charts.compactMap { chart in
      guard
        let range = shiftRange(
          chart.dataRange, axis: axis, change: change)
      else { return nil }
      var next = chart
      next.dataRange = range
      switch axis {
      case .row:
        if let anchor = shiftIndex(
          chart.anchorRow, change: change)
        {
          next.anchorRow = anchor
        } else {
          return nil
        }
      case .column:
        if let anchor = shiftIndex(
          chart.anchorCol, change: change)
        {
          next.anchorCol = anchor
        } else {
          return nil
        }
      }
      return next
    }
    let headers = shiftFileExtras(
      &sheet.fileExtras, axis: axis, change: change)
    for (address, name) in headers where sheet.cell(at: address).raw.isEmpty {
      var cell = sheet.cell(at: address)
      cell.raw = name
      sheet.setCell(cell, at: address)
    }
    sheet.images = sheet.images.compactMap { image in
      var next = image
      switch axis {
      case .row:
        guard
          let anchor = shiftIndex(
            image.anchorRow, change: change)
        else {
          return nil
        }
        next.anchorRow = anchor
      case .column:
        guard
          let anchor = shiftIndex(
            image.anchorCol, change: change)
        else {
          return nil
        }
        next.anchorCol = anchor
      }
      return next
    }
  }

  /// Moves hidden and grouped rows or columns, dropdown rules, links, comments, tables and kept
  /// charts with the cells they belong to.
  /// Returns header cells for columns a table gained, so the sheet shows their names.
  private static func shiftFileExtras(
    _ extras: inout SheetFileExtras,
    axis: Axis,
    change: IndexChange
  ) -> [(CellAddress, String)] {
    guard !extras.isEmpty else { return [] }
    var newTableHeaders: [(CellAddress, String)] = []
    func shift(_ value: Int) -> Int? {
      shiftIndex(value, change: change)
    }
    func shiftSet(_ values: Set<Int>) -> Set<Int> { Set(values.compactMap(shift)) }
    func shiftLevels(_ levels: [Int: Int]) -> [Int: Int] {
      var result: [Int: Int] = [:]
      for (key, level) in levels {
        if let next = shift(key) { result[next] = level }
      }
      return result
    }
    func keep(_ range: CellRange) -> CellRange? {
      shiftRangeKeepingSurvivors(
        range, axis: axis, change: change)
    }
    if let area = extras.printArea { extras.printArea = keep(area) }
    // A pivot table drawn here moves with its cells; one whose corner is deleted goes.
    extras.sparkPivots = extras.sparkPivots.compactMap { pivot in
      var next = pivot
      switch axis {
      case .row:
        guard let row = shift(pivot.anchor.row) else { return nil }
        next.anchor = CellAddress(row: row, col: pivot.anchor.col)
      case .column:
        guard let col = shift(pivot.anchor.col) else { return nil }
        next.anchor = CellAddress(row: pivot.anchor.row, col: col)
      }
      return next
    }
    switch axis {
    case .row:
      extras.rowBreaks = shiftSet(extras.rowBreaks).filter { $0 > 0 }
      extras.hiddenRows = shiftSet(extras.hiddenRows)
      extras.rowOutlineLevels = shiftLevels(extras.rowOutlineLevels)
      extras.collapsedRows = shiftSet(extras.collapsedRows)
    case .column:
      extras.columnBreaks = shiftSet(extras.columnBreaks).filter { $0 > 0 }
      extras.hiddenColumns = shiftSet(extras.hiddenColumns)
      extras.columnOutlineLevels = shiftLevels(extras.columnOutlineLevels)
      extras.collapsedColumns = shiftSet(extras.collapsedColumns)
    }
    extras.dataValidations = extras.dataValidations.compactMap { rule in
      var next = rule
      next.ranges = rule.ranges.compactMap(keep)
      return next.ranges.isEmpty ? nil : next
    }
    // Editable ranges and range locks move with their cells; one whose cells are all deleted goes.
    extras.editableRanges = extras.editableRanges.compactMap { range in
      var next = range
      next.ranges = range.ranges.compactMap(keep)
      return next.ranges.isEmpty ? nil : next
    }
    extras.rangeLocks = extras.rangeLocks.compactMap { lock in
      var next = lock
      next.ranges = lock.ranges.compactMap(keep)
      return next.ranges.isEmpty ? nil : next
    }
    extras.hyperlinks = extras.hyperlinks.compactMap { link in
      guard let range = keep(link.range) else { return nil }
      var next = link
      next.range = range
      return next
    }
    extras.comments = extras.comments.compactMap { comment in
      let moved: Int?
      var next = comment
      switch axis {
      case .row:
        moved = shift(comment.address.row)
        next.address = CellAddress(row: moved ?? 0, col: comment.address.col)
      case .column:
        moved = shift(comment.address.col)
        next.address = CellAddress(row: comment.address.row, col: moved ?? 0)
      }
      return moved == nil ? nil : next
    }
    // A sparkline moves with its cell and reads its moved data; one whose cell or data is
    // deleted goes. Data on another sheet stays where it is.
    extras.sparklines = extras.sparklines.compactMap { group in
      var next = group
      next.sparklines = group.sparklines.compactMap { line in
        var moved = line
        switch axis {
        case .row:
          guard let row = shift(line.location.row) else { return nil }
          moved.location = CellAddress(row: row, col: line.location.col)
        case .column:
          guard let col = shift(line.location.col) else { return nil }
          moved.location = CellAddress(row: line.location.row, col: col)
        }
        if line.dataSheet == nil {
          guard let data = keep(line.data) else { return nil }
          moved.data = data
        }
        return moved
      }
      return next.sparklines.isEmpty ? nil : next
    }
    extras.tables = extras.tables.compactMap { table in
      guard let range = keep(table.range) else { return nil }
      var next = table
      next.range = range
      // Columns added or removed inside a table join or leave its column list. A move never
      // reorders a table's columns: `moveColumns` refuses one that would.
      guard axis == .column, case .shift(let index, let delta, let deleteCount) = change
      else { return next }
      let n = table.range.normalized
      if delta > 0, index > n.minCol, index <= n.maxCol {
        var used = Set(XLSXCodec.tableColumnNames(table.xml).map { $0.uppercased() })
        var names: [String] = []
        var number = 1
        while names.count < delta {
          let name = "Column\(number)"
          number += 1
          if used.insert(name.uppercased()).inserted { names.append(name) }
        }
        next.xml = XLSXCodec.tableXML(
          table.xml, insertingColumns: delta, atOffset: index - n.minCol, names: names)
        if XLSXCodec.tableHasHeaderRow(table.xml) {
          newTableHeaders.append(
            contentsOf: names.enumerated().map { offset, name in
              (CellAddress(row: range.normalized.minRow, col: index + offset), name)
            })
        }
      } else if delta < 0, index <= n.maxCol, index + deleteCount > n.minCol {
        guard
          let xml = XLSXCodec.tableXML(
            table.xml, removingColumns: deleteCount, atOffset: index - n.minCol)
        else { return nil }
        next.xml = xml
      }
      return next
    }
    extras.foreignCharts = extras.foreignCharts.compactMap { chart in
      guard var from = chart.from else { return chart }
      var next = chart
      switch axis {
      case .row:
        guard let row = shift(from.row) else { return nil }
        from.row = row
        if var to = chart.to {
          to.row = max(row, shift(to.row) ?? row)
          next.to = to
        }
      case .column:
        guard let col = shift(from.col) else { return nil }
        from.col = col
        if var to = chart.to {
          to.col = max(col, shift(to.col) ?? col)
          next.to = to
        }
      }
      next.from = from
      return next
    }
    return newTableHeaders
  }

  /// Like `shiftRange`, but a range that loses only some of its rows or columns keeps the rest.
  private static func shiftRangeKeepingSurvivors(
    _ range: CellRange,
    axis: Axis,
    change: IndexChange
  ) -> CellRange? {
    guard case .shift(let index, let delta, let deleteCount) = change, delta < 0 else {
      return shiftRange(range, axis: axis, change: change)
    }
    let n = range.normalized
    let low = axis == .row ? n.minRow : n.minCol
    let high = axis == .row ? n.maxRow : n.maxCol
    let deletedEnd = index + deleteCount
    let survivorsBefore = max(0, min(high, index - 1) - low + 1)
    let survivorsAfter = max(0, high - max(low, deletedEnd) + 1)
    let survivors = survivorsBefore + survivorsAfter
    guard survivors > 0 else { return nil }
    let newLow = low < index ? low : max(index, low - deleteCount)
    let newHigh = newLow + survivors - 1
    switch axis {
    case .row:
      return CellRange(
        start: CellAddress(row: newLow, col: n.minCol),
        end: CellAddress(row: newHigh, col: n.maxCol))
    case .column:
      return CellRange(
        start: CellAddress(row: n.minRow, col: newLow),
        end: CellAddress(row: n.maxRow, col: newHigh))
    }
  }

  private static func shiftRange(
    _ range: CellRange,
    axis: Axis,
    change: IndexChange
  ) -> CellRange? {
    let n = range.normalized
    switch axis {
    case .row:
      guard let (minRow, maxRow) = change.span(n.minRow, n.maxRow) else { return nil }
      return CellRange(
        start: CellAddress(row: minRow, col: n.minCol),
        end: CellAddress(row: maxRow, col: n.maxCol)
      )
    case .column:
      guard let (minCol, maxCol) = change.span(n.minCol, n.maxCol) else { return nil }
      return CellRange(
        start: CellAddress(row: n.minRow, col: minCol),
        end: CellAddress(row: n.maxRow, col: maxCol)
      )
    }
  }

  private static func shiftIndex(_ value: Int, change: IndexChange) -> Int? {
    change.index(value)
  }

  private static func shiftColumnMap(
    _ map: [Int: Set<String>],
    change: IndexChange
  ) -> [Int: Set<String>] {
    var result: [Int: Set<String>] = [:]
    for (key, value) in map {
      if let next = shiftIndex(key, change: change) {
        result[next] = value
      }
    }
    return result
  }

  private static func shiftKeyedValues(_ values: [Int: CGFloat], threshold: Int, delta: Int)
    -> [Int: CGFloat]
  {
    var result: [Int: CGFloat] = [:]
    for (key, value) in values {
      if key >= threshold {
        result[key + delta] = value
      } else {
        result[key] = value
      }
    }
    return result
  }

  private static func deleteKeyedValues(_ values: [Int: CGFloat], range: Range<Int>) -> [Int:
    CGFloat]
  {
    values.filter { !range.contains($0.key) }
  }

  private static func ensureColumnCapacity(_ sheet: inout Sheet, through lastColumn: Int) {
    let needed = lastColumn + 1
    guard needed > sheet.effectiveColumnCount else { return }
    sheet.gridColumnCount = needed
  }

  private static func ensureRowCapacity(_ sheet: inout Sheet, through lastRow: Int) {
    let needed = lastRow + 1
    guard needed > sheet.effectiveRowCount else { return }
    sheet.gridRowCount = needed
  }
}
