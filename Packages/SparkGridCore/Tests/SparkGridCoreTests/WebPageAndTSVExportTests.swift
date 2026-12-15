import GridCore
import Model
import NumberFormat
import XCTest

@testable import FileFormats
@testable import Rendering

/// Save As › Tab-Separated Text and Web Page (1.7).
@MainActor
final class WebPageAndTSVExportTests: XCTestCase {
  func testTabSeparatedTextQuotesOnlyWhenNeeded() {
    let sheet = Sheet(
      name: "S",
      cells: [
        CellAddress(row: 0, col: 0): Cell(raw: "Name"),
        CellAddress(row: 0, col: 1): Cell(raw: "=SUM(B2:B3)"),
        CellAddress(row: 1, col: 0): Cell(raw: "a\tb"),
        CellAddress(row: 1, col: 1): Cell(raw: "say \"hi\""),
        CellAddress(row: 2, col: 1): Cell(raw: "3"),
      ])
    XCTAssertEqual(
      CSVCodec.exportTSV(from: sheet),
      "Name\t=SUM(B2:B3)\n\"a\tb\"\t\"say \"\"hi\"\"\"\n\t3")
  }

  func testWebPageShowsWhatCellsShow() {
    var bold = CellFormat()
    bold.bold = true
    var money = CellFormat()
    money.numberFormat = .currency
    let total = Cell(
      raw: "=B2*2", format: money, importedFormulaResult: "2468", importedFormulaValueType: .number)
    let sheet = Sheet(
      name: "Sales & More",
      cells: [
        CellAddress(row: 0, col: 0): Cell(raw: "<Title>", format: bold),
        CellAddress(row: 1, col: 1): Cell(raw: "1234"),
        CellAddress(row: 1, col: 2): total,
      ],
      mergedRanges: [
        CellRange(start: CellAddress(row: 0, col: 0), end: CellAddress(row: 0, col: 2))
      ])
    var hidden = Sheet(name: "Secret", cells: [CellAddress(row: 0, col: 0): Cell(raw: "x")])
    hidden.fileExtras.visibility = .hidden
    let html = HTMLExporter.export(Workbook(sheets: [sheet, hidden]), title: "Book")
    XCTAssertTrue(html.contains("<title>Book</title>"))
    XCTAssertTrue(html.contains("&lt;Title&gt;"))
    XCTAssertTrue(html.contains("colspan=\"3\""))
    XCTAssertTrue(html.contains("font-weight:bold"))
    XCTAssertTrue(html.contains("$2,468.00"), html)
    XCTAssertFalse(html.contains("=B2*2"))
    XCTAssertFalse(html.contains("Secret"))
  }

  /// iPad's Print and PDF (Nov 25): the print area only, a new page at each manual break.
  func testPrintingKeepsToPrintAreaAndBreaks() {
    var cells: [CellAddress: Cell] = [:]
    for row in 0..<6 {
      for col in 0..<4 { cells[CellAddress(row: row, col: col)] = Cell(raw: "r\(row)c\(col)") }
    }
    var sheet = Sheet(name: "S", cells: cells)
    sheet.fileExtras.printArea = CellRange(
      start: CellAddress(row: 1, col: 0), end: CellAddress(row: 4, col: 2))
    sheet.fileExtras.rowBreaks = [3]
    sheet.fileExtras.columnBreaks = [2, 9]
    let pages = HTMLExporter.printPages(sheet)
    XCTAssertEqual(pages.map(\.rows), [1...2, 3...4, 1...2, 3...4])
    XCTAssertEqual(pages.map(\.columns), [0...1, 0...1, 2...2, 2...2])

    let html = HTMLExporter.export(Workbook(sheets: [sheet]), title: "P", forPrinting: true)
    XCTAssertEqual(html.components(separatedBy: "<div class=\"page\">").count - 1, 3)
    XCTAssertTrue(html.contains("r1c0") && html.contains("r4c2"))
    XCTAssertFalse(html.contains("r0c0"), "outside the print area")
    XCTAssertFalse(html.contains("r5c0"))
    XCTAssertFalse(html.contains("c3"))
    // Down, then across: the second page holds rows 4–5 of columns A–B.
    let second = html.components(separatedBy: "<div class=\"page\">")[1]
    XCTAssertTrue(second.contains("r3c1") && !second.contains("r3c2"))

    let plain = HTMLExporter.export(Workbook(sheets: [sheet]), title: "P")
    XCTAssertTrue(plain.contains("r0c0") && plain.contains("r5c3"))
    XCTAssertFalse(plain.contains("<div class=\"page\">"))
  }
}
