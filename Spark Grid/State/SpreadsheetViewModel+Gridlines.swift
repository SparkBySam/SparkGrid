import Foundation
import SparkGridCore

/// View > Gridlines: shows or hides the sheet's gridlines. Saved with the sheet, as other apps
/// save it; files saved with gridlines off showed them and lost the setting (1.10 bug hunt round
/// two, X2). Printing keeps its own gridline choice.
extension SpreadsheetViewModel {
  var showsGridlines: Bool { !activeSheet.fileExtras.hidesGridlines }

  func toggleGridlines() {
    commitEditIfNeeded()
    setHidesGridlines(!activeSheet.fileExtras.hidesGridlines, sheetIndex: workbook.activeSheetIndex)
  }

  private func setHidesGridlines(_ hides: Bool, sheetIndex: Int) {
    guard workbook.sheets.indices.contains(sheetIndex),
      workbook.sheets[sheetIndex].fileExtras.hidesGridlines != hides
    else { return }
    var updated = workbook
    updated.sheets[sheetIndex].fileExtras.hidesGridlines = hides
    suspendFormulaRebuild = true
    workbook = updated
    suspendFormulaRebuild = false
    notifyGridRefresh()
    undoManager?.registerUndo(withTarget: self) { target in
      target.setHidesGridlines(!hides, sheetIndex: sheetIndex)
    }
    undoManager?.setActionName(
      hides ? String(localized: "Hide Gridlines") : String(localized: "Show Gridlines"))
  }
}
