import XCTest

@testable import SparkGridCore

/// The Currency format with no format code (the toolbar's $ button), 1.10 bug hunt (Dec 8):
/// it showed `$1250.00` and `$-75.25`.
final class CurrencyDisplayTests: XCTestCase {
  private func shown(_ number: Double, places: Int? = nil) -> String {
    var format = CellFormat()
    format.numberFormat = .currency
    format.decimalPlaces = places
    return CellFormatRenderer.displayText(for: .number(number), format: format, fallbackRaw: "")
  }

  func testThousandsAreGroupedAndTheSignComesFirst() {
    XCTAssertEqual(shown(1250), "$1,250.00")
    XCTAssertEqual(shown(1_234_567.5), "$1,234,567.50")
    XCTAssertEqual(shown(999.999), "$1,000.00")
    XCTAssertEqual(shown(-75.25), "-$75.25")
    XCTAssertEqual(shown(-1250), "-$1,250.00")
    XCTAssertEqual(shown(12, places: 0), "$12")
  }

  func testANegativeThatRoundsToZeroHasNoSign() {
    XCTAssertEqual(shown(-0.001), "$0.00")
  }

  func testTypedTextIsShownTheSameWay() {
    var format = CellFormat()
    format.numberFormat = .currency
    XCTAssertEqual(CellFormatRenderer.displayText(raw: "1250", format: format), "$1,250.00")
  }
}
