import SparkGridCore
import UIKit

/// Row and column groups on iPad (Nov 25), with the engine's `SheetOutline` rules the Mac uses:
/// Sheet › Group, and the +/− buttons in the headers. Each change is one Undo step; levels,
/// folds and hidden rows are saved in the file.
extension WorkbookDocument {
  static func outlineAxis(_ axis: HideAxis) -> SheetOutline.Axis {
    axis == .rows ? .rows : .columns
  }

  func outlineGroups(_ axis: HideAxis) -> [SheetOutline.Group] {
    SheetOutline.groups(Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  func outlineButtons(_ axis: HideAxis) -> [Int: SheetOutline.Group] {
    SheetOutline.buttons(Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  func isCollapsed(_ group: SheetOutline.Group, _ axis: HideAxis) -> Bool {
    SheetOutline.isCollapsed(group, Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  func outlineDepth(_ axis: HideAxis) -> Int {
    SheetOutline.depth(Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  private func span(_ axis: HideAxis, _ range: CellRange) -> ClosedRange<Int>? {
    let n = range.normalized
    let low = axis == .rows ? n.minRow : n.minCol
    let high = axis == .rows ? n.maxRow : n.maxCol
    guard high >= low, high - low < 100_000 else { return nil }
    return low...high
  }

  func canGroup(_ axis: HideAxis, _ range: CellRange) -> Bool {
    guard let span = span(axis, range) else { return false }
    return SheetOutline.canGroup(span, Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  func canUngroup(_ axis: HideAxis, _ range: CellRange) -> Bool {
    guard let span = span(axis, range) else { return false }
    return SheetOutline.canUngroup(span, Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  /// Puts the rows or columns `range` covers one level deeper.
  func group(_ axis: HideAxis, _ range: CellRange, undoManager: UndoManager?) {
    guard canGroup(axis, range), let span = span(axis, range) else { return }
    updateOutline(axis, axis == .rows ? "Group Rows" : "Group Columns", undoManager) {
      SheetOutline.group(span, Self.outlineAxis(axis), in: &$0)
    }
  }

  /// Takes them one level out; rows that leave every group show again.
  func ungroup(_ axis: HideAxis, _ range: CellRange, undoManager: UndoManager?) {
    guard canUngroup(axis, range), let span = span(axis, range) else { return }
    updateOutline(axis, axis == .rows ? "Ungroup Rows" : "Ungroup Columns", undoManager) {
      SheetOutline.ungroup(span, Self.outlineAxis(axis), in: &$0)
    }
  }

  /// Folds or unfolds one group, as its +/− button does.
  func toggle(_ group: SheetOutline.Group, _ axis: HideAxis, undoManager: UndoManager?) {
    let name = isCollapsed(group, axis) ? "Expand Group" : "Collapse Group"
    updateOutline(axis, name, undoManager) {
      SheetOutline.toggle(group, Self.outlineAxis(axis), in: &$0)
    }
  }

  /// The innermost group holding the selected cell, or whose button is on it.
  func outlineGroup(at cell: CellAddress, _ axis: HideAxis) -> SheetOutline.Group? {
    SheetOutline.group(
      at: axis == .rows ? cell.row : cell.col, Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  /// Level button `level` (1 shows only the outermost rows), or every row with `nil`.
  func showOutlineLevel(_ level: Int?, _ axis: HideAxis, undoManager: UndoManager?) {
    guard outlineDepth(axis) > 0 else { return }
    updateOutline(axis, level == nil ? "Expand All Groups" : "Collapse Groups", undoManager) {
      if let level {
        SheetOutline.showLevelButton(level, Self.outlineAxis(axis), in: &$0)
      } else {
        SheetOutline.showLevel(nil, Self.outlineAxis(axis), in: &$0)
      }
    }
  }

  /// SUBTOTAL(10x) and AGGREGATE skip hidden rows, so they are worked out again.
  private func updateOutline(
    _ axis: HideAxis, _ actionName: String, _ undoManager: UndoManager?,
    _ change: (inout SheetFileExtras) -> Void
  ) {
    guard
      refusal(
        [], structural: true, permission: axis == .rows ? .formatRows : .formatColumns) == nil
    else { return }
    var copy = workbook
    var sheet = copy.activeSheet
    let before = sheet.fileExtras
    change(&sheet.fileExtras)
    guard sheet.fileExtras != before else { return }
    copy.activeSheet = sheet
    replaceKeepingCells(
      with: copy, changed: Self.subtotalReaders(in: sheet), undoManager: undoManager)
    undoManager?.setActionName(actionName)
  }
}
