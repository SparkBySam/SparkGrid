import SparkGridCore
import UIKit

/// What Formula Help needs from the workbook on iPad (Nov 25), as the Mac's view model gives it.
extension WorkbookDocument {
  /// The sheet described for the model, around `cell`.
  func formulaHelpContext(at cell: CellAddress) -> String {
    FormulaHelpContext.describe(
      sheet: activeSheet,
      otherSheets: workbook.sheets.map(\.name).filter { $0 != activeSheet.name },
      anchor: cell, value: { value(at: $0) }, text: { displayText(at: $0) },
      region: { contiguousRegion(around: $0) })
  }

  /// What `formula` would show in `cell`, before it goes in.
  func previewResult(of formula: String, at cell: CellAddress) -> String {
    let value = engine.evaluateConditionalFormula(
      formula, at: cell, relativeTo: cell, sheet: activeSheet)
    return FormulaEvaluator.cellResult(value).displayString
  }

  /// A cell's formula, for Explain; nil when it has none.
  func formula(at cell: CellAddress) -> String? {
    let raw = activeSheet.cell(at: cell).raw
    return FormulaSyntax.isFormula(raw) ? raw : nil
  }
}
