import Formula
import GridCore
import Model
import XCTest

@testable import Calc

/// A defined name shaped like letters and a number that is not a cell on a sheet (past column
/// XFD or row 1,048,576), such as Double19, is the name, as in other apps; it read an empty cell.
final class NameShapedLikeCellTests: XCTestCase {
  private func value(_ formula: String, names: [String: String] = [:]) throws -> CellValue {
    let cells: [String: CellValue] = [
      "B1": .number(5), "XFD1": .number(7), "A1048576": .number(9),
    ]
    var evaluator = FormulaEvaluator { ref in cells[ref.address.a1] ?? .blank }
    evaluator.namedRangeLookup = { name in
      names[name.uppercased()].flatMap { try? FormulaParser.parse("=" + $0) }
    }
    return evaluator.evaluate(try FormulaParser.parse(formula))
  }

  func testNamesPastTheLastColumnOrRowAreNames() throws {
    let names = ["DOUBLE19": "2*B1", "XFE1": "B1+1", "A1048577": "B1-1", "PING19": "B1*10"]
    XCTAssertEqual(try value("=Double19", names: names), .number(10))
    XCTAssertEqual(try value("=Double19+1", names: names), .number(11))
    XCTAssertEqual(try value("=XFE1", names: names), .number(6))
    XCTAssertEqual(try value("=A1048577", names: names), .number(4))
    XCTAssertEqual(try value("=SUM(Ping19,1)", names: names), .number(51))
    // Not defined: #NAME?, as other apps show it, not an empty cell's 0.
    XCTAssertEqual(try value("=Quad19"), .error(.name))
  }

  func testRealCellsStillWin() throws {
    XCTAssertEqual(try value("=XFD1"), .number(7))
    XCTAssertEqual(try value("=$XFD$1"), .number(7))
    XCTAssertEqual(try value("=A1048576"), .number(9))
    XCTAssertEqual(try value("=B1*2"), .number(10))
    XCTAssertEqual(try value("=SUM(B1:B1)"), .number(5))
  }

  func testInsertingRowsLeavesTheNameAlone() {
    let shifted = FormulaRewriter.shiftForStructure(
      "=Double19+B20", formulaSheetName: "S", mutatedSheetName: "S",
      axis: .row, change: .insert(at: 5, count: 2))
    XCTAssertEqual(shifted, "=Double19+B22")
  }

  func testWorkbookNameReadsItsCells() {
    var sheet = Sheet(name: "S")
    sheet.setCell(Cell(raw: "21"), at: CellAddress(row: 0, col: 1))
    sheet.setCell(Cell(raw: "=Double19"), at: CellAddress(row: 1, col: 0))
    var workbook = Workbook(sheets: [sheet])
    workbook.namedRanges = [
      "DOUBLE19": NamedRange(formulaName: "Double19", refersTo: "=S!$B$1*2", sheetName: "S")
    ]
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: true)
    XCTAssertEqual(
      engine.sheetDisplayValue(at: CellAddress(row: 1, col: 0), sheet: sheet), .number(42))
  }
}
