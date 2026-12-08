import Foundation
import GridCore
import Model

/// What differs between two versions of a workbook, cell by cell (Sam, Dec 4: History should
/// show what a version looked like and what changed, as Google Sheets does). Shared by the Mac
/// and iPad. Pure: it reads two workbooks and returns a list, so it can run off the main thread.
public enum WorkbookComparison {
  /// More changed cells than this on one sheet are counted but not listed.
  public static let maxListedCells = 5_000

  public enum CellChangeKind: Equatable, Sendable {
    /// Empty before, holds something now.
    case added
    /// Held something before, empty now.
    case removed
    /// What was typed (or spilled) differs.
    case edited
    /// Same content, different look (number format, font, fill, borders).
    case formatted
  }

  public struct CellChange: Equatable, Sendable {
    public var address: CellAddress
    public var kind: CellChangeKind
    /// What was typed in the earlier version, or a spilled value; empty when nothing was.
    public var before: String
    /// What is typed in the later version, or a spilled value; empty when nothing is.
    public var after: String
  }

  public enum SheetStatus: Equatable, Sendable {
    case same
    case added
    case removed
    case renamed(from: String)
  }

  public struct SheetChanges: Equatable, Sendable {
    /// The sheet's name in the later version, or in the earlier one for a removed sheet.
    public var name: String
    /// The sheet's name in the earlier version; nil for a sheet added since.
    public var earlierName: String?
    public var status: SheetStatus
    /// Changed cells, top to bottom then left to right, at most `maxListedCells`.
    public var cells: [CellChange]
    /// Every changed cell, listed or not.
    public var changedCellCount: Int

    public var isUnchanged: Bool { status == .same && changedCellCount == 0 }

    /// One line for a list: "Budget: 12 cells changed", "Notes: added".
    public var summary: String {
      switch status {
      case .added: return "\(name): sheet added"
      case .removed: return "\(name): sheet removed"
      case .renamed(let from):
        return "\(name): renamed from \(from)" + (changedCellCount > 0 ? ", \(cellsText)" : "")
      case .same: return "\(name): " + (changedCellCount > 0 ? cellsText : "no changes")
      }
    }

    private var cellsText: String {
      changedCellCount == 1 ? "1 cell changed" : "\(changedCellCount) cells changed"
    }
  }

  /// The sheets of `later` in order, then the sheets only `earlier` has, each with its changed
  /// cells. Sheets match by id first (a Spark Grid file keeps them), then by name (an Excel file
  /// gets new ids each time it opens).
  public static func compare(earlier: Workbook, later: Workbook) -> [SheetChanges] {
    var unmatched = Array(earlier.sheets.indices)
    var result: [SheetChanges] = []

    func take(_ match: (Sheet) -> Bool) -> Sheet? {
      guard let position = unmatched.firstIndex(where: { match(earlier.sheets[$0]) }) else {
        return nil
      }
      return earlier.sheets[unmatched.remove(at: position)]
    }

    // Ids first for every sheet, so a renamed sheet isn't taken by name by another one.
    var matches: [Sheet?] = later.sheets.map { sheet in take { $0.id == sheet.id } }
    for (index, sheet) in later.sheets.enumerated() where matches[index] == nil {
      matches[index] = take { $0.name.caseInsensitiveCompare(sheet.name) == .orderedSame }
    }

    for (index, sheet) in later.sheets.enumerated() {
      guard let old = matches[index] else {
        let cells = changedCells(from: Sheet(name: sheet.name), to: sheet)
        result.append(
          SheetChanges(
            name: sheet.name, earlierName: nil, status: .added, cells: cells.listed,
            changedCellCount: cells.count))
        continue
      }
      let cells = changedCells(from: old, to: sheet)
      let status: SheetStatus = old.name == sheet.name ? .same : .renamed(from: old.name)
      result.append(
        SheetChanges(
          name: sheet.name, earlierName: old.name, status: status, cells: cells.listed,
          changedCellCount: cells.count))
    }
    for index in unmatched {
      let old = earlier.sheets[index]
      let cells = changedCells(from: old, to: Sheet(name: old.name))
      result.append(
        SheetChanges(
          name: old.name, earlierName: old.name, status: .removed, cells: cells.listed,
          changedCellCount: cells.count))
    }
    return result
  }

  /// Changed cells between two sheets, sorted, with the full count.
  static func changedCells(from old: Sheet, to new: Sheet) -> (listed: [CellChange], count: Int) {
    var addresses = Set(old.cells.keys)
    addresses.formUnion(new.cells.keys)
    var changes: [CellChange] = []
    for address in addresses {
      let before = old.cells[address] ?? Cell()
      let after = new.cells[address] ?? Cell()
      if let kind = kind(before: before, after: after) {
        changes.append(
          CellChange(
            address: address, kind: kind, before: content(of: before), after: content(of: after)))
      }
    }
    changes.sort { $0.address < $1.address }
    let count = changes.count
    if count > maxListedCells { changes.removeLast(count - maxListedCells) }
    return (changes, count)
  }

  static func kind(before: Cell, after: Cell) -> CellChangeKind? {
    let oldText = content(of: before)
    let newText = content(of: after)
    if oldText != newText || (before.isText ?? false) != (after.isText ?? false) {
      if oldText.isEmpty { return .added }
      if newText.isEmpty { return .removed }
      return .edited
    }
    let oldFormat = before.format ?? CellFormat()
    let newFormat = after.format ?? CellFormat()
    return oldFormat == newFormat ? nil : .formatted
  }

  /// What a person sees as the cell's content: what was typed, or the value spilled into it.
  static func content(of cell: Cell) -> String {
    if !cell.raw.isEmpty { return cell.raw }
    return cell.isSpilled ? (cell.importedFormulaResult ?? "") : ""
  }
}
