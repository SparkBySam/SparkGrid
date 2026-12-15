import XCTest

@testable import SparkGridCore

/// General alignment (1.10 bug hunt, Dec 8): the Mac grid drew numbers on the left.
final class GeneralAlignmentTests: XCTestCase {
  private func align(_ value: CellValue, _ format: CellFormat = CellFormat(), text: Bool = false)
    -> CellFormat.HorizontalAlign
  {
    CellFormatRenderer.resolvingGeneralAlignment(format, for: value, keptAsText: text)
      .horizontalAlign
  }

  func testNumbersGoRightErrorsAndBooleansCenterTextStaysLeft() {
    XCTAssertEqual(align(.number(42)), .right)
    XCTAssertEqual(align(.number(46_023)), .right)  // a date is a number
    XCTAssertEqual(align(.error(.divZero)), .center)
    XCTAssertEqual(align(.bool(true)), .center)
    XCTAssertEqual(align(.string("West")), .general)
    XCTAssertEqual(align(.blank), .general)
  }

  func testANumberKeptAsTextStaysLeft() {
    XCTAssertEqual(align(.number(7), text: true), .general)
  }

  func testAChosenAlignmentIsKept() {
    var left = CellFormat()
    left.horizontalAlign = .left
    XCTAssertEqual(align(.number(42), left), .left)
    var center = CellFormat()
    center.horizontalAlign = .center
    XCTAssertEqual(align(.error(.value), center), .center)
  }
}
