import XCTest

@testable import SparkGridCore

/// Saves said nothing of Spark Grid's default column width (80 points, 11.43 characters), so
/// other apps drew those columns at their own 8.43 and a column set to exactly 11.43 lost its
/// width (1.10 bug hunt round two, X1).
final class DefaultColumnWidthExportTests: XCTestCase {
  func testTheSheetSaysItsDefaultWidth() throws {
    var sheet = Sheet(name: "S")
    sheet.setCell(Cell(raw: "a"), at: .origin)
    sheet.columnWidths[1] = 140
    let data = try XLSXCodec.exportWorkbook(Workbook(sheets: [sheet]))
    let xml = try XCTUnwrap(
      XLSXCodec.zipEntryString(archiveData: data, entryPath: "xl/worksheets/sheet1.xml"))
    let format = try XCTUnwrap(xml.range(of: "<sheetFormatPr "))
    let cols = try XCTUnwrap(xml.range(of: "<cols>"))
    XCTAssertLessThan(format.lowerBound, cols.lowerBound)
    XCTAssertTrue(xml.contains(#"defaultColWidth="11.428"#), xml)
    XCTAssertTrue(xml.contains(#"<col min="2" max="2" width="20.0"#), xml)
    let back = try XLSXCodec.importWorkbook(from: data).activeSheet
    XCTAssertEqual(back.columnWidths, [1: 140])
  }
}
