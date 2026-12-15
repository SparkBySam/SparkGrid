import XCTest

@testable import SparkGridCore

/// Excel writes a language tag with no symbol on many date formats: `[$-409]m/d/yyyy`, and
/// `[$-F800]` on the long system date. The code showed in front of the date (`40912/11/2026`)
/// and the cell counted as money. A tag with a symbol, `[$€-40C]`, is still currency.
final class LocaleTagDateFormatTests: XCTestCase {
  private let serial = "46367.6041666667"  // Dec 11 2026, 2:30 PM

  private func shown(_ code: String) -> String {
    var format = CellFormat()
    format.formatCode = code
    format.numberFormat = ExcelFormatCode.numberFormatKind(for: code)
    return CellFormatRenderer.displayText(raw: serial, format: format)
  }

  func testLanguageTagsShowJustTheDate() {
    XCTAssertEqual(shown("[$-409]m/d/yyyy"), "12/11/2026")
    XCTAssertEqual(shown("[$-409]mmmm d, yyyy;@"), "December 11, 2026")
    XCTAssertEqual(shown("[$-F800]dddd, mmmm dd, yyyy"), "Friday, December 11, 2026")
    XCTAssertEqual(shown("[$-en-US]d-mmm-yy"), "11-Dec-26")
    XCTAssertEqual(shown("[$-x-sysdate]dddd, mmmm dd, yyyy"), "Friday, December 11, 2026")
    XCTAssertEqual(shown("[$-F400]h:mm:ss AM/PM"), "2:30:00 PM")
  }

  func testLanguageTagsAreDatesNotMoney() {
    XCTAssertEqual(ExcelFormatCode.numberFormatKind(for: "[$-409]m/d/yyyy"), .date)
    XCTAssertEqual(ExcelFormatCode.numberFormatKind(for: "[$-F800]dddd, mmmm dd, yyyy"), .date)
    XCTAssertEqual(ExcelFormatCode.numberFormatKind(for: "[$-F400]h:mm:ss AM/PM"), .time)
    XCTAssertNil(CurrencyChoice.detect(in: "[$-409]m/d/yyyy"))
  }

  func testATagWithASymbolIsStillCurrency() {
    XCTAssertEqual(ExcelFormatCode.numberFormatKind(for: "[$€-40C]#,##0.00"), .currency)
    XCTAssertEqual(ExcelFormatCode.numberFormatKind(for: "[$CHF] #,##0.00"), .currency)
    XCTAssertEqual(CurrencyChoice.detect(in: "#,##0.00 [$€-40C]")?.symbol, "€")
    XCTAssertEqual(ExcelFormatCode.localeTagSymbol("$-409"), "")
    XCTAssertEqual(ExcelFormatCode.localeTagSymbol("$€-40C"), "€")
    XCTAssertEqual(ExcelFormatCode.localeTagSymbol("$CHF"), "CHF")
  }
}
