import XCTest

@testable import SparkGridCore

final class WorkbookComparisonTests: XCTestCase {
  private func sheet(_ name: String, id: UUID = UUID(), _ cells: [(Int, Int, String)]) -> Sheet {
    var sheet = Sheet(id: id, name: name)
    for (row, col, raw) in cells {
      sheet.setCell(Cell(raw: raw), at: CellAddress(row: row, col: col))
    }
    return sheet
  }

  func testCellsAddedRemovedEditedAndFormatted() {
    let id = UUID()
    var earlier = sheet("Budget", id: id, [(0, 0, "Rent"), (0, 1, "900"), (1, 0, "Food")])
    var later = sheet("Budget", id: id, [(0, 0, "Rent"), (0, 1, "950"), (2, 0, "Gas")])
    earlier.setCell(Cell(raw: "x"), at: CellAddress(row: 3, col: 3))
    var bold = CellFormat()
    bold.bold = true
    later.setCell(Cell(raw: "x", format: bold), at: CellAddress(row: 3, col: 3))

    let result = WorkbookComparison.compare(
      earlier: Workbook(sheets: [earlier]), later: Workbook(sheets: [later]))
    XCTAssertEqual(result.count, 1)
    let changes = result[0]
    XCTAssertEqual(changes.status, .same)
    XCTAssertEqual(changes.changedCellCount, 4)
    XCTAssertEqual(
      changes.cells.map(\.address.a1), ["B1", "A2", "A3", "D4"], "sorted top to bottom")
    XCTAssertEqual(changes.cells.map(\.kind), [.edited, .removed, .added, .formatted])
    XCTAssertEqual(changes.cells[0].before, "900")
    XCTAssertEqual(changes.cells[0].after, "950")
    XCTAssertEqual(changes.summary, "Budget: 4 cells changed")
  }

  func testUnchangedSheetAndEmptyFormatCountAsSame() {
    let id = UUID()
    let earlier = sheet("Data", id: id, [(0, 0, "=SUM(B1:B4)")])
    var later = sheet("Data", id: id, [(0, 0, "=SUM(B1:B4)")])
    // An empty format is no format.
    later.setCell(Cell(raw: "", format: CellFormat()), at: CellAddress(row: 5, col: 5))
    let result = WorkbookComparison.compare(
      earlier: Workbook(sheets: [earlier]), later: Workbook(sheets: [later]))
    XCTAssertTrue(result[0].isUnchanged)
    XCTAssertEqual(result[0].summary, "Data: no changes")
  }

  func testSheetsAddedRemovedAndRenamed() {
    let kept = UUID()
    let earlier = Workbook(sheets: [
      sheet("Old name", id: kept, [(0, 0, "a")]),
      sheet("Gone", [(0, 0, "b"), (1, 0, "c")]),
    ])
    let later = Workbook(sheets: [
      sheet("New name", id: kept, [(0, 0, "a")]),
      sheet("Fresh", [(0, 0, "d")]),
    ])
    let result = WorkbookComparison.compare(earlier: earlier, later: later)
    XCTAssertEqual(result.map(\.name), ["New name", "Fresh", "Gone"])
    XCTAssertEqual(result[0].status, .renamed(from: "Old name"))
    XCTAssertEqual(result.map(\.earlierName), ["Old name", nil, "Gone"])
    XCTAssertEqual(result[0].changedCellCount, 0)
    XCTAssertEqual(result[1].status, .added)
    XCTAssertEqual(result[1].changedCellCount, 1)
    XCTAssertEqual(result[2].status, .removed)
    XCTAssertEqual(result[2].cells.map(\.kind), [.removed, .removed])
    XCTAssertEqual(result[2].summary, "Gone: sheet removed")
  }

  func testExcelSheetsMatchByNameWhenIdsDiffer() {
    // An .xlsx gets new sheet ids each time it opens.
    let earlier = Workbook(sheets: [sheet("Sheet1", [(0, 0, "1")])])
    let later = Workbook(sheets: [sheet("sheet1", [(0, 0, "2")])])
    let result = WorkbookComparison.compare(earlier: earlier, later: later)
    XCTAssertEqual(result.count, 1)
    XCTAssertEqual(result[0].status, .renamed(from: "Sheet1"))
    XCTAssertEqual(result[0].cells.first?.kind, .edited)
  }

  func testLongListsAreCountedButCapped() {
    let id = UUID()
    let rows = WorkbookComparison.maxListedCells + 10
    let later = sheet("Big", id: id, (0..<rows).map { ($0, 0, "\($0)") })
    let result = WorkbookComparison.compare(
      earlier: Workbook(sheets: [sheet("Big", id: id, [])]), later: Workbook(sheets: [later]))
    XCTAssertEqual(result[0].changedCellCount, rows)
    XCTAssertEqual(result[0].cells.count, WorkbookComparison.maxListedCells)
    XCTAssertEqual(result[0].cells.last?.address.row, WorkbookComparison.maxListedCells - 1)
  }
}
