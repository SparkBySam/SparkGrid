import Foundation
import GridCore
import Model

/// What stays selected when a filter shows rows again (Sam, Nov 28). Cells picked while a filter
/// hid some rows stay picked, and the rows that come back are not added to the selection, so
/// clearing the filter highlights exactly the cells that were highlighted before.
public enum FilterSelection {
  /// `ranges` with every row in `revealed` taken out. A range is split around those rows, so a
  /// block over rows 2 to 10 with rows 4 and 5 coming back becomes rows 2 to 3 and 6 to 10.
  /// Ranges that meet none of those rows are returned as they are, in their order.
  public static func ranges(_ ranges: [CellRange], without revealed: Set<Int>) -> [CellRange] {
    guard !revealed.isEmpty else { return ranges }
    let sortedRows = revealed.sorted()
    return ranges.flatMap { range in pieces(of: range, without: sortedRows) }
  }

  /// One range split around `sortedRows` (ascending).
  private static func pieces(of range: CellRange, without sortedRows: [Int]) -> [CellRange] {
    let n = range.normalized
    let low = firstIndex(in: sortedRows, atLeast: n.minRow)
    guard low < sortedRows.count, sortedRows[low] <= n.maxRow else { return [range] }
    var pieces: [CellRange] = []
    var top = n.minRow
    var index = low
    while index < sortedRows.count, sortedRows[index] <= n.maxRow {
      let row = sortedRows[index]
      if row > top {
        pieces.append(block(rows: top, row - 1, cols: n.minCol, n.maxCol))
      }
      top = row + 1
      index += 1
    }
    if top <= n.maxRow {
      pieces.append(block(rows: top, n.maxRow, cols: n.minCol, n.maxCol))
    }
    return pieces
  }

  private static func block(rows top: Int, _ bottom: Int, cols left: Int, _ right: Int)
    -> CellRange
  {
    CellRange(
      start: CellAddress(row: top, col: left), end: CellAddress(row: bottom, col: right))
  }

  /// The first position in `sorted` whose value is at least `value`.
  private static func firstIndex(in sorted: [Int], atLeast value: Int) -> Int {
    var low = 0
    var high = sorted.count
    while low < high {
      let mid = low + (high - low) / 2
      if sorted[mid] < value { low = mid + 1 } else { high = mid }
    }
    return low
  }
}
