import Foundation
import Model

/// Row and column groups (the file's outline), shared by the Mac and iPad (moved from the Mac's
/// view model, Nov 25, so both group, fold and number levels the same way). Levels, hidden rows
/// and folded buttons are the file's own, so a save keeps them.
public enum SheetOutline {
  public enum Axis: Sendable {
    case rows, columns
  }

  /// One group: a run of rows or columns at `level` or deeper. Its button sits on `summary`,
  /// the row below or the column to the right, as other spreadsheet apps place it.
  public struct Group: Equatable, Sendable {
    public var start: Int
    public var end: Int
    public var level: Int
    public var summary: Int { end + 1 }

    public init(start: Int, end: Int, level: Int) {
      self.start = start
      self.end = end
      self.level = level
    }
  }

  public static let maxLevel = 7

  public static func levels(_ axis: Axis, in extras: SheetFileExtras) -> [Int: Int] {
    axis == .rows ? extras.rowOutlineLevels : extras.columnOutlineLevels
  }

  private static func hidden(_ axis: Axis, in extras: SheetFileExtras) -> Set<Int> {
    axis == .rows ? extras.hiddenRows : extras.hiddenColumns
  }

  /// Every group, outermost first.
  public static func groups(_ axis: Axis, in extras: SheetFileExtras) -> [Group] {
    let levels = levels(axis, in: extras)
    guard !levels.isEmpty else { return [] }
    let indexes = levels.keys.sorted()
    var groups: [Group] = []
    for level in 1...maxLevel {
      var start: Int?
      var previous = -2
      for index in indexes where (levels[index] ?? 0) >= level {
        if let s = start, index != previous + 1 {
          groups.append(Group(start: s, end: previous, level: level))
          start = index
        } else if start == nil {
          start = index
        }
        previous = index
      }
      if let s = start { groups.append(Group(start: s, end: previous, level: level)) }
    }
    return groups
  }

  /// The innermost group whose button is on `index`, keyed by that index.
  public static func buttons(_ axis: Axis, in extras: SheetFileExtras) -> [Int: Group] {
    var buttons: [Int: Group] = [:]
    for group in groups(axis, in: extras) {
      if let existing = buttons[group.summary], existing.level > group.level { continue }
      buttons[group.summary] = group
    }
    return buttons
  }

  public static func isCollapsed(_ group: Group, _ axis: Axis, in extras: SheetFileExtras) -> Bool {
    let hidden = hidden(axis, in: extras)
    guard !hidden.isEmpty else { return false }
    return (group.start...group.end).allSatisfy { hidden.contains($0) }
  }

  /// The deepest group level on an axis; 0 with no groups.
  public static func depth(_ axis: Axis, in extras: SheetFileExtras) -> Int {
    levels(axis, in: extras).values.max() ?? 0
  }

  /// The innermost group holding `index`, or whose button is on it.
  public static func group(at index: Int, _ axis: Axis, in extras: SheetFileExtras) -> Group? {
    groups(axis, in: extras)
      .filter { ($0.start...$0.summary).contains(index) }
      .max { $0.level < $1.level }
  }

  /// Whether grouping `span` would put any of it one level deeper.
  public static func canGroup(_ span: ClosedRange<Int>, _ axis: Axis, in extras: SheetFileExtras)
    -> Bool
  {
    let levels = levels(axis, in: extras)
    return span.contains { (levels[$0] ?? 0) < maxLevel }
  }

  /// Whether any of `span` is in a group.
  public static func canUngroup(
    _ span: ClosedRange<Int>, _ axis: Axis, in extras: SheetFileExtras
  ) -> Bool {
    let levels = levels(axis, in: extras)
    return span.contains { levels[$0] != nil }
  }

  /// Puts `span` one level deeper.
  public static func group(_ span: ClosedRange<Int>, _ axis: Axis, in extras: inout SheetFileExtras)
  {
    let levels = levels(axis, in: extras)
    for index in span {
      let next = min((levels[index] ?? 0) + 1, maxLevel)
      if axis == .rows {
        extras.rowOutlineLevels[index] = next
      } else {
        extras.columnOutlineLevels[index] = next
      }
    }
  }

  /// Takes `span` one level out. Rows that leave every group show again.
  public static func ungroup(
    _ span: ClosedRange<Int>, _ axis: Axis, in extras: inout SheetFileExtras
  ) {
    let levels = levels(axis, in: extras)
    for index in span {
      guard let level = levels[index] else { continue }
      let next = level > 1 ? level - 1 : nil
      if axis == .rows {
        extras.rowOutlineLevels[index] = next
        if next == nil { extras.hiddenRows.remove(index) }
      } else {
        extras.columnOutlineLevels[index] = next
        if next == nil { extras.hiddenColumns.remove(index) }
      }
    }
    // A button whose group is gone no longer marks a fold.
    if axis == .rows {
      let levels = extras.rowOutlineLevels
      extras.collapsedRows = extras.collapsedRows.filter { levels[$0 - 1] != nil }
    } else {
      let levels = extras.columnOutlineLevels
      extras.collapsedColumns = extras.collapsedColumns.filter { levels[$0 - 1] != nil }
    }
  }

  /// Folds or unfolds one group. Unfolding keeps groups inside it that were folded on their own.
  /// True when it folded.
  @discardableResult
  public static func toggle(_ group: Group, _ axis: Axis, in extras: inout SheetFileExtras) -> Bool
  {
    let collapse = !isCollapsed(group, axis, in: extras)
    let nestedFolded = collapse ? [] : foldedGroups(inside: group, axis, in: extras)
    var hidden = axis == .rows ? extras.hiddenRows : extras.hiddenColumns
    var collapsed = axis == .rows ? extras.collapsedRows : extras.collapsedColumns
    if collapse {
      hidden.formUnion(group.start...group.end)
      collapsed.insert(group.summary)
    } else {
      hidden.subtract(group.start...group.end)
      for inner in nestedFolded { hidden.formUnion(inner.start...inner.end) }
      collapsed.remove(group.summary)
    }
    if axis == .rows {
      extras.hiddenRows = hidden
      extras.collapsedRows = collapsed
    } else {
      extras.hiddenColumns = hidden
      extras.collapsedColumns = collapsed
    }
    return collapse
  }

  private static func foldedGroups(inside group: Group, _ axis: Axis, in extras: SheetFileExtras)
    -> [Group]
  {
    let collapsed = axis == .rows ? extras.collapsedRows : extras.collapsedColumns
    return groups(axis, in: extras).filter {
      $0.level > group.level && $0.start >= group.start && $0.end <= group.end
        && $0.summary <= group.end && collapsed.contains($0.summary)
        && isCollapsed($0, axis, in: extras)
    }
  }

  /// Shows every grouped row or column (`level` nil), or folds everything deeper than `level`.
  public static func showLevel(_ level: Int?, _ axis: Axis, in extras: inout SheetFileExtras) {
    let levels = levels(axis, in: extras)
    guard !levels.isEmpty else { return }
    let groups = groups(axis, in: extras)
    var hidden = axis == .rows ? extras.hiddenRows : extras.hiddenColumns
    var collapsed = Set<Int>()
    for (index, depth) in levels {
      if let level, depth > level {
        hidden.insert(index)
      } else {
        hidden.remove(index)
      }
    }
    if let level {
      for group in groups where group.level == level + 1 { collapsed.insert(group.summary) }
    }
    if axis == .rows {
      extras.hiddenRows = hidden
      extras.collapsedRows = collapsed
    } else {
      extras.hiddenColumns = hidden
      extras.collapsedColumns = collapsed
    }
  }

  /// Level button `level`, as other apps number them: 1 shows only the outermost rows, the
  /// highest shows everything.
  public static func showLevelButton(_ level: Int, _ axis: Axis, in extras: inout SheetFileExtras) {
    let depth = depth(axis, in: extras)
    guard depth > 0 else { return }
    showLevel(level > depth ? nil : level - 1, axis, in: &extras)
  }
}
