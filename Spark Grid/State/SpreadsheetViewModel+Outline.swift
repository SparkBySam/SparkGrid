import Foundation
import SparkGridCore

/// Sheet ▸ Group and Ungroup for rows and columns, and folding a group from the +/− button in the
/// header just past it. The rules are the engine's `SheetOutline` (shared with iPad, Nov 25);
/// levels and hidden rows are the file's own outline, so a save keeps them.
extension SpreadsheetViewModel {
  typealias OutlineGroup = SheetOutline.Group

  static let maxOutlineLevel = SheetOutline.maxLevel

  private static func outlineAxis(_ axis: HideAxis) -> SheetOutline.Axis {
    axis == .rows ? .rows : .columns
  }

  /// Every group, outermost first.
  func outlineGroups(_ axis: HideAxis) -> [OutlineGroup] {
    SheetOutline.groups(Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  /// The innermost group whose button is on `index`, keyed by that index.
  func outlineButtons(_ axis: HideAxis) -> [Int: OutlineGroup] {
    SheetOutline.buttons(Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  func isOutlineGroupCollapsed(_ group: OutlineGroup, _ axis: HideAxis) -> Bool {
    SheetOutline.isCollapsed(group, Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  /// The deepest group level on an axis; 0 with no groups.
  func outlineDepth(_ axis: HideAxis) -> Int {
    SheetOutline.depth(Self.outlineAxis(axis), in: activeSheet.fileExtras)
  }

  /// Level button `level`, as other apps number them: 1 shows only the outermost rows,
  /// the highest shows everything.
  func showOutlineLevelButton(_ level: Int, _ axis: HideAxis) {
    let depth = outlineDepth(axis)
    guard depth > 0 else { return }
    showOutlineLevel(level > depth ? nil : level - 1, axis)
  }

  var hasOutline: (rows: Bool, columns: Bool) {
    (
      !activeSheet.fileExtras.rowOutlineLevels.isEmpty,
      !activeSheet.fileExtras.columnOutlineLevels.isEmpty
    )
  }

  private func selectedOutlineRange(_ axis: HideAxis) -> ClosedRange<Int>? {
    let n = selectionRange.normalized
    let low = axis == .rows ? n.minRow : n.minCol
    let high = axis == .rows ? n.maxRow : n.maxCol
    guard high >= low, high - low < 100_000 else { return nil }
    return low...high
  }

  /// Rows when whole rows or plain cells are selected, columns when whole columns are.
  var outlineAxisForSelection: HideAxis {
    selectionAxis == .column ? .columns : .rows
  }

  /// Puts the selected rows or columns one level deeper.
  func groupSelection(_ axis: HideAxis) {
    guard protectionAllows([], structural: true) else { return }
    guard let span = selectedOutlineRange(axis) else { return }
    let outline = Self.outlineAxis(axis)
    guard SheetOutline.canGroup(span, outline, in: activeSheet.fileExtras) else { return }
    updateFileExtras(actionName: axis == .rows ? "Group Rows" : "Group Columns") { extras in
      SheetOutline.group(span, outline, in: &extras)
    }
  }

  /// Takes the selected rows or columns one level out. Rows that leave every group show again.
  func ungroupSelection(_ axis: HideAxis) {
    guard protectionAllows([], structural: true) else { return }
    guard let span = selectedOutlineRange(axis) else { return }
    let outline = Self.outlineAxis(axis)
    guard SheetOutline.canUngroup(span, outline, in: activeSheet.fileExtras) else { return }
    updateFileExtras(actionName: axis == .rows ? "Ungroup Rows" : "Ungroup Columns") { extras in
      SheetOutline.ungroup(span, outline, in: &extras)
    }
  }

  /// Folds or unfolds one group. Unfolding keeps groups inside it that were folded on their own.
  func toggleOutlineGroup(_ group: OutlineGroup, _ axis: HideAxis) {
    let collapse = !isOutlineGroupCollapsed(group, axis)
    let outline = Self.outlineAxis(axis)
    updateFileExtras(actionName: collapse ? "Collapse Group" : "Expand Group") { extras in
      SheetOutline.toggle(group, outline, in: &extras)
    }
  }

  /// Folds or unfolds the group at the selection: the innermost one holding the active cell, or
  /// whose button is on it.
  func toggleOutlineGroupAtSelection(_ axis: HideAxis) {
    let index = axis == .rows ? selectionAnchor.row : selectionAnchor.col
    guard
      let group = SheetOutline.group(at: index, Self.outlineAxis(axis), in: activeSheet.fileExtras)
    else { return }
    toggleOutlineGroup(group, axis)
  }

  /// Shows every grouped row or column (`level` nil), or folds everything deeper than `level`.
  func showOutlineLevel(_ level: Int?, _ axis: HideAxis) {
    guard !SheetOutline.levels(Self.outlineAxis(axis), in: activeSheet.fileExtras).isEmpty
    else { return }
    let outline = Self.outlineAxis(axis)
    updateFileExtras(actionName: level == nil ? "Expand All Groups" : "Collapse Groups") {
      extras in
      SheetOutline.showLevel(level, outline, in: &extras)
    }
  }
}
