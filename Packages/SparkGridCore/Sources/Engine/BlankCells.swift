import Foundation
import GridCore
import Model

/// Edit › Select Blank Cells, shared by the Mac and iPad (moved from the Mac's view model,
/// Nov 25): the empty cells in the selection, or in the part of the sheet that holds data when
/// one cell is selected, as a few rectangles.
public enum BlankCells {
  /// More ranges than this make the grid slow to draw; the person gets told instead.
  public static let maxRanges = 20_000

  public enum Result: Equatable, Sendable {
    /// The blank cells, top to bottom then left to right; the first holds the active cell.
    case ranges([CellRange])
    case emptySheet
    case noneBlank
    case tooMany

    /// What to tell the person when nothing gets selected.
    public var message: String? {
      switch self {
      case .ranges: nil
      case .emptySheet: "This sheet is empty."
      case .noneBlank: "No cells in the selection are blank."
      case .tooMany:
        "There are too many separate blank areas to select. Select a smaller range first."
      }
    }
  }

  public static func find(in selection: [CellRange], of sheet: Sheet) -> Result {
    var areas = selection.map(\.normalized)
    if areas.count == 1, areas[0].minRow == areas[0].maxRow, areas[0].minCol == areas[0].maxCol {
      guard sheet.maxPopulatedRow >= 0, sheet.maxPopulatedColumn >= 0 else { return .emptySheet }
      areas = [
        CellRange(
          start: .origin,
          end: CellAddress(row: sheet.maxPopulatedRow, col: sheet.maxPopulatedColumn)
        ).normalized
      ]
    }
    var ranges: [CellRange] = []
    for area in areas {
      // Each row's runs of empty cells; a run the same as the one above grows down instead.
      var open: [ClosedRange<Int>: CellRange] = [:]
      for row in area.minRow...area.maxRow {
        var runs: [ClosedRange<Int>] = []
        var start: Int?
        for col in area.minCol...area.maxCol {
          let address = CellAddress(row: row, col: col)
          let empty = sheet.cell(at: address).raw.isEmpty && !isCoveredByMerge(address, in: sheet)
          if empty, start == nil { start = col }
          if !empty, let begin = start {
            runs.append(begin...(col - 1))
            start = nil
          }
        }
        if let begin = start { runs.append(begin...area.maxCol) }
        var next: [ClosedRange<Int>: CellRange] = [:]
        for run in runs {
          if let above = open.removeValue(forKey: run) {
            next[run] = CellRange(
              start: above.start, end: CellAddress(row: row, col: run.upperBound))
          } else {
            next[run] = CellRange(
              start: CellAddress(row: row, col: run.lowerBound),
              end: CellAddress(row: row, col: run.upperBound))
          }
        }
        ranges.append(contentsOf: open.values)
        open = next
        if ranges.count + open.count > maxRanges { return .tooMany }
      }
      ranges.append(contentsOf: open.values)
    }
    guard !ranges.isEmpty else { return .noneBlank }
    ranges.sort { ($0.start.row, $0.start.col) < ($1.start.row, $1.start.col) }
    return .ranges(ranges)
  }

  /// Rows the ranges cover, as runs of neighbours from the top, for Delete Rows.
  public static func rowRuns(_ ranges: [CellRange]) -> [ClosedRange<Int>] {
    let rows = Set(
      ranges.flatMap { range -> ClosedRange<Int> in
        let n = range.normalized
        return n.minRow...n.maxRow
      }
    ).sorted()
    var runs: [ClosedRange<Int>] = []
    for row in rows {
      if let last = runs.last, last.upperBound + 1 == row {
        runs[runs.count - 1] = last.lowerBound...row
      } else {
        runs.append(row...row)
      }
    }
    return runs
  }

  private static func isCoveredByMerge(_ address: CellAddress, in sheet: Sheet) -> Bool {
    guard let merge = sheet.mergeContaining(address) else { return false }
    let n = merge.normalized
    return CellAddress(row: n.minRow, col: n.minCol) != address
  }
}
