import Foundation
import SparkGridCore

extension SpreadsheetViewModel {
  /// What formula help tells the model about the sheet: its name, the others, and each column's
  /// header with a couple of its values. Short, as the model on the Mac reads a few thousand
  /// words at most.
  func formulaHelpContext() -> String {
    FormulaHelpContext.describe(
      sheet: activeSheet,
      otherSheets: workbook.sheets.map(\.name).filter { $0 != activeSheet.name },
      anchor: selectionAnchor, value: { displayValue(at: $0) }, text: { displayString(at: $0) },
      region: { contiguousRegion(around: $0) })
  }

  /// The selected cell's formula, for Explain.
  var selectedFormula: String? {
    let raw = activeSheet.cell(at: selectionAnchor).raw
    return FormulaSyntax.isFormula(raw) ? raw : nil
  }

  /// What `formula` would show in the selected cell, so formula help can show it before Insert.
  func previewResult(of formula: String) -> String {
    let value = formulaEngine.evaluateConditionalFormula(
      formula, at: selectionAnchor, relativeTo: selectionAnchor, sheet: activeSheet)
    return FormulaEvaluator.cellResult(value).displayString
  }

  /// Puts a formula from formula help in the selected cell, as typing it would.
  func insertSuggestedFormula(_ formula: String) {
    commitEditIfNeeded()
    setCellValue(formula, at: selectionAnchor)
    notifyGridRefresh()
  }
}
