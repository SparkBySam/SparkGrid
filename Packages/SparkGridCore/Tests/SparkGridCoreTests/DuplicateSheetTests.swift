import XCTest

@testable import SparkGridCore

/// Sheet › Duplicate Sheet (Sam, Dec 4: the Sheet menu gets real sheet commands).
@MainActor
final class DuplicateSheetTests: XCTestCase {
  private func workbook() -> Workbook {
    var sales = Sheet(name: "Sales")
    var bold = Cell(raw: "Region")
    bold.format = CellFormat(bold: true)
    sales.setCell(bold, at: CellAddress(row: 0, col: 0))
    sales.setCell(Cell(raw: "5"), at: CellAddress(row: 1, col: 0))
    sales.setCell(Cell(raw: "=A2*2"), at: CellAddress(row: 1, col: 1))
    sales.columnWidths[0] = 140
    sales.frozenRows = 1
    sales.mergedRanges = [
      CellRange(start: CellAddress(row: 3, col: 0), end: CellAddress(row: 3, col: 2))
    ]
    sales.fileExtras.comments = [
      CellComment(address: CellAddress(row: 0, col: 0), author: "Sam", text: "Check")
    ]
    sales.fileExtras.tables = [
      SheetTable(
        range: CellRange(start: .origin, end: CellAddress(row: 1, col: 1)),
        xml: "<table name=\"Table1\"/>")
    ]
    sales.fileExtras.rangeLocks = [
      RangeLock(name: "Totals", ranges: [CellRange(start: .origin, end: .origin)])
    ]
    var workbook = Workbook()
    workbook.sheets = [sales, Sheet(name: "Notes")]
    workbook.activeSheetIndex = 1
    return workbook
  }

  func testCopyGoesJustAfterTheSheetWithItsCellsAndLayout() {
    var workbook = workbook()
    let session = WorkbookSession()
    let outcome = session.apply(id: "sheet.duplicate", arguments: ["sheet": "Sales"], to: &workbook)
    XCTAssertTrue(outcome.ok, outcome.message)
    XCTAssertEqual(workbook.sheets.map(\.name), ["Sales", "Sales (2)", "Notes"])
    XCTAssertEqual(session.lastChange.sheetName, "Sales (2)")
    // Notes was showing and moved one place along; it still shows.
    XCTAssertEqual(workbook.activeSheet.name, "Notes")

    let original = workbook.sheets[0]
    let copy = workbook.sheets[1]
    XCTAssertNotEqual(copy.id, original.id)
    XCTAssertEqual(copy.cells, original.cells)
    XCTAssertEqual(copy.cell(at: CellAddress(row: 1, col: 1)).raw, "=A2*2")
    XCTAssertEqual(copy.columnWidths[0], 140)
    XCTAssertEqual(copy.frozenRows, 1)
    XCTAssertEqual(copy.mergedRanges, original.mergedRanges)
    XCTAssertEqual(copy.fileExtras.comments, original.fileExtras.comments)
    // A table's name is workbook-wide, so the table stays on the original.
    XCTAssertTrue(copy.fileExtras.tables.isEmpty)
    XCTAssertEqual(original.fileExtras.tables.count, 1)
    XCTAssertEqual(copy.fileExtras.rangeLocks.count, 1)
    XCTAssertNotEqual(
      copy.fileExtras.rangeLocks.first?.id, original.fileExtras.rangeLocks.first?.id)
  }

  func testCopiesAreNumberedAndAGivenNameIsKept() {
    var workbook = workbook()
    let session = WorkbookSession()
    _ = session.apply(id: "sheet.duplicate", arguments: ["sheet": "Sales"], to: &workbook)
    _ = session.apply(id: "sheet.duplicate", arguments: ["sheet": "Sales"], to: &workbook)
    XCTAssertEqual(workbook.sheets.map(\.name), ["Sales", "Sales (3)", "Sales (2)", "Notes"])
    _ = session.apply(
      id: "sheet.duplicate", arguments: ["sheet": "Notes", "name": "Notes copy"], to: &workbook)
    XCTAssertEqual(workbook.sheets.last?.name, "Notes copy")
  }

  func testLongNameStaysWithinThirtyOneCharacters() {
    var workbook = Workbook()
    workbook.sheets = [Sheet(name: String(repeating: "Q", count: 31))]
    let session = WorkbookSession()
    let outcome = session.apply(id: "sheet.duplicate", arguments: [:], to: &workbook)
    XCTAssertTrue(outcome.ok)
    XCTAssertEqual(workbook.sheets.count, 2)
    XCTAssertEqual(workbook.sheets[1].name.count, 31)
    XCTAssertTrue(workbook.sheets[1].name.hasSuffix(" (2)"))
  }

  func testMissingSheetChangesNothing() {
    var workbook = workbook()
    let before = workbook
    let session = WorkbookSession()
    let outcome = session.apply(id: "sheet.duplicate", arguments: ["sheet": "Nope"], to: &workbook)
    XCTAssertFalse(outcome.ok)
    XCTAssertEqual(workbook, before)
  }
}
