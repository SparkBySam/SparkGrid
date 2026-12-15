import FileFormats
import GridCore
import Model
import XCTest

/// A file's own `<dxf>` formats survive a save at the same numbers. Tables and pivot tables kept
/// from the file point at them (`dataDxfId="42"`); a save that wrote `<dxfs count="0"/>` left
/// those pointing at nothing, and Excel could not open the file (tester report, Dec 10).
final class KeptDifferentialFormatTests: XCTestCase {
  private let kept = [
    #"<dxf><font><b/></font></dxf>"#,
    #"<dxf><numFmt numFmtId="19" formatCode="d/m/yyyy"/></dxf>"#,
    "<dxf/>",
  ]

  func testElementsAreReadInOrder() {
    let styles = """
      <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\
      <dxfs count="3">\(kept.joined())</dxfs><tableStyles count="0"/></styleSheet>
      """
    XCTAssertEqual(XLSXCodec.differentialFormatElements(in: styles), kept)
  }

  /// A file that writes its styles with a prefix (`<x:dxf>`) has them kept without it: saved
  /// under Spark Grid's default namespace, the prefix was undeclared and the file needed repair.
  func testPrefixedElementsAreKeptWithoutThePrefix() {
    let styles = """
      <x:styleSheet xmlns:x="http://schemas.openxmlformats.org/spreadsheetml/2006/main">      <x:dxfs count="2"><x:dxf><x:font><x:b/><x:color rgb="FF9C0006"/></x:font></x:dxf><x:dxf/></x:dxfs>      </x:styleSheet>
      """
    XCTAssertEqual(
      XLSXCodec.differentialFormatElements(in: styles),
      [#"<dxf><font><b/><color rgb="FF9C0006"/></font></dxf>"#, "<dxf/>"])
  }

  func testSaveWritesTheFileFormatsFirstAndHighlightsAfter() throws {
    var sheet = Sheet(name: "Data")
    sheet.setCell(Cell(raw: "12"), at: CellAddress(row: 0, col: 0))
    let a1 = CellRange(start: CellAddress(row: 0, col: 0), end: CellAddress(row: 0, col: 0))
    sheet.conditionalFormats = [
      ConditionalFormatRule(range: a1, predicate: .greaterThan(10), style: .redFill)
    ]
    var workbook = Workbook(sheets: [sheet])
    workbook.xlsxDifferentialFormatsXML = kept
    let data = try XLSXCodec.exportWorkbook(workbook)
    let styles = XLSXCodec.zipEntryString(archiveData: data, entryPath: "xl/styles.xml") ?? ""
    XCTAssertTrue(styles.contains(#"<dxfs count="4">"# + kept.joined()), styles)
    let sheetXML =
      XLSXCodec.zipEntryString(archiveData: data, entryPath: "xl/worksheets/sheet1.xml") ?? ""
    XCTAssertTrue(sheetXML.contains(#"dxfId="3""#), "the highlight comes after the kept formats")

    let reopened = try XLSXCodec.importWorkbook(from: data)
    XCTAssertEqual(Array(reopened.xlsxDifferentialFormatsXML.prefix(3)), kept)
    XCTAssertEqual(reopened.sheets[0].conditionalFormats.first?.style, .redFill)
  }
}

extension KeptDifferentialFormatTests {
  /// Saving again does not add the highlight's format a second time.
  func testResaveDoesNotGrowTheList() throws {
    var sheet = Sheet(name: "Data")
    sheet.setCell(Cell(raw: "12"), at: CellAddress(row: 0, col: 0))
    let a1 = CellRange(start: CellAddress(row: 0, col: 0), end: CellAddress(row: 0, col: 0))
    sheet.conditionalFormats = [
      ConditionalFormatRule(range: a1, predicate: .greaterThan(10), style: .redFill)
    ]
    var workbook = Workbook(sheets: [sheet])
    workbook.xlsxDifferentialFormatsXML = kept
    var data = try XLSXCodec.exportWorkbook(workbook)
    for _ in 0..<3 {
      data = try XLSXCodec.exportWorkbook(XLSXCodec.importWorkbook(from: data))
    }
    let styles = XLSXCodec.zipEntryString(archiveData: data, entryPath: "xl/styles.xml") ?? ""
    XCTAssertTrue(styles.contains(#"<dxfs count="4">"#), styles)
    let reopened = try XLSXCodec.importWorkbook(from: data)
    XCTAssertEqual(reopened.sheets[0].conditionalFormats.first?.style, .redFill)
  }
}
