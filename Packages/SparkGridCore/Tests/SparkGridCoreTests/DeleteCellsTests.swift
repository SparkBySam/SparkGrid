import XCTest

@testable import Engine
@testable import Formula
@testable import GridCore
@testable import Model

/// Delete Cells removes a block and closes the gap; formulas follow the cells that moved.
final class DeleteCellsTests: XCTestCase {
  // B2:B3 deleted (rows 1...2, column 1).
  private func up(_ raw: String, on sheet: String = "Data") -> String {
    FormulaRewriter.deletingCells(
      raw, formulaSheetName: sheet, sheetName: "Data", rows: 1...2, columns: 1...1, shiftUp: true)
  }

  private func left(_ raw: String) -> String {
    FormulaRewriter.deletingCells(
      raw, formulaSheetName: "Data", sheetName: "Data", rows: 1...1, columns: 1...2, shiftUp: false)
  }

  func testShiftUpReferences() {
    XCTAssertEqual(up("=B5*2"), "=B3*2")
    XCTAssertEqual(up("=B2"), "=#REF!")
    XCTAssertEqual(up("=B1+C5"), "=B1+C5")  // above the block, and another column
    XCTAssertEqual(up("=SUM(B1:B10)"), "=SUM(B1:B8)")
    XCTAssertEqual(up("=SUM(B2:B3)"), "=SUM(#REF!)")
    XCTAssertEqual(up("=SUM(A1:C10)"), "=SUM(A1:C10)")  // reaches outside the column
    XCTAssertEqual(up("=SUM(B:B)"), "=SUM(B:B)")
    XCTAssertEqual(up("=Data!B5", on: "Summary"), "=Data!B3")
    XCTAssertEqual(up("=B5", on: "Summary"), "=B5")
  }

  func testShiftLeftReferences() {
    XCTAssertEqual(left("=E2"), "=C2")
    XCTAssertEqual(left("=C2"), "=#REF!")
    XCTAssertEqual(left("=E3"), "=E3")  // another row
    XCTAssertEqual(left("=SUM(A2:F2)"), "=SUM(A2:D2)")
  }

  func testSheetCellsMoveUp() throws {
    var sheet = Sheet(name: "Data")
    for row in 0..<6 {
      sheet.setCell(Cell(raw: "b\(row)"), at: CellAddress(row: row, col: 1))
      sheet.setCell(Cell(raw: "c\(row)"), at: CellAddress(row: row, col: 2))
    }
    sheet.fileExtras.comments = [
      CellComment(address: CellAddress(row: 4, col: 1), author: "", text: "moves"),
      CellComment(address: CellAddress(row: 2, col: 1), author: "", text: "goes"),
    ]
    try SheetCellDeletion.apply(
      &sheet,
      block: CellRange(start: CellAddress(row: 1, col: 1), end: CellAddress(row: 2, col: 1)),
      shiftUp: true)
    let columnB = (0..<6).map { sheet.cell(at: CellAddress(row: $0, col: 1)).raw }
    XCTAssertEqual(columnB, ["b0", "b3", "b4", "b5", "", ""])
    XCTAssertEqual(sheet.cell(at: CellAddress(row: 1, col: 2)).raw, "c1")  // column C stays
    XCTAssertEqual(sheet.fileExtras.comments.map(\.text), ["moves"])
    XCTAssertEqual(sheet.fileExtras.comments.first?.address, CellAddress(row: 2, col: 1))
  }

  func testSheetCellsMoveLeft() throws {
    var sheet = Sheet(name: "Data")
    for col in 0..<5 { sheet.setCell(Cell(raw: "\(col)"), at: CellAddress(row: 0, col: col)) }
    try SheetCellDeletion.apply(
      &sheet,
      block: CellRange(start: CellAddress(row: 0, col: 1), end: CellAddress(row: 0, col: 1)),
      shiftUp: false)
    XCTAssertEqual(
      (0..<5).map { sheet.cell(at: CellAddress(row: 0, col: $0)).raw }, ["0", "2", "3", "4", ""])
  }

  func testAMergeAcrossTheEdgeRefuses() {
    var sheet = Sheet(name: "Data")
    sheet.mergedRanges = [
      CellRange(start: CellAddress(row: 4, col: 0), end: CellAddress(row: 4, col: 1))
    ]
    XCTAssertThrowsError(
      try SheetCellDeletion.apply(
        &sheet,
        block: CellRange(start: CellAddress(row: 1, col: 1), end: CellAddress(row: 1, col: 1)),
        shiftUp: true))
    // A merge wholly below, in the moving column, moves with it.
    sheet.mergedRanges = [
      CellRange(start: CellAddress(row: 4, col: 1), end: CellAddress(row: 5, col: 1))
    ]
    XCTAssertNoThrow(
      try SheetCellDeletion.apply(
        &sheet,
        block: CellRange(start: CellAddress(row: 1, col: 1), end: CellAddress(row: 1, col: 1)),
        shiftUp: true))
    XCTAssertEqual(
      sheet.mergedRanges,
      [CellRange(start: CellAddress(row: 3, col: 1), end: CellAddress(row: 4, col: 1))])
  }
}
