import GridCore
import Model
import XCTest

@testable import Calc

/// A defined name that is a formula (`=Data!$B$1*2`, an OFFSET and COUNTA range) puts the cells it
/// reads into the dependency graph: editing them recalculates the formulas that use the name
/// (docs/gaps.md item 9).
final class NamedFormulaDependencyTests: XCTestCase {
  private let a1 = CellAddress(row: 0, col: 0)
  private let b1 = CellAddress(row: 0, col: 1)

  private func address(_ row: Int, _ col: Int) -> CellAddress { CellAddress(row: row, col: col) }

  private func names(_ list: [NamedRange]) -> [String: NamedRange] {
    Dictionary(uniqueKeysWithValues: list.map { ($0.name.uppercased(), $0) })
  }

  /// Sets `cells` on sheet `name`, tells the engine, and finishes the other sheets.
  @discardableResult
  private func edit(
    _ cells: [CellAddress: String], on name: String, workbook: inout Workbook,
    engine: FormulaEngine
  ) -> [String: Set<CellAddress>] {
    guard let index = workbook.sheets.firstIndex(where: { $0.name == name }) else { return [:] }
    var sheet = workbook.sheets[index]
    for (address, raw) in cells { sheet.setCell(Cell(raw: raw), at: address) }
    workbook.sheets[index] = sheet
    if workbook.activeSheetIndex != index {
      workbook.activeSheetIndex = index
      engine.activateSheet(workbook)
      // As the grid paints the sheet before anyone types in it.
      for address in sheet.cells.keys { _ = engine.sheetDisplayValue(at: address, sheet: sheet) }
    }
    engine.adoptWorkbook(workbook)
    var changed = engine.cellsDidChange(Array(cells.keys), sheet: sheet)
    for (sheetName, addresses) in engine.finishPendingCrossSheet() {
      changed[sheetName, default: []].formUnion(addresses)
    }
    return changed
  }

  private func value(
    _ address: CellAddress, on name: String, workbook: inout Workbook, engine: FormulaEngine
  ) -> CellValue? {
    guard let index = workbook.sheets.firstIndex(where: { $0.name == name }) else { return nil }
    if workbook.activeSheetIndex != index {
      workbook.activeSheetIndex = index
      engine.activateSheet(workbook)
    }
    return engine.sheetDisplayValue(at: address, sheet: workbook.sheets[index])
  }

  func testNameReadingACellOnTheSameSheet() {
    let data = Sheet(name: "Data", cells: [b1: Cell(raw: "5"), a1: Cell(raw: "=Double+1")])
    var workbook = Workbook(sheets: [data])
    workbook.namedRanges = names([
      NamedRange(formulaName: "Double", refersTo: "=Data!$B$1*2", sheetName: "Data")
    ])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: false)
    XCTAssertEqual(value(a1, on: "Data", workbook: &workbook, engine: engine), .number(11))
    let changed = edit([b1: "6"], on: "Data", workbook: &workbook, engine: engine)
    XCTAssertTrue(changed["Data"]?.contains(a1) == true, "\(changed)")
    XCTAssertEqual(value(a1, on: "Data", workbook: &workbook, engine: engine), .number(13))
  }

  func testNameReadingACellOnAnotherSheet() {
    let data = Sheet(name: "Data", cells: [b1: Cell(raw: "5")])
    let report = Sheet(name: "Report", cells: [a1: Cell(raw: "=Double")])
    var workbook = Workbook(sheets: [data, report])
    workbook.namedRanges = names([
      NamedRange(formulaName: "Double", refersTo: "=Data!$B$1*2", sheetName: "Data")
    ])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: false)
    engine.prepareDependencyGraph()
    XCTAssertEqual(value(a1, on: "Report", workbook: &workbook, engine: engine), .number(10))
    let changed = edit([b1: "7"], on: "Data", workbook: &workbook, engine: engine)
    XCTAssertTrue(changed["Report"]?.contains(a1) == true, "\(changed)")
    XCTAssertEqual(value(a1, on: "Report", workbook: &workbook, engine: engine), .number(14))
  }

  func testOffsetCountaNameGrowsWithItsColumn() {
    let data = Sheet(
      name: "Data",
      cells: [address(0, 0): Cell(raw: "10"), address(1, 0): Cell(raw: "20")])
    let report = Sheet(name: "Report", cells: [a1: Cell(raw: "=SUM(Items)")])
    var workbook = Workbook(sheets: [data, report])
    workbook.namedRanges = names([
      NamedRange(
        formulaName: "Items", refersTo: "=OFFSET(Data!$A$1,0,0,COUNTA(Data!$A:$A),1)",
        sheetName: "Data")
    ])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: false)
    engine.prepareDependencyGraph()
    XCTAssertEqual(value(a1, on: "Report", workbook: &workbook, engine: engine), .number(30))
    edit([address(2, 0): "5"], on: "Data", workbook: &workbook, engine: engine)
    XCTAssertEqual(value(a1, on: "Report", workbook: &workbook, engine: engine), .number(35))
    edit([address(0, 0): "1"], on: "Data", workbook: &workbook, engine: engine)
    XCTAssertEqual(value(a1, on: "Report", workbook: &workbook, engine: engine), .number(26))
  }

  func testNameThatReadsANameThatReadsACell() {
    let data = Sheet(name: "Data", cells: [b1: Cell(raw: "3")])
    let report = Sheet(name: "Report", cells: [a1: Cell(raw: "=Quad")])
    var workbook = Workbook(sheets: [data, report])
    workbook.namedRanges = names([
      NamedRange(formulaName: "Double", refersTo: "=Data!$B$1*2", sheetName: "Data"),
      NamedRange(formulaName: "Quad", refersTo: "=Double*2", sheetName: "Data"),
    ])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: false)
    engine.prepareDependencyGraph()
    XCTAssertEqual(value(a1, on: "Report", workbook: &workbook, engine: engine), .number(12))
    edit([b1: "4"], on: "Data", workbook: &workbook, engine: engine)
    XCTAssertEqual(value(a1, on: "Report", workbook: &workbook, engine: engine), .number(16))
  }

  /// Names that read each other must not loop while their precedents are collected.
  func testNamesThatReadEachOtherDoNotLoop() {
    let data = Sheet(name: "Data", cells: [a1: Cell(raw: "=Ping"), b1: Cell(raw: "1")])
    var workbook = Workbook(sheets: [data])
    workbook.namedRanges = names([
      NamedRange(formulaName: "Ping", refersTo: "=Pong+Data!$B$1", sheetName: "Data"),
      NamedRange(formulaName: "Pong", refersTo: "=Ping+1", sheetName: "Data"),
    ])
    let engine = FormulaEngine()
    engine.rebuild(workbook: workbook, recalculate: false)
    engine.prepareDependencyGraph()
    _ = value(a1, on: "Data", workbook: &workbook, engine: engine)
    edit([b1: "2"], on: "Data", workbook: &workbook, engine: engine)
    if case .number = value(a1, on: "Data", workbook: &workbook, engine: engine) {
      XCTFail("a loop of names has no number")
    }
  }
}
