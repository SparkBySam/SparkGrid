import GridCore
import Model
import NumberFormat
import Rendering
import XCTest

/// Copy put only tab-separated text on the clipboard, so Mail, Notes, Pages and Keynote pasted
/// text rather than a table (1.10 bug hunt round two, P1).
final class ClipboardTableTests: XCTestCase {
  private func workbook() -> Workbook {
    var sheet = Sheet(name: "Q3")
    sheet.setCell(Cell(raw: "Region"), at: CellAddress(row: 0, col: 0))
    var bold = CellFormat()
    bold.bold = true
    var header = Cell(raw: "Sales <net>")
    header.format = bold
    sheet.setCell(header, at: CellAddress(row: 0, col: 1))
    sheet.setCell(Cell(raw: "West"), at: CellAddress(row: 1, col: 0))
    var money = Cell(raw: "1234.5")
    var currency = CellFormat()
    currency.numberFormat = .currency
    currency.decimalPlaces = 2
    money.format = currency
    sheet.setCell(money, at: CellAddress(row: 1, col: 1))
    sheet.setCell(Cell(raw: "East"), at: CellAddress(row: 2, col: 0))
    var total = Cell(raw: "=B2*2")
    total.importedFormulaResult = "1"  // stale: the app's value wins
    sheet.setCell(total, at: CellAddress(row: 2, col: 1))
    return Workbook(sheets: [sheet])
  }

  func testATableOfWhatTheCellsShow() throws {
    let range = CellRange(start: .origin, end: CellAddress(row: 2, col: 1))
    let html = try XCTUnwrap(
      HTMLExporter.clipboardTable(
        workbook(), sheet: 0, range: range,
        results: [CellAddress(row: 2, col: 1): .number(2469)]))
    XCTAssertTrue(html.hasPrefix("<html>"))
    XCTAssertTrue(html.contains("border-collapse:collapse"))
    XCTAssertEqual(html.components(separatedBy: "<tr>").count - 1, 3)
    XCTAssertTrue(html.contains("Sales &lt;net&gt;</td>"), html)
    XCTAssertTrue(html.contains("font-weight:bold"))
    XCTAssertTrue(html.contains(">$1,234.50</td>"), html)
    XCTAssertTrue(html.contains(">2469</td>"), html)
    XCTAssertFalse(html.contains("=B2"))
  }

  func testHiddenRowsAndFilteredRowsAreLeftOut() throws {
    let range = CellRange(start: .origin, end: CellAddress(row: 2, col: 1))
    let html = try XCTUnwrap(
      HTMLExporter.clipboardTable(
        workbook(), sheet: 0, range: range, results: [:], skippingRow: { $0 == 1 }))
    XCTAssertFalse(html.contains("West"))
    XCTAssertTrue(html.contains("East"))
  }

  func testAHugeCopyGivesNoTable() {
    let range = CellRange(start: .origin, end: CellAddress(row: 20_000, col: 1))
    XCTAssertNil(HTMLExporter.clipboardTable(workbook(), sheet: 0, range: range, results: [:]))
  }
}
