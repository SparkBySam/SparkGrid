import SparkGridCore
import UIKit

/// Text to Columns and Remove Duplicates on iPad (Nov 24), as the Mac's Data menu. Highlight
/// Duplicates is a conditional formatting rule (Highlight › Add Rule › Duplicate Values).
extension WorkbookDocument {
  // MARK: - Text to Columns

  /// The column to split: the selection when it is one column wide, or the filled block under
  /// the active cell. Nil when the selection spans more than one column.
  func textToColumnsSource(_ selection: CellRange) -> CellRange? {
    var range = selection
    if selection.start == selection.end, let region = contiguousRegion(around: selection.start) {
      let r = region.normalized
      range = CellRange(
        start: CellAddress(row: r.minRow, col: selection.start.col),
        end: CellAddress(row: r.maxRow, col: selection.start.col))
    }
    let n = range.normalized
    return n.minCol == n.maxCol ? range : nil
  }

  /// Each row's fields; a formula row keeps its formula.
  func textToColumnsGrid(_ source: CellRange, options: TextSplitter.Options, limit: Int? = nil)
    -> [[String]]
  {
    let n = source.normalized
    let last = limit.map { min(n.maxRow, n.minRow + $0 - 1) } ?? n.maxRow
    return (n.minRow...last).map { row in
      let raw = activeSheet.cell(at: CellAddress(row: row, col: n.minCol)).raw
      if FormulaSyntax.isFormula(raw) { return [raw] }
      return TextSplitter.split(raw, options: options).map {
        $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
          .replacingOccurrences(of: "\r", with: " ")
      }
    }
  }

  /// Filled cells to the right that the split would write over.
  func textToColumnsOverwrites(_ source: CellRange, width: Int) -> Int {
    let n = source.normalized
    guard width > 1 else { return 0 }
    var count = 0
    for row in n.minRow...n.maxRow {
      for col in (n.minCol + 1)..<(n.minCol + width)
      where !activeSheet.cell(at: CellAddress(row: row, col: col)).raw.isEmpty {
        count += 1
      }
    }
    return count
  }

  /// Splits the column into the columns to its right, read as typing reads it. One Undo step.
  @discardableResult
  func applyTextToColumns(
    _ source: CellRange, options: TextSplitter.Options, undoManager: UndoManager?
  ) -> CellRange? {
    let n = source.normalized
    var grid = textToColumnsGrid(source, options: options)
    let width = grid.map(\.count).max() ?? 1
    for (offset, fields) in grid.enumerated() {
      let row = n.minRow + offset
      if fields.count == 1, FormulaSyntax.isFormula(fields[0]) {
        grid[offset] = (0..<width).map {
          activeSheet.cell(at: CellAddress(row: row, col: n.minCol + $0)).raw
        }
      } else {
        grid[offset] = fields + Array(repeating: "", count: width - fields.count)
      }
    }
    let text = grid.map { $0.joined(separator: "\t") }.joined(separator: "\n")
    let done = paste(
      text, at: CellAddress(row: n.minRow, col: n.minCol), copiedFrom: nil,
      undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Text to Columns"))
    return done
  }

  // MARK: - Remove Duplicates

  /// Rows of `block` that repeat an earlier row in every column, ignoring case; the header row
  /// is never one.
  func duplicateRows(in block: CellRange, header: Bool) -> [Int] {
    let n = block.normalized
    let first = n.minRow + (header ? 1 : 0)
    guard first <= n.maxRow else { return [] }
    var seen = Set<String>()
    var repeats: [Int] = []
    for row in first...n.maxRow {
      let key = (n.minCol...n.maxCol).map {
        displayText(at: CellAddress(row: row, col: $0)).lowercased()
      }.joined(separator: "\u{1F}")
      if !seen.insert(key).inserted { repeats.append(row) }
    }
    return repeats
  }

  /// Removes repeated rows; the first of each stays and the rows below close up. One Undo
  /// step. Returns how many went.
  @discardableResult
  func removeDuplicates(in block: CellRange, header: Bool, undoManager: UndoManager?) -> Int {
    let n = block.normalized
    let repeats = duplicateRows(in: block, header: header)
    guard !repeats.isEmpty, refusal([block], structural: true, permission: .sort) == nil
    else { return 0 }
    let first = n.minRow + (header ? 1 : 0)
    let repeatSet = Set(repeats)
    let kept = (first...n.maxRow).filter { !repeatSet.contains($0) }
    var copy = workbook
    guard
      commands.apply(
        id: "data.sort",
        arguments: [
          "sheet": activeSheet.name, "range": block.a1Label, "column": String(n.minCol),
          "header": header ? "true" : "false",
          "order": (kept + repeats).map(String.init).joined(separator: ","),
        ], to: &copy
      ).ok
    else { return 0 }
    var sheet = copy.activeSheet
    for row in (n.maxRow - repeats.count + 1)...n.maxRow {
      for col in n.minCol...n.maxCol {
        sheet.cells.removeValue(forKey: CellAddress(row: row, col: col))
      }
    }
    copy.activeSheet = sheet
    replaceRebuilding(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Remove Duplicates"))
    return repeats.count
  }
}
