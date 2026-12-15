import AppKit
import SparkGridCore

/// Delete Cells… removes only the selected cells and closes the gap: the cells below move up,
/// or the cells to the right move left, as in other spreadsheet apps. Formulas that pointed at
/// the moved cells follow them; ones that pointed at a deleted cell show #REF!. Several blocks
/// picked with ⌘ go in one step (asked for by Sam, Dec 15).
extension SpreadsheetViewModel {
  /// Asks which way to close the gap, then deletes.
  func confirmDeleteSelectedCells() {
    commitEditIfNeeded()
    let alert = NSAlert()
    alert.messageText = String(localized: "Delete the selected cells?")
    alert.informativeText = String(
      localized: "The cells next to them move in to fill the space. Formulas follow them.")
    alert.addButton(withTitle: String(localized: "Shift Cells Up"))
    alert.addButton(withTitle: String(localized: "Shift Cells Left"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    let act: (NSApplication.ModalResponse) -> Void = { [weak self] response in
      switch response {
      case .alertFirstButtonReturn: self?.deleteSelectedCells(shiftUp: true)
      case .alertSecondButtonReturn: self?.deleteSelectedCells(shiftUp: false)
      default: break
      }
    }
    if let window = NSApp.keyWindow ?? NSApp.mainWindow {
      alert.beginSheetModal(for: window, completionHandler: act)
    } else {
      act(alert.runModal())
    }
  }

  func deleteSelectedCells(shiftUp: Bool) {
    commitEditIfNeeded()
    let blocks = (selectionRanges.isEmpty ? [selectionRange] : selectionRanges).map {
      let n = $0.normalized
      return CellRange(
        start: CellAddress(row: n.minRow, col: n.minCol),
        end: CellAddress(row: n.maxRow, col: n.maxCol))
    }
    guard !blocks.isEmpty else { return }
    // Overlapping blocks would delete some cells twice.
    for (i, a) in blocks.enumerated() {
      for b in blocks[(i + 1)...]
      where a.start.row <= b.end.row && b.start.row <= a.end.row && a.start.col <= b.end.col
        && b.start.col <= a.end.col
      {
        explainRefusedDeleteCells(overlap: true)
        return
      }
    }
    let sheet = activeSheet
    let areas = blocks.map { b in
      shiftUp
        ? CellRange(
          start: b.start,
          end: CellAddress(row: max(b.end.row, sheet.effectiveRowCount - 1), col: b.end.col))
        : CellRange(
          start: b.start,
          end: CellAddress(row: b.end.row, col: max(b.end.col, sheet.effectiveColumnCount - 1)))
    }
    guard protectionAllows(areas, structural: true) else { return }

    // Later blocks first, so earlier ones keep their place.
    let ordered = blocks.sorted {
      shiftUp ? $0.start.row > $1.start.row : $0.start.col > $1.start.col
    }
    let before = workbook
    var book = workbook
    let sheetName = sheet.name
    for block in ordered {
      var edited = book.activeSheet
      do {
        try SheetCellDeletion.apply(&edited, block: block, shiftUp: shiftUp)
      } catch {
        explainRefusedDeleteCells(overlap: false)
        return
      }
      book.activeSheet = edited
      let rows = block.start.row...block.end.row
      let cols = block.start.col...block.end.col
      // Only a reference in the block's columns (or rows) can change, so a formula whose text
      // names none of them is not parsed. Parsing every formula made a move hang on a big
      // workbook (Nov 19).
      let pattern =
        shiftUp
        ? "(?<![A-Za-z0-9_.])\\$?(?:"
          + cols.map { NSRegularExpression.escapedPattern(for: A1Notation.columnLabel(for: $0)) }
          .joined(separator: "|") + ")\\$?[0-9]"
        : "[A-Za-z]\\$?(?:" + rows.map { String($0 + 1) }.joined(separator: "|") + ")(?![0-9])"
      let mentions = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
      func mightChange(_ raw: String) -> Bool {
        guard let mentions else { return true }
        return mentions.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)) != nil
      }
      for index in book.sheets.indices {
        var each = book.sheets[index]
        var changed = false
        let onSheet = each.name.caseInsensitiveCompare(sheetName) == .orderedSame
        for (address, cell) in each.cells
        where FormulaSyntax.isFormula(cell.raw) && mightChange(cell.raw) {
          // A formula on another sheet can only point here by naming this sheet.
          if !onSheet, cell.raw.range(of: sheetName, options: .caseInsensitive) == nil {
            continue
          }
          let next = FormulaRewriter.deletingCells(
            cell.raw, formulaSheetName: each.name, sheetName: sheetName, rows: rows,
            columns: cols, shiftUp: shiftUp)
          guard next != cell.raw else { continue }
          var updated = cell
          updated.raw = next
          updated.importedFormulaResult = nil
          updated.importedFormulaValueType = nil
          each.setCell(updated, at: address)
          changed = true
        }
        if changed { book.sheets[index] = each }
      }
    }
    workbook = book
    registerWorkbookStructureUndo(before: before, action: "Delete Cells")
    if let first = blocks.min(by: { ($0.start.row, $0.start.col) < ($1.start.row, $1.start.col) }) {
      select(first.start)
    }
    notifyGridRefresh()
  }

  private func explainRefusedDeleteCells(overlap: Bool) {
    let alert = NSAlert()
    alert.messageText = String(localized: "These cells can't be deleted that way.")
    alert.informativeText =
      overlap
      ? String(localized: "The selected blocks overlap. Select blocks that don't share cells.")
      : String(
        localized:
          "Moving the cells would split a merged cell or a table. Unmerge it, or delete whole rows or columns instead."
      )
    if let window = NSApp.keyWindow ?? NSApp.mainWindow {
      alert.beginSheetModal(for: window)
    } else {
      alert.runModal()
    }
  }
}
