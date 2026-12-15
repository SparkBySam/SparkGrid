import XCTest

@testable import SparkGridCore

/// =SUM(A1:A3 showed #ERROR!; other apps offer to add the bracket (1.10 bug hunt round two, E1).
final class FormulaAutoCloseTests: XCTestCase {
  func testMissingBracketsAreAdded() {
    XCTAssertEqual(FormulaAutoClose.closed("=SUM(A1:A3"), "=SUM(A1:A3)")
    XCTAssertEqual(FormulaAutoClose.closed("=ROUND(AVERAGE(B2:B9),2"), "=ROUND(AVERAGE(B2:B9),2)")
    XCTAssertEqual(FormulaAutoClose.closed("=IF(A1>0,SUM(B1:B3"), "=IF(A1>0,SUM(B1:B3))")
    XCTAssertEqual(FormulaAutoClose.closed("=SUM(A1:A3  "), "=SUM(A1:A3)")
  }

  func testOtherFormulasAreLeftAlone() {
    XCTAssertNil(FormulaAutoClose.closed("=SUM(A1:A3)"))
    XCTAssertNil(FormulaAutoClose.closed("=SUM(A1:A3))"))
    XCTAssertNil(FormulaAutoClose.closed("=\"a(b\"&\"c\""))
    XCTAssertNil(FormulaAutoClose.closed("='My (Sheet'!A1+1"))
    XCTAssertNil(FormulaAutoClose.closed("=SUM(A1:A3,"))
    XCTAssertNil(FormulaAutoClose.closed("=\"open(text"))
    XCTAssertNil(FormulaAutoClose.closed("plain (text"))
    XCTAssertEqual(FormulaAutoClose.closed("=LEN(\"a(b\""), "=LEN(\"a(b\")")
  }

  @MainActor
  func testTypingClosesTheFormula() {
    let session = WorkbookSession()
    for (row, value) in ["1", "2", "3"].enumerated() {
      _ = session.run(id: "cell.set", arguments: ["address": "A\(row + 1)", "raw": value])
    }
    _ = session.run(id: "cell.set", arguments: ["address": "B1", "raw": "=SUM(A1:A3"])
    XCTAssertEqual(
      session.workbook.activeSheet.cell(at: CellAddress(row: 0, col: 1)).raw, "=SUM(A1:A3)")
  }
}
