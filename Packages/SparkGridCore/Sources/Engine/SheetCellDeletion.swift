import CoreGraphics
import Foundation
import GridCore
import Model

/// Delete Cells: removes a block and closes the gap, moving the cells below it up (or the cells
/// to its right left) within the block's columns (or rows). Values, formats, comments, single-cell
/// links and merged cells inside the part that moves go with it. Formulas are the caller's, with
/// `FormulaRewriter.deletingCells`, since they can live on any sheet.
public nonisolated enum SheetCellDeletion {
  public enum Refusal: Error, Equatable {
    /// A merged cell or a table crosses the edge of the cells that would move.
    case wouldSplit
  }

  public static func apply(_ sheet: inout Sheet, block: CellRange, shiftUp: Bool) throws {
    let b = block.normalized
    let rows = b.minRow...b.maxRow
    let cols = b.minCol...b.maxCol
    let count = shiftUp ? rows.count : cols.count
    // The area that changes: the block and everything after it in its columns (or rows).
    func inArea(_ a: CellAddress) -> Bool {
      shiftUp
        ? cols.contains(a.col) && a.row >= b.minRow : rows.contains(a.row) && a.col >= b.minCol
    }
    func inBlock(_ a: CellAddress) -> Bool { rows.contains(a.row) && cols.contains(a.col) }
    func moved(_ a: CellAddress) -> CellAddress {
      shiftUp
        ? CellAddress(row: a.row - count, col: a.col) : CellAddress(row: a.row, col: a.col - count)
    }
    func touchesArea(_ r: CellRange) -> Bool {
      let n = r.normalized
      return shiftUp
        ? n.maxCol >= b.minCol && n.minCol <= b.maxCol && n.maxRow >= b.minRow
        : n.maxRow >= b.minRow && n.minRow <= b.maxRow && n.maxCol >= b.minCol
    }
    func insideArea(_ r: CellRange) -> Bool {
      let n = r.normalized
      return inArea(CellAddress(row: n.minRow, col: n.minCol))
        && inArea(CellAddress(row: n.maxRow, col: n.maxCol))
    }
    func insideBlock(_ r: CellRange) -> Bool {
      let n = r.normalized
      return inBlock(CellAddress(row: n.minRow, col: n.minCol))
        && inBlock(CellAddress(row: n.maxRow, col: n.maxCol))
    }
    func movedRange(_ r: CellRange) -> CellRange {
      CellRange(start: moved(r.start), end: moved(r.end))
    }
    // A merge either lies wholly in the block (it goes), wholly after it in the area (it moves),
    // or misses the area. Anything else would be cut in two.
    for merge in sheet.mergedRanges where touchesArea(merge) {
      let n = merge.normalized
      let afterBlock =
        shiftUp ? n.minRow > b.maxRow : n.minCol > b.maxCol
      guard insideArea(merge), insideBlock(merge) || afterBlock else { throw Refusal.wouldSplit }
    }
    for table in sheet.fileExtras.tables where touchesArea(table.range) {
      throw Refusal.wouldSplit
    }

    let affected = sheet.cells.filter { inArea($0.key) }
    for address in affected.keys { sheet.setCell(Cell(), at: address) }
    for (address, cell) in affected where !inBlock(address) {
      sheet.setCell(cell, at: moved(address))
    }
    sheet.mergedRanges = sheet.mergedRanges.compactMap { merge in
      guard touchesArea(merge) else { return merge }
      return insideBlock(merge) ? nil : movedRange(merge)
    }
    sheet.fileExtras.comments = sheet.fileExtras.comments.compactMap { comment in
      guard inArea(comment.address) else { return comment }
      if inBlock(comment.address) { return nil }
      var next = comment
      next.address = moved(comment.address)
      return next
    }
    sheet.fileExtras.hyperlinks = sheet.fileExtras.hyperlinks.compactMap { link in
      guard touchesArea(link.range) else { return link }
      if insideBlock(link.range) { return nil }
      guard insideArea(link.range) else { return link }
      let n = link.range.normalized
      let afterBlock = shiftUp ? n.minRow > b.maxRow : n.minCol > b.maxCol
      guard afterBlock else { return link }
      var next = link
      next.range = movedRange(link.range)
      return next
    }
  }
}
