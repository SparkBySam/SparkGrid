import SparkGridCore
import UIKit

/// Making, changing and removing Spark Grid's own charts on iPad (Nov 24), as the Mac's Insert ›
/// Chart: the same `SheetChart`, so a chart made here opens on a Mac and the other way round.
extension WorkbookDocument {
  func nativeChart(placementID id: Int) -> (index: Int, chart: SheetChart)? {
    let index = id - Self.nativeChartBase
    guard index >= 0, activeSheet.charts.indices.contains(index) else { return nil }
    return (index, activeSheet.charts[index])
  }

  /// The columns of `range` a chart can plot, with their headers, as the Mac lists them.
  func chartColumns(in range: CellRange) -> [ChartPreviewSeries.ColumnOption] {
    ChartPreviewSeries.columnOptions(
      in: range, labelFor: { self.displayText(at: $0) },
      numberFor: { self.value(at: $0).asChartNumber },
      isDate: { self.activeSheet.cell(at: $0).format?.showsDate == true })
  }

  func chartSuggestion(in range: CellRange) -> ChartPreviewSeries.Suggestion {
    ChartPreviewSeries.suggest(
      in: range, labelFor: { self.displayText(at: $0) },
      numberFor: { self.value(at: $0).asChartNumber },
      isDate: { self.activeSheet.cell(at: $0).format?.showsDate == true })
  }

  /// A new chart over `range`, placed under its data. One Undo step.
  @discardableResult
  func insertChart(_ chart: SheetChart, undoManager: UndoManager?) -> Bool {
    guard chart.dataRange.start != chart.dataRange.end,
      refusal([], structural: true, permission: .formatCells) == nil
    else { return false }
    var next = chart
    if next.title.trimmingCharacters(in: .whitespaces).isEmpty {
      next.title = String(localized: "\(next.kind.title) Chart")
    }
    var copy = workbook
    copy.activeSheet.charts.append(next.positionedUnderData())
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Insert Chart"))
    return true
  }

  func updateChart(_ chart: SheetChart, undoManager: UndoManager?) {
    guard let index = activeSheet.charts.firstIndex(where: { $0.id == chart.id }),
      activeSheet.charts[index] != chart,
      refusal([], structural: true, permission: .formatCells) == nil
    else { return }
    var copy = workbook
    copy.activeSheet.charts[index] = chart
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Edit Chart"))
  }

  func removeChart(id: UUID, undoManager: UndoManager?) {
    guard refusal([], structural: true, permission: .formatCells) == nil else { return }
    var copy = workbook
    copy.activeSheet.charts.removeAll { $0.id == id }
    guard copy.activeSheet.charts.count != activeSheet.charts.count else { return }
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Delete Chart"))
  }
}
