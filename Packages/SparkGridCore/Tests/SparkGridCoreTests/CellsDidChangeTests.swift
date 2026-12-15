import GridCore
import Model
import XCTest

@testable import Calc

final class CellsDidChangeTests: XCTestCase {
  func testCellsDidChangeReportsDependentsWhoseValueChanged() {
    let a1 = CellAddress(row: 0, col: 0)
    let b1 = CellAddress(row: 0, col: 1)
    let c1 = CellAddress(row: 0, col: 2)
    let sheet = Sheet(
      name: "Data",
      cells: [
        a1: Cell(raw: "5"),
        b1: Cell(raw: "=A1"),
        c1: Cell(raw: "=10"),
      ]
    )
    let workbook = Workbook(sheets: [sheet])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: false)
    _ = engine.sheetDisplayValue(at: b1, sheet: sheet)
    _ = engine.sheetDisplayValue(at: c1, sheet: sheet)
    let builds = engine.dependencyGraphBuildCount

    var edited = sheet
    edited.setCell(Cell(raw: "6"), at: a1)
    var next = workbook
    next.sheets[0] = edited
    engine.adoptWorkbook(next)
    let changed = engine.cellsDidChange([a1], sheet: edited)

    XCTAssertEqual(engine.dependencyGraphBuildCount, builds)
    let addresses = changed["Data"] ?? []
    XCTAssertTrue(addresses.contains(a1))
    XCTAssertTrue(addresses.contains(b1))
    XCTAssertFalse(addresses.contains(c1))
    XCTAssertEqual(engine.sheetDisplayValue(at: b1, sheet: edited), .number(6))
    XCTAssertEqual(engine.sheetDisplayValue(at: c1, sheet: edited), .number(10))
  }

  func testCrossSheetPassReturnsTheCellWhoseValueChanged() {
    let a1 = CellAddress(row: 0, col: 0)
    let data = Sheet(name: "Data", cells: [a1: Cell(raw: "1")])
    let total = Sheet(name: "Total", cells: [a1: Cell(raw: "=Data!A1")])
    var workbook = Workbook(sheets: [data, total])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: false)
    engine.prepareDependencyGraph()
    let builds = engine.dependencyGraphBuildCount

    var edited = data
    edited.setCell(Cell(raw: "2"), at: a1)
    workbook.sheets[0] = edited
    engine.adoptWorkbook(workbook)
    let local = engine.cellsDidChange([a1], sheet: edited)
    let external = engine.finishPendingCrossSheet()

    XCTAssertEqual(engine.dependencyGraphBuildCount, builds)
    XCTAssertTrue(local["Data"]?.contains(a1) == true)
    XCTAssertTrue(external["Total"]?.contains(a1) == true, "\(external)")
  }

  /// A cell's earlier result must not stand in for it in a range read once it changes.
  /// SUM(B1:C1) typed into B1, which had held 0, showed 6, not #CYCLE! (command fuzzer, Dec 14).
  func testRangeOverTheEditedCellFindsTheCycle() {
    let a1 = CellAddress(row: 0, col: 0)
    let b1 = CellAddress(row: 0, col: 1)
    let c1 = CellAddress(row: 0, col: 2)
    var sheet = Sheet(
      name: "Data",
      cells: [a1: Cell(raw: "1"), b1: Cell(raw: "=A1*0"), c1: Cell(raw: "6")]
    )
    var workbook = Workbook(sheets: [sheet])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: true)
    // An edit keeps B1's result (0) for range reads.
    sheet.setCell(Cell(raw: "2"), at: a1)
    workbook.sheets[0] = sheet
    engine.adoptWorkbook(workbook)
    engine.cellsDidChange([a1], sheet: sheet)
    XCTAssertEqual(engine.sheetDisplayValue(at: b1, sheet: sheet), .number(0))

    sheet.setCell(Cell(raw: "=SUM(B1:C1)"), at: b1)
    workbook.sheets[0] = sheet
    engine.adoptWorkbook(workbook)
    engine.cellsDidChange([b1], sheet: sheet)
    XCTAssertEqual(engine.sheetDisplayValue(at: b1, sheet: sheet), .error(.cycle))
  }

  /// A formula typed into a range another formula sums, reading that formula back: a loop
  /// through the range. A1 = SUM(A3:D3) and C3 = A1 showed 0 in both (fuzzer, Dec 14).
  func testFormulaTypedIntoASummedRangeFindsTheCycle() {
    let a1 = CellAddress(row: 0, col: 0)
    let c3 = CellAddress(row: 2, col: 2)
    var sheet = Sheet(name: "Data", cells: [a1: Cell(raw: "=SUM(A3:D3)")])
    var workbook = Workbook(sheets: [sheet])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: true)
    sheet.setCell(Cell(raw: "=A1"), at: c3)
    workbook.sheets[0] = sheet
    engine.adoptWorkbook(workbook)
    engine.cellsDidChange([c3], sheet: sheet)
    engine.finishPendingCrossSheet()
    XCTAssertEqual(engine.sheetDisplayValue(at: a1, sheet: sheet), .error(.cycle))
    XCTAssertEqual(engine.sheetDisplayValue(at: c3, sheet: sheet), .error(.cycle))
  }

  /// A formula replaced by a number: a range over it reads the number, not the old result.
  func testRangeOverAFormulaTurnedNumberReadsTheNumber() {
    let b1 = CellAddress(row: 0, col: 1)
    let c1 = CellAddress(row: 0, col: 2)
    let d1 = CellAddress(row: 0, col: 3)
    var sheet = Sheet(
      name: "Data",
      cells: [b1: Cell(raw: "=5"), c1: Cell(raw: "6"), d1: Cell(raw: "=SUM(B1:C1)")]
    )
    var workbook = Workbook(sheets: [sheet])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: true)
    sheet.setCell(Cell(raw: "7"), at: c1)
    workbook.sheets[0] = sheet
    engine.adoptWorkbook(workbook)
    engine.cellsDidChange([c1], sheet: sheet)
    XCTAssertEqual(engine.sheetDisplayValue(at: d1, sheet: sheet), .number(12))

    sheet.setCell(Cell(raw: "8"), at: b1)
    workbook.sheets[0] = sheet
    engine.adoptWorkbook(workbook)
    engine.cellsDidChange([b1], sheet: sheet)
    XCTAssertEqual(engine.sheetDisplayValue(at: d1, sheet: sheet), .number(15))
  }
}
