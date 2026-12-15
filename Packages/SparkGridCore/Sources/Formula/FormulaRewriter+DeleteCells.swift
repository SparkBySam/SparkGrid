import Foundation
import GridCore

extension FormulaRewriter {
  /// After Delete Cells removes `rows` × `columns` on `sheetName` and closes the gap (cells
  /// below move up, or cells to the right move left), a formula's references follow, as in
  /// other spreadsheet apps: a reference to a deleted cell becomes `#REF!`, one to a cell that
  /// moved follows it, and a range that sits within the deleted columns (or rows) shrinks or
  /// moves the way it would if whole rows (or columns) were deleted. A range reaching outside
  /// those columns, and whole-row or whole-column references, stay as they are.
  public static func deletingCells(
    _ raw: String,
    formulaSheetName: String,
    sheetName: String,
    rows: ClosedRange<Int>,
    columns: ClosedRange<Int>,
    shiftUp: Bool
  ) -> String {
    guard FormulaSyntax.isFormula(raw), let expr = try? FormulaParser.parse(raw) else { return raw }
    let axis: Axis = shiftUp ? .row : .column
    let along = shiftUp ? rows : columns
    let across = shiftUp ? columns : rows
    let change = StructureChange.delete(at: along.lowerBound, count: along.count)
    func onSheet(_ ref: FormulaRef) -> Bool {
      (ref.sheet ?? formulaSheetName).caseInsensitiveCompare(sheetName) == .orderedSame
    }
    func acrossOpen(_ ref: FormulaRef) -> Bool { shiftUp ? ref.isColOpen : ref.isRowOpen }
    func alongOpen(_ ref: FormulaRef) -> Bool { shiftUp ? ref.isRowOpen : ref.isColOpen }
    func acrossPosition(_ ref: FormulaRef) -> Int { shiftUp ? ref.col : ref.row }
    func applies(_ ref: FormulaRef) -> Bool {
      onSheet(ref) && !acrossOpen(ref) && !alongOpen(ref)
        && across.contains(acrossPosition(ref))
    }
    var changed = false
    func walk(_ expr: FormulaExpr) -> FormulaExpr {
      switch expr {
      case .cellRef(let ref) where applies(ref):
        guard
          let next = shiftRef(
            ref, formulaSheetName: formulaSheetName, mutatedSheetName: sheetName, axis: axis,
            change: change)
        else {
          changed = true
          return .error(.ref)
        }
        if next != ref { changed = true }
        return .cellRef(next)
      case .range(let start, let end) where applies(start) && applies(end):
        guard
          let (s, e) = shiftRange(
            start, end, formulaSheetName: formulaSheetName, mutatedSheetName: sheetName,
            axis: axis, change: change)
        else {
          changed = true
          return .error(.ref)
        }
        if s != start || e != end { changed = true }
        return .range(s, e)
      case .unary(let op, let inner):
        return .unary(op, walk(inner))
      case .binary(let op, let lhs, let rhs):
        return .binary(op, walk(lhs), walk(rhs))
      case .call(let name, let args):
        return .call(name, args.map(walk))
      default:
        return expr
      }
    }
    let next = walk(expr)
    return changed ? "=" + serialize(next) : raw
  }
}
