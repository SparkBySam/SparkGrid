import Foundation
import GridCore
import Model
import XCTest

@testable import FileFormats

/// Invoices and dashboards saved with gridlines off showed them in Spark Grid, and a save turned
/// them back on everywhere (1.10 bug hunt round two, X2).
final class HiddenGridlinesTests: XCTestCase {
  private func parts(_ data: Data) throws -> [String: Data] {
    let package = try ZipPackage(archiveData: data)
    var files: [String: Data] = [:]
    for path in package.entryPaths { files[path] = package.data(for: path) }
    return files
  }

  private func sheetXML(_ data: Data) throws -> String {
    try XCTUnwrap(
      XLSXCodec.zipEntryString(archiveData: data, entryPath: "xl/worksheets/sheet1.xml"))
  }

  func testTheSettingIsSavedAndOpened() throws {
    for frozen in [0, 2] {
      var sheet = Sheet(name: "Invoice", frozenRows: frozen)
      sheet.setCell(Cell(raw: "Total"), at: .origin)
      sheet.fileExtras.hidesGridlines = true
      let data = try XLSXCodec.exportWorkbook(Workbook(sheets: [sheet]))
      XCTAssertTrue(try sheetXML(data).contains(#"<sheetView showGridLines="0""#))
      let back = try XLSXCodec.importWorkbook(from: data).sheets[0]
      XCTAssertTrue(back.fileExtras.hidesGridlines)
      XCTAssertEqual(back.frozenRows, frozen)
    }
  }

  func testASheetWithGridlinesSaysNothing() throws {
    var sheet = Sheet(name: "S")
    sheet.setCell(Cell(raw: "a"), at: .origin)
    let data = try XLSXCodec.exportWorkbook(Workbook(sheets: [sheet]))
    XCTAssertFalse(try sheetXML(data).contains("showGridLines"))
    XCTAssertFalse(try XLSXCodec.importWorkbook(from: data).sheets[0].fileExtras.hidesGridlines)
  }

  func testAnotherAppsSpellingIsRead() throws {
    var sheet = Sheet(name: "S")
    sheet.setCell(Cell(raw: "a"), at: .origin)
    sheet.fileExtras.hidesGridlines = true
    var files = try parts(try XLSXCodec.exportWorkbook(Workbook(sheets: [sheet])))
    let path = "xl/worksheets/sheet1.xml"
    let xml = String(decoding: try XCTUnwrap(files[path]), as: UTF8.self)
      .replacingOccurrences(
        of: #"<sheetView showGridLines="0" workbookViewId="0"/>"#,
        with: #"<sheetView tabSelected="1" showGridLines="false" workbookViewId="0"></sheetView>"#)
    XCTAssertTrue(xml.contains(#"showGridLines="false""#))
    files[path] = Data(xml.utf8)
    let data = try XCTUnwrap(XLSXCodec.zipArchive(files: files))
    XCTAssertTrue(try XLSXCodec.importWorkbook(from: data).sheets[0].fileExtras.hidesGridlines)
  }
}
