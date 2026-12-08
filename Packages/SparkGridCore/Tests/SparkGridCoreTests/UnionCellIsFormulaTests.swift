import Formula
import GridCore
import Model
import XCTest

@testable import Calc

/// docs/gaps.md item 6 (1.9): the comma union operator in brackets, CELL's "width", "format",
/// "color", "parentheses" and "protect", and ISFORMULA of a range spilling.
final class UnionCellIsFormulaTests: XCTestCase {
  private let cells: [String: CellValue] = [
    "B1": .number(1), "B2": .number(2), "B3": .number(3), "B4": .number(100),
    "B5": .number(5), "B6": .number(6), "C1": .string("x"),
  ]

  private func value(_ formula: String) throws -> CellValue {
    let cells = self.cells
    let evaluator = FormulaEvaluator { ref in cells[ref.address.a1] ?? .blank }
    return evaluator.evaluate(try FormulaParser.parse(formula))
  }

  func testUnionInAggregates() throws {
    XCTAssertEqual(try value("=SUM((B1:B3,B5:B6))"), .number(17))
    XCTAssertEqual(try value("=SUM((B1:B3,B5:B6),B4)"), .number(117))
    XCTAssertEqual(try value("=COUNT((B1:B3,B5:B6,C1))"), .number(5))
    XCTAssertEqual(try value("=COUNTA((B1:B3,C1))"), .number(4))
    XCTAssertEqual(try value("=MAX((B1:B3,B5:B6))"), .number(6))
    XCTAssertEqual(try value("=MIN((B5:B6,B2))"), .number(2))
    XCTAssertEqual(try value("=AVERAGE((B1:B3,B5:B6))"), .number(3.4))
    XCTAssertEqual(try value("=PRODUCT((B2,B3))"), .number(6))
    XCTAssertEqual(try value("=LARGE((B1:B3,B5:B6),2)"), .number(5))
    XCTAssertEqual(try value("=AREAS((B1:B3,B5:B6,C1))"), .number(3))
    XCTAssertEqual(try value("=(B1,B2)"), .error(.value))
    // Brackets around one thing are only brackets.
    XCTAssertEqual(try value("=SUM((B1:B3))"), .number(6))
    XCTAssertEqual(try value("=(1+2)*3"), .number(9))
    // Only references join into a union; `(1,2)` and a misplaced comma stay mistakes.
    XCTAssertThrowsError(try FormulaParser.parse("=SUM((1,2))"))
    XCTAssertThrowsError(try FormulaParser.parse("=IFERROR((B1+B2,0),\"\")"))
  }

  func testUnionIsWrittenBackAsTyped() throws {
    let expr = try FormulaParser.parse("=SUM((B1:B3,B5:B6))")
    XCTAssertEqual(
      FormulaRewriter.adjustedFormulaText(expr: expr, rowDelta: 1, colDelta: 0),
      "=SUM((B2:B4,B6:B7))")
  }

  func testUnionReadsAreDependencies() throws {
    let expr = try FormulaParser.parse("=SUM((B1:B3,B5))")
    let deps = FormulaDependencies.collectForIngest(
      from: expr, activeSheetName: "S", maxRow: 99, maxCol: 9, collectWatchedRanges: true)
    XCTAssertTrue(deps.deps.contains(CellAddress(row: 4, col: 1)))
    XCTAssertEqual(deps.ranges.count, 1)
  }

  /// The formula's own cell and, when it spills, every value it spills.
  private func engineValue(_ formula: String, at address: CellAddress, sheet: Sheet) -> (
    CellValue?, [CellValue]
  ) {
    var withFormula = sheet
    withFormula.setCell(Cell(raw: formula), at: address)
    let engine = FormulaEngine()
    engine.rebuild(workbook: Workbook(sheets: [withFormula]), recalculate: true)
    let shown = engine.sheetDisplayValue(at: address, sheet: withFormula)
    let spilled =
      engine.spillArray(at: address, sheet: withFormula, activeSheet: withFormula)?.values ?? []
    return (shown, spilled)
  }

  private var formatted: Sheet {
    var sheet = Sheet(name: "S")
    func set(_ a1: String, _ raw: String, code: String?, unlocked: Bool = false) {
      var format = CellFormat()
      format.formatCode = code
      if unlocked { format.locked = false }
      var cell = Cell(raw: raw)
      cell.format = format
      sheet.setCell(cell, at: A1Reference.parseFormulaRef(a1)?.address ?? .origin)
    }
    set("A1", "1", code: nil)
    set("A2", "1", code: "0.00")
    set("A3", "1", code: "#,##0")
    set("A4", "1", code: "$#,##0.00_);[Red]($#,##0.00)")
    set("A5", "1", code: "0%")
    set("A6", "1", code: "0.00E+00")
    set("A7", "1", code: "m/d/yy")
    set("A8", "1", code: "d-mmm")
    set("A9", "1", code: "h:mm AM/PM")
    set("A10", "1", code: "(#,##0)", unlocked: true)
    set("A11", "x", code: "@")
    sheet.columnWidths[3] = 140
    return sheet
  }

  func testCellFormatColorParenthesesProtect() {
    let cases: [(String, CellValue)] = [
      ("=CELL(\"format\",A1)", .string("G")), ("=CELL(\"format\",A2)", .string("F2")),
      ("=CELL(\"format\",A3)", .string(",0")), ("=CELL(\"format\",A4)", .string("C2-")),
      ("=CELL(\"format\",A5)", .string("P0")), ("=CELL(\"format\",A6)", .string("S2")),
      ("=CELL(\"format\",A7)", .string("D4")), ("=CELL(\"format\",A8)", .string("D2")),
      ("=CELL(\"format\",A9)", .string("D7")), ("=CELL(\"format\",A10)", .string(",0()")),
      ("=CELL(\"format\",A11)", .string("@")),
      ("=CELL(\"color\",A4)", .number(1)), ("=CELL(\"color\",A3)", .number(0)),
      ("=CELL(\"parentheses\",A10)", .number(1)), ("=CELL(\"parentheses\",A4)", .number(0)),
      ("=CELL(\"protect\",A1)", .number(1)), ("=CELL(\"protect\",A10)", .number(0)),
    ]
    for (formula, expected) in cases {
      let (shown, _) = engineValue(formula, at: CellAddress(row: 0, col: 5), sheet: formatted)
      XCTAssertEqual(shown, expected, formula)
    }
  }

  func testCellWidthSpillsWidthAndDefault() {
    let (defaultWidth, defaultFlag) = engineValue(
      "=CELL(\"width\",A1)", at: CellAddress(row: 0, col: 5), sheet: formatted)
    XCTAssertEqual(defaultWidth, .number(8))
    XCTAssertEqual(defaultFlag, [.number(8), .bool(true)])
    let (wide, wideFlag) = engineValue(
      "=CELL(\"width\",D1)", at: CellAddress(row: 2, col: 5), sheet: formatted)
    XCTAssertEqual(wide, .number(20))
    XCTAssertEqual(wideFlag, [.number(20), .bool(false)])
  }

  func testIsFormulaOfARangeSpills() {
    var sheet = Sheet(name: "S")
    sheet.setCell(Cell(raw: "=1+1"), at: CellAddress(row: 0, col: 0))
    sheet.setCell(Cell(raw: "5"), at: CellAddress(row: 1, col: 0))
    sheet.setCell(Cell(raw: "=A1*2"), at: CellAddress(row: 2, col: 0))
    sheet.setCell(Cell(raw: "=ISFORMULA(A1:A3)"), at: CellAddress(row: 0, col: 2))
    let expr = try? FormulaParser.parse("=ISFORMULA(A1:A3)")
    XCTAssertTrue(expr.map(FormulaEvaluator.spills) ?? false)
    let engine = FormulaEngine()
    engine.rebuild(workbook: Workbook(sheets: [sheet]), recalculate: true)
    XCTAssertEqual(
      engine.sheetDisplayValue(at: CellAddress(row: 0, col: 2), sheet: sheet), .bool(true))
    let shown =
      engine.spillArray(at: CellAddress(row: 0, col: 2), sheet: sheet, activeSheet: sheet)?
      .values ?? []
    XCTAssertEqual(shown, [.bool(true), .bool(false), .bool(true)])
  }
}
