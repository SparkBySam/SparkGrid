import SparkGridCore
import UIKit

/// Print area and page breaks on iPad (Nov 25), as the Mac's File › Print Area and Sheet › page
/// breaks: saved with the sheet, so other apps print the same pages, and iPad's Print and PDF
/// follow them. Each change is one Undo step.
extension WorkbookDocument {
  var printArea: CellRange? { activeSheet.fileExtras.printArea }

  var hasPageBreaks: Bool {
    !activeSheet.fileExtras.rowBreaks.isEmpty || !activeSheet.fileExtras.columnBreaks.isEmpty
  }

  func setPrintArea(_ range: CellRange, undoManager: UndoManager?) {
    let n = range.normalized
    let area = CellRange(
      start: CellAddress(row: n.minRow, col: n.minCol),
      end: CellAddress(row: n.maxRow, col: n.maxCol))
    updateLayout("Set Print Area", undoManager) { $0.printArea = area }
  }

  func clearPrintArea(undoManager: UndoManager?) {
    updateLayout("Clear Print Area", undoManager) { $0.printArea = nil }
  }

  /// Rows printed at the top of every page, as the Mac's File > Print Area > Repeat Rows (P2).
  var printTitleRows: ClosedRange<Int>? { activeSheet.fileExtras.printTitleRows }

  func setRowsToRepeat(_ range: CellRange, undoManager: UndoManager?) {
    let n = range.normalized
    let name = activeSheet.name
    updateLayout(String(localized: "Set Rows to Repeat"), undoManager) {
      $0.setPrintTitleRows(n.minRow...n.maxRow, sheetName: name)
    }
  }

  func clearRowsToRepeat(undoManager: UndoManager?) {
    let name = activeSheet.name
    updateLayout("Clear Rows to Repeat", undoManager) { $0.setPrintTitleRows(nil, sheetName: name) }
  }

  /// The row and column a new page would start at: above and left of the selection, only above
  /// whole rows and only left of whole columns. Row 1 and column A start the first page already.
  private func pageBreakTargets(_ range: CellRange) -> (row: Int?, column: Int?) {
    let n = range.normalized
    let wholeRows = n.minCol == 0 && n.maxCol >= max(activeSheet.effectiveColumnCount - 1, 0)
    let wholeColumns = n.minRow == 0 && n.maxRow >= max(activeSheet.effectiveRowCount - 1, 0)
    let row = n.minRow > 0 && !wholeColumns ? n.minRow : nil
    let column = n.minCol > 0 && !wholeRows ? n.minCol : nil
    return (row, column)
  }

  func canInsertPageBreak(_ range: CellRange) -> Bool {
    let t = pageBreakTargets(range)
    let extras = activeSheet.fileExtras
    return (t.row.map { !extras.rowBreaks.contains($0) } ?? false)
      || (t.column.map { !extras.columnBreaks.contains($0) } ?? false)
  }

  /// A break on the selected cell's row or column, above or left of it.
  func canRemovePageBreak(at cell: CellAddress) -> Bool {
    activeSheet.fileExtras.rowBreaks.contains(cell.row)
      || activeSheet.fileExtras.columnBreaks.contains(cell.col)
  }

  func insertPageBreak(_ range: CellRange, undoManager: UndoManager?) {
    let t = pageBreakTargets(range)
    updateLayout("Insert Page Break", undoManager) { extras in
      if let row = t.row { extras.rowBreaks.insert(row) }
      if let column = t.column { extras.columnBreaks.insert(column) }
    }
  }

  func removePageBreak(at cell: CellAddress, undoManager: UndoManager?) {
    updateLayout("Remove Page Break", undoManager) { extras in
      extras.rowBreaks.remove(cell.row)
      extras.columnBreaks.remove(cell.col)
    }
  }

  func resetAllPageBreaks(undoManager: UndoManager?) {
    updateLayout("Reset All Page Breaks", undoManager) { extras in
      extras.rowBreaks = []
      extras.columnBreaks = []
    }
  }

  private func updateLayout(
    _ actionName: String, _ undoManager: UndoManager?, _ change: (inout SheetFileExtras) -> Void
  ) {
    var copy = workbook
    let before = copy.activeSheet.fileExtras
    change(&copy.activeSheet.fileExtras)
    guard copy.activeSheet.fileExtras != before else { return }
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(actionName)
  }
}
