import FileFormats
import Foundation
import GridCore
import Rendering
import XCTest

@testable import Model

/// Rows set to repeat on every printed page (P2, 1.10 bug hunt round two).
final class PrintTitleRowsTests: XCTestCase {
  func testRowsAreReadFromTheName() {
    var extras = SheetFileExtras()
    extras.builtInNames["_xlnm.Print_Titles"] = "'Q3, Report'!$A:$B,'Q3, Report'!$3:$4"
    XCTAssertEqual(extras.printTitleRows, 2...3)
    extras.builtInNames = ["_XLNM.PRINT_TITLES": "Sheet1!$1:$1"]
    XCTAssertEqual(extras.printTitleRows, 0...0)
    extras.builtInNames = ["_xlnm.Print_Titles": "Sheet1!$A:$A"]
    XCTAssertNil(extras.printTitleRows)
  }

  func testSettingKeepsColumnsToRepeat() {
    var extras = SheetFileExtras()
    extras.builtInNames["_xlnm.Print_Titles"] = "Sheet1!$A:$A"
    extras.setPrintTitleRows(0...1, sheetName: "Bob's Q3")
    XCTAssertEqual(extras.builtInNames["_xlnm.Print_Titles"], "'Bob''s Q3'!$1:$2,Sheet1!$A:$A")
    XCTAssertEqual(extras.printTitleRows, 0...1)
    extras.setPrintTitleRows(nil, sheetName: "Bob's Q3")
    XCTAssertEqual(extras.builtInNames["_xlnm.Print_Titles"], "Sheet1!$A:$A")
    extras.builtInNames = [:]
    extras.setPrintTitleRows(4...4, sheetName: "S")
    XCTAssertEqual(extras.builtInNames["_xlnm.Print_Titles"], "'S'!$5:$5")
    extras.setPrintTitleRows(nil, sheetName: "S")
    XCTAssertTrue(extras.builtInNames.isEmpty)
  }

  func testSavedAndOpened() throws {
    var sheet = Sheet(name: "Q3 Report")
    sheet.setCell(Cell(raw: "Region"), at: .origin)
    sheet.fileExtras.setPrintTitleRows(0...0, sheetName: sheet.name)
    let data = try XLSXCodec.exportWorkbook(Workbook(sheets: [sheet, Sheet(name: "Other")]))
    let back = try XLSXCodec.importWorkbook(from: data)
    XCTAssertEqual(back.sheets[0].fileExtras.printTitleRows, 0...0)
    XCTAssertNil(back.sheets[1].fileExtras.printTitleRows)
  }

  /// iPad printing: the page formatter does not repeat a table header, so each page's part
  /// starts with the rows to repeat.
  func testPrintedPagesStartWithTheTitles() throws {
    var sheet = Sheet(name: "Long Report")
    sheet.setCell(Cell(raw: "HEADER-REGION"), at: .origin)
    sheet.setCell(Cell(raw: "HEADER-SALES"), at: CellAddress(row: 0, col: 1))
    for row in 1...200 {
      sheet.setCell(Cell(raw: "row \(row)"), at: CellAddress(row: row, col: 0))
      sheet.setCell(Cell(raw: "\(row * 3)"), at: CellAddress(row: row, col: 1))
    }
    let plain = HTMLExporter.export(Workbook(sheets: [sheet]), title: "R", forPrinting: true)
    XCTAssertEqual(plain.components(separatedBy: "HEADER-REGION").count - 1, 1)
    sheet.fileExtras.setPrintTitleRows(0...0, sheetName: sheet.name)
    let html = HTMLExporter.export(Workbook(sheets: [sheet]), title: "R", forPrinting: true)
    let pages = html.components(separatedBy: "<div class=\"page\"></div>")
    XCTAssertGreaterThan(pages.count, 4)
    for page in pages { XCTAssertTrue(page.contains(">HEADER-REGION</td>")) }
    // Every row prints once, in order.
    var last = 0
    for row in 1...200 {
      let at = try XCTUnwrap(html.range(of: ">row \(row)</td>"))
      let offset = html.distance(from: html.startIndex, to: at.lowerBound)
      XCTAssertGreaterThan(offset, last)
      last = offset
    }
    if let out = ProcessInfo.processInfo.environment["SG_PRINT_HTML_OUT"] {
      try html.write(toFile: out, atomically: true, encoding: .utf8)
    }
  }
}
