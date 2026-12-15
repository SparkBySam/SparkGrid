import SparkGridCore
import UIKit

/// Sparklines on iPad (Nov 25), as the Mac's Insert › Sparklines: a line, column or win/loss
/// chart in each cell of `locations`, one for each row or column of `data`. Saved as other apps
/// save them. Each change is one Undo step.
extension WorkbookDocument {
  /// Nil when done; otherwise why the ranges don't line up.
  @discardableResult
  func insertSparklines(
    kind: SparklineGroup.Kind, data: CellRange, dataSheet: String?, locations: CellRange,
    colorHex: String, showsMarkers: Bool, showsHighLow: Bool, undoManager: UndoManager?
  ) -> String? {
    guard let lines = SparklineGroup.layout(data: data, locations: locations) else {
      return
        String(
          localized:
            "Choose one cell for a single row or column of data, or a row or column of cells with one cell for each row or column of data."
        )
    }
    guard refusal([locations], permission: .formatCells) == nil else { return notice }
    let placed =
      dataSheet.map { sheet in
        sheet == activeSheet.name
          ? lines
          : lines.map { .init(location: $0.location, dataSheet: sheet, data: $0.data) }
      } ?? lines
    let group = SparklineGroup(
      kind: kind, colorHex: colorHex, showsMarkers: showsMarkers, showsHighLow: showsHighLow,
      sparklines: placed)
    var copy = workbook
    // A cell holds one sparkline: a new one replaces what was there.
    copy.activeSheet.fileExtras.sparklines =
      Self.removing(Set(placed.map(\.location)), from: copy.activeSheet.fileExtras.sparklines)
      + [group]
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Insert Sparklines"))
    return nil
  }

  func hasSparklines(in range: CellRange) -> Bool {
    let n = range.normalized
    return activeSheet.fileExtras.sparklines.contains { group in
      group.sparklines.contains {
        (n.minRow...n.maxRow).contains($0.location.row)
          && (n.minCol...n.maxCol).contains($0.location.col)
      }
    }
  }

  func clearSparklines(in range: CellRange, undoManager: UndoManager?) {
    let n = range.normalized
    var cells = Set<CellAddress>()
    for group in activeSheet.fileExtras.sparklines {
      for line in group.sparklines
      where (n.minRow...n.maxRow).contains(line.location.row)
        && (n.minCol...n.maxCol).contains(line.location.col)
      {
        cells.insert(line.location)
      }
    }
    guard !cells.isEmpty, refusal([range], permission: .formatCells) == nil else { return }
    var copy = workbook
    copy.activeSheet.fileExtras.sparklines =
      Self.removing(cells, from: copy.activeSheet.fileExtras.sparklines)
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Clear Sparklines"))
  }

  private static func removing(_ cells: Set<CellAddress>, from groups: [SparklineGroup])
    -> [SparklineGroup]
  {
    groups.compactMap { group in
      var next = group
      next.sparklines.removeAll { cells.contains($0.location) }
      return next.sparklines.isEmpty ? nil : next
    }
  }

  /// What Insert › Sparklines suggests for a selection, as the Mac does: the data is the
  /// selection (up to the last filled row and column); the sparklines go in the column to its
  /// right, or under a single column.
  func sparklineSuggestion(for selection: CellRange) -> (data: CellRange, locations: CellRange) {
    let picked = selection.normalized
    let sheet = activeSheet
    let maxRow = max(picked.minRow, min(picked.maxRow, sheet.maxPopulatedRow))
    let maxCol = max(picked.minCol, min(picked.maxCol, sheet.maxPopulatedColumn))
    let data = CellRange(
      start: CellAddress(row: picked.minRow, col: picked.minCol),
      end: CellAddress(row: maxRow, col: maxCol))
    if picked.minCol == maxCol, picked.minRow != maxRow {
      let cell = CellAddress(row: maxRow + 1, col: picked.minCol)
      return (data, CellRange(start: cell, end: cell))
    }
    return (
      data,
      CellRange(
        start: CellAddress(row: picked.minRow, col: maxCol + 1),
        end: CellAddress(row: maxRow, col: maxCol + 1))
    )
  }
}
