import XCTest

@testable import SparkGridCore

final class CellStyleTests: XCTestCase {
  func testEveryStyleIsInOneGroup() {
    let grouped = CellStyle.Group.allCases.flatMap(\.styles)
    XCTAssertEqual(Set(grouped), Set(CellStyle.allCases))
    XCTAssertEqual(grouped.count, CellStyle.allCases.count)
  }

  /// Colors and sizes as Excel 16.115's own styles have them.
  func testLooksMatchExcel() {
    XCTAssertEqual(rgb(CellStyle.good.look.fill), [198, 239, 206])
    XCTAssertEqual(rgb(CellStyle.good.look.text), [0, 97, 0])
    XCTAssertEqual(rgb(CellStyle.bad.look.fill), [255, 199, 206])
    XCTAssertEqual(rgb(CellStyle.neutral.look.text), [156, 87, 0])
    XCTAssertEqual(CellStyle.title.look.size, 18)
    XCTAssertEqual(rgb(CellStyle.title.look.text), [14, 40, 65])
    XCTAssertEqual(CellStyle.heading1.look.size, 15)
    XCTAssertTrue(CellStyle.heading1.look.bold)
    XCTAssertEqual(rgb(CellStyle.input.look.fill), [255, 204, 153])
    XCTAssertEqual(rgb(CellStyle.calculation.look.text), [250, 125, 0])
    XCTAssertTrue(CellStyle.explanatoryText.look.italic)
    XCTAssertEqual(CellStyle.total.look.borders.bottom?.style, .double)
  }

  func testApplyKeepsNumberFormatAlignmentAndProtection() {
    var format = CellFormat(
      bold: true, underline: true, horizontalAlign: .right, fillColor: nil, numberFormat: .currency,
      fontFamily: "Georgia")
    format.locked = false
    CellStyle.good.apply(to: &format)
    XCTAssertFalse(format.bold)
    XCTAssertFalse(format.underline)
    XCTAssertEqual(format.horizontalAlign, .right)
    XCTAssertEqual(format.numberFormat, .currency)
    XCTAssertEqual(format.fontFamily, "Georgia")
    XCTAssertFalse(format.locked)
    XCTAssertEqual(rgb(format.fillColor), [198, 239, 206])
    CellStyle.normal.apply(to: &format)
    XCTAssertNil(format.fillColor)
    XCTAssertNil(format.textColor)
    XCTAssertEqual(format.numberFormat, .currency)
  }

  /// Every style survives an .xlsx save and open. Set SPARK_GRID_STYLE_SAMPLE to a path to keep
  /// the file, to open in another app.
  func testStylesRoundTripThroughXLSX() throws {
    var sheet = Sheet(name: "Styles")
    for (row, style) in CellStyle.allCases.enumerated() {
      var format = CellFormat()
      style.apply(to: &format)
      sheet.setCell(Cell(raw: style.title, format: format), at: CellAddress(row: row, col: 1))
    }
    let data = try XLSXCodec.exportWorkbook(Workbook(sheets: [sheet]))
    if let path = ProcessInfo.processInfo.environment["SPARK_GRID_STYLE_SAMPLE"] {
      try data.write(to: URL(fileURLWithPath: path))
    }
    let back = try XLSXCodec.importWorkbook(from: data).activeSheet
    for (row, style) in CellStyle.allCases.enumerated() {
      let format = back.cell(at: CellAddress(row: row, col: 1)).format ?? CellFormat()
      XCTAssertEqual(format.bold, style.look.bold, style.title)
      XCTAssertEqual(format.italic, style.look.italic, style.title)
      XCTAssertEqual(rgb(format.fillColor), rgb(style.look.fill), style.title)
      XCTAssertEqual(rgb(format.textColor), rgb(style.look.text), style.title)
      XCTAssertEqual(format.borders.bottom?.style, style.look.borders.bottom?.style, style.title)
      XCTAssertEqual(
        rgb(format.borders.bottom?.color), rgb(style.look.borders.bottom?.color), style.title)
      XCTAssertEqual(format.fontSize ?? 12, style.look.size ?? 12, style.title)
    }
  }

  private func rgb(_ color: CodableColor?) -> [Int]? {
    color.map {
      [
        Int(($0.red * 255).rounded()), Int(($0.green * 255).rounded()),
        Int(($0.blue * 255).rounded()),
      ]
    }
  }
}
