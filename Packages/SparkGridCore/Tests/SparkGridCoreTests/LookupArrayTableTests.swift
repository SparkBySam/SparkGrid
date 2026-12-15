import Formula
import GridCore
import XCTest

@testable import Calc

/// VLOOKUP and HLOOKUP over a table typed into the formula, or built by CHOOSE({1,2},…), gave
/// #VALUE! while INDEX, MATCH, LOOKUP and XLOOKUP took the same tables (1.10 bug hunt round
/// two, F1). Answers worked out from how other apps document these functions.
final class LookupArrayTableTests: XCTestCase {
  /// A1:A3 names, B1:B3 amounts.
  private func evaluate(_ formula: String) throws -> CellValue {
    let cells: [String: CellValue] = [
      "A1": .string("Ann"), "A2": .string("Bo"), "A3": .string("Cy"),
      "B1": .number(10), "B2": .number(20), "B3": .number(30),
    ]
    let evaluator = FormulaEvaluator { ref in cells[ref.address.a1] ?? .blank }
    return evaluator.evaluate(try FormulaParser.parse(formula))
  }

  func testVLookupReadsATypedTable() throws {
    XCTAssertEqual(try evaluate(#"=VLOOKUP(3,{1,"a";3,"b"},2,FALSE)"#), .string("b"))
    XCTAssertEqual(try evaluate(#"=VLOOKUP(2.5,{1,"a";3,"b"},2)"#), .string("a"))
    XCTAssertEqual(try evaluate(#"=VLOOKUP("b*",{"apple",1;"banana",2},2,FALSE)"#), .number(2))
    XCTAssertEqual(try evaluate(#"=VLOOKUP(9,{1,"a";3,"b"},2,FALSE)"#), .error(.na))
    XCTAssertEqual(try evaluate(#"=VLOOKUP(1,{1,"a"},3,FALSE)"#), .error(.ref))
  }

  func testHLookupReadsATypedTable() throws {
    XCTAssertEqual(try evaluate(#"=HLOOKUP("y",{"x","y";10,20},2,FALSE)"#), .number(20))
  }

  /// CHOOSE({1,2},B1:B3,A1:A3) puts the amounts left of the names, for a lookup to the left.
  func testChooseBuildsATwoColumnTable() throws {
    XCTAssertEqual(
      try evaluate("=VLOOKUP(20,CHOOSE({1,2},B1:B3,A1:A3),2,FALSE)"), .string("Bo"))
    XCTAssertEqual(try evaluate("=ROWS(CHOOSE({1,2},B1:B3,A1:A3))"), .number(3))
    XCTAssertEqual(try evaluate("=COLUMNS(CHOOSE({1,2},B1:B3,A1:A3))"), .number(2))
    XCTAssertEqual(try evaluate("=INDEX(CHOOSE({1,2},B1:B3,A1:A3),3,2)"), .string("Cy"))
    XCTAssertEqual(try evaluate("=SUM(CHOOSE({1,2},5,7))"), .number(12))
    XCTAssertEqual(try evaluate(#"=CHOOSE(2,"a","b","c")"#), .string("b"))
  }
}
