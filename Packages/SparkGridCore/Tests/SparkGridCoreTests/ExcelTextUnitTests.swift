import Formula
import GridCore
import XCTest

@testable import Calc

/// LEN, LEFT, MID, RIGHT, FIND, SEARCH and REPLACE count UTF-16 units, as Excel does (docs/gaps.md
/// item 7, found Nov 19 against Excel 16.115): a Thai word with tone marks is 10, an emoji 2.
final class ExcelTextUnitTests: XCTestCase {
  private let thai = "ห้าบาทถ้วน"  // 8 letters as people see them, 10 UTF-16 units
  private let cells: [String: CellValue] = [
    "A1": .string("ห้าบาทถ้วน"), "A2": .string("😀"), "A3": .string("a😀b"),
    "A4": .string("e\u{301}"), "A5": .string("é"), "A6": .string("Price 💶 12"),
  ]

  private func value(_ formula: String) throws -> CellValue {
    let cells = self.cells
    let evaluator = FormulaEvaluator { ref in cells[ref.address.a1] ?? .blank }
    return evaluator.evaluate(try FormulaParser.parse(formula))
  }

  func testLengthsAreUTF16Units() throws {
    XCTAssertEqual(try value("=LEN(A1)"), .number(10))
    XCTAssertEqual(try value("=LEN(A2)"), .number(2))
    XCTAssertEqual(try value("=LEN(A3)"), .number(4))
    XCTAssertEqual(try value("=LEN(A4)"), .number(2), "e and a combining accent")
    XCTAssertEqual(try value("=LEN(A5)"), .number(1), "é as one character")
    XCTAssertEqual(try value("=LENB(A1)"), .number(10))
    XCTAssertEqual(try value("=LEN(\"\")"), .number(0))
  }

  func testLeftRightAndMidCutByUnits() throws {
    XCTAssertEqual(try value("=LEFT(A1,2)"), .string("ห\u{E49}"), "the tone mark is its own unit")
    XCTAssertEqual(try value("=LEFT(A1,1)"), .string("ห"))
    XCTAssertEqual(try value("=RIGHT(A3,3)"), .string("😀b"))
    XCTAssertEqual(try value("=LEFT(A3,3)"), .string("a😀"))
    XCTAssertEqual(try value("=MID(A3,2,2)"), .string("😀"))
    XCTAssertEqual(try value("=MID(A1,3,1)"), .string("า"))
    XCTAssertEqual(try value("=MID(A1,9,5)"), .string("วน"))
    XCTAssertEqual(try value("=LEFT(A1,LEN(A1))"), .string(thai))
    // Half an emoji is half a pair: shown as the replacement character, one unit long.
    XCTAssertEqual(try value("=LEN(LEFT(A2,1))"), .number(1))
  }

  func testFindSearchAndReplaceUseTheSamePositions() throws {
    XCTAssertEqual(try value("=FIND(\"b\",A3)"), .number(4))
    XCTAssertEqual(try value("=SEARCH(\"B\",A3)"), .number(4))
    XCTAssertEqual(try value("=FIND(\"12\",A6)"), .number(10))
    XCTAssertEqual(try value("=MID(A6,FIND(\"12\",A6),2)"), .string("12"))
    XCTAssertEqual(try value("=SEARCH(\"1?\",A6,3)"), .number(10))
    XCTAssertEqual(try value("=REPLACE(A3,2,2,\"-\")"), .string("a-b"))
    XCTAssertEqual(try value("=REPLACE(A1,1,2,\"\")"), .string("าบาทถ้วน"))
  }
}
