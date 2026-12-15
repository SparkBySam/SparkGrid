import XCTest

@testable import SparkGridCore

/// Currencies other than dollars, and numbers shown and typed with a region's marks
/// (`1 234,50 €` on a French Mac), asked for by a customer in France (Dec 9).
final class RegionalNumberTests: XCTestCase {
  private let french = NumberMarks(decimal: ",", grouping: "\u{202F}")

  override func tearDown() {
    NumberMarks.display = .standard
    super.tearDown()
  }

  // MARK: Marks

  func testMarksComeFromTheRegion() {
    XCTAssertEqual(NumberMarks(locale: Locale(identifier: "en_US")), .standard)
    let fr = NumberMarks(locale: Locale(identifier: "fr_FR"))
    XCTAssertEqual(fr.decimal, ",")
    XCTAssertFalse(fr.grouping.isEmpty)
    XCTAssertEqual(
      NumberMarks(locale: Locale(identifier: "de_DE")), NumberMarks(decimal: ",", grouping: "."))
  }

  func testFormatCodesRenderWithTheMarksGiven() {
    let code = "#,##0.00"
    XCTAssertEqual(
      ExcelFormatCode.render(1234.5, code: code, fractionDigits: nil, marks: french),
      .text("1\u{202F}234,50"))
    XCTAssertEqual(
      ExcelFormatCode.render(1234.5, code: code, fractionDigits: nil), .text("1,234.50"))
    XCTAssertEqual(
      ExcelFormatCode.render(1234567.891, code: "0.0", fractionDigits: nil, marks: french),
      .text("1234567,9"))
    XCTAssertEqual(
      ExcelFormatCode.render(0.5, code: "0.0%", fractionDigits: nil, marks: french),
      .text("50,0%"))
    XCTAssertEqual(
      ExcelFormatCode.render(12345, code: "0.00E+00", fractionDigits: nil, marks: french),
      .text("1,23E+04"))
    // A literal point in quotes stays a point.
    XCTAssertEqual(
      ExcelFormatCode.render(5, code: "0\" pt.\"", fractionDigits: nil, marks: french),
      .text("5 pt."))
  }

  func testTheGridShowsNumbersWithTheDisplayMarks() {
    NumberMarks.display = french
    XCTAssertEqual(
      CellFormatRenderer.displayText(for: .number(1234.5), format: nil, fallbackRaw: "1234.5"),
      "1234,5")
    var money = CellFormat(numberFormat: .currency)
    XCTAssertEqual(
      CellFormatRenderer.displayText(for: .number(1250), format: money, fallbackRaw: ""),
      "$1\u{202F}250,00")
    money.formatCode = CurrencyChoice(symbol: "€", after: true).wrap("#,##0.00")
    XCTAssertEqual(
      CellFormatRenderer.displayText(for: .number(-1234.5), format: money, fallbackRaw: ""),
      "-1\u{202F}234,50 €")
    // Text that looks like a number is left alone.
    XCTAssertEqual(
      CellFormatRenderer.displayText(for: .string("1.5"), format: nil, fallbackRaw: "1.5"), "1.5")
  }

  @MainActor
  func testTEXTKeepsStandardMarks() throws {
    NumberMarks.display = french
    let session = WorkbookSession()
    _ = session.run(
      id: "cell.set", arguments: ["address": "A1", "raw": "=TEXT(1234.5,\"#,##0.00\")"])
    let sheet = session.workbook.activeSheet
    let engine = FormulaEngine()
    engine.rebuild(sheet: sheet, recalculate: true)
    XCTAssertEqual(
      engine.sheetDisplayValue(at: CellAddress(row: 0, col: 0), sheet: sheet), .string("1,234.50"))
  }

  // MARK: Typing

  /// Column filters compare what the grid shows, which on a French Mac is `12,5`: it read as
  /// 125, so "greater than 100" kept it (Dec 14).
  func testFiltersReadNumbersInRegionalMarks() {
    XCTAssertEqual(ColumnFilterRules.number("12,5", marks: french), 12.5)
    XCTAssertEqual(ColumnFilterRules.number("1\u{202F}250,50\u{00A0}€", marks: french), 1250.5)
    XCTAssertEqual(ColumnFilterRules.number("-3,25", marks: french), -3.25)
    XCTAssertEqual(ColumnFilterRules.number("12,5\u{00A0}%", marks: french), 12.5)
    XCTAssertEqual(ColumnFilterRules.number("12,5", marks: .standard), 125)
    XCTAssertEqual(ColumnFilterRules.number("$1,250.50", marks: .standard), 1250.5)
    XCTAssertEqual(ColumnFilterRules.number("€1,250.50", marks: .standard), 1250.5)
    XCTAssertEqual(ColumnFilterRules.number("(£300)", marks: .standard), -300)
    XCTAssertNil(ColumnFilterRules.number("12 apples", marks: .standard))
  }

  func testTypedNumbersInRegionalMarksAreStandardized() {
    XCTAssertEqual(french.standardizedEntry("1234,5"), "1234.5")
    XCTAssertEqual(french.standardizedEntry("1 234,50"), "1,234.50")
    XCTAssertEqual(french.standardizedEntry("1\u{202F}234,50 €"), "1,234.50 €")
    XCTAssertEqual(french.standardizedEntry("-3,25"), "-3.25")
    XCTAssertEqual(french.standardizedEntry("12,5 %"), "12.5%")
    XCTAssertEqual(french.standardizedEntry("€12,50"), "€12.50")
    XCTAssertEqual(french.standardizedEntry("(5,5)"), "(5.5)")
    // Not numbers in French marks: left as typed.
    for text in [
      "=SUM(A1,B1)", "hello, world", "1,2,3", "12 34,5", "1/5/2026", "10:30", "'1,5", "1,23 4",
    ] {
      XCTAssertEqual(french.standardizedEntry(text), text, text)
    }
    XCTAssertEqual(NumberMarks.standard.standardizedEntry("1 234,5"), "1 234,5")
  }

  @MainActor
  func testTypedMoneyWithAnySymbolBecomesCurrency() throws {
    let session = WorkbookSession()
    for (address, raw) in [("A1", "€12.50"), ("A2", "12.50 €"), ("A3", "1,234€"), ("A4", "-£5")] {
      _ = session.run(id: "cell.set", arguments: ["address": address, "raw": raw])
    }
    let sheet = session.workbook.activeSheet
    func cell(_ row: Int) -> Cell { sheet.cell(at: CellAddress(row: row, col: 0)) }
    XCTAssertEqual(cell(0).raw, "12.5")
    XCTAssertEqual(cell(0).format?.numberFormat, .currency)
    XCTAssertEqual(cell(0).format?.formatCode, "\"€\"#,##0.00")
    XCTAssertEqual(cell(1).raw, "12.5")
    XCTAssertEqual(cell(1).format?.formatCode, "#,##0.00 \"€\"")
    XCTAssertEqual(cell(2).raw, "1234")
    XCTAssertEqual(cell(2).format?.formatCode, "#,##0 \"€\"")
    XCTAssertEqual(cell(3).raw, "-5")
    XCTAssertEqual(cell(3).format?.formatCode, "\"£\"#,##0")
  }

  func testEditingShowsAndReadsRegionalMarks() {
    NumberMarks.display = french
    var cell = Cell(raw: "1234.5")
    XCTAssertEqual(cell.shownEditableText, "1234,5")
    XCTAssertEqual(cell.editableText, "1234.5")
    cell.format = CellFormat(numberFormat: .percent)
    cell.raw = "0.125"
    XCTAssertEqual(cell.shownEditableText, "12,5%")
    XCTAssertEqual(Cell(raw: "=A1*1.5").shownEditableText, "=A1*1.5")
  }

  // MARK: Currency choice

  func testCurrencyChoiceWritesAndReadsCodes() {
    let euroAfter = CurrencyChoice(symbol: "€", after: true)
    XCTAssertEqual(euroAfter.wrap("#,##0.00"), "#,##0.00 \"€\"")
    XCTAssertEqual(CurrencyChoice(symbol: "€", after: false).wrap("#,##0.00"), "\"€\"#,##0.00")
    XCTAssertEqual(CurrencyChoice(symbol: "CHF", after: false).wrap("0.00"), "\"CHF\" 0.00")
    XCTAssertEqual(CurrencyChoice.dollar.wrap("#,##0"), "$#,##0")
    XCTAssertEqual(CurrencyChoice.detect(in: "#,##0.00 \"€\""), euroAfter)
    XCTAssertEqual(CurrencyChoice.detect(in: "#,##0.00\\ [$€-40C]"), euroAfter)
    XCTAssertEqual(CurrencyChoice.detect(in: "[$€-x-euro2] #,##0.00")?.symbol, "€")
    XCTAssertEqual(CurrencyChoice.detect(in: "$#,##0.00_);($#,##0.00)"), .dollar)
    XCTAssertEqual(CurrencyChoice.detect(in: "£#,##0"), CurrencyChoice(symbol: "£", after: false))
    XCTAssertNil(CurrencyChoice.detect(in: "#,##0.00"))
    XCTAssertNil(CurrencyChoice.detect(in: "0.0\" pts\""))
    XCTAssertEqual(ExcelFormatCode.numberFormatKind(for: "#,##0.00 \"€\""), .currency)
    XCTAssertEqual(ExcelFormatCode.numberFormatKind(for: "\"kr\" 0.00"), .currency)
  }

  func testRegionDefaultCurrency() {
    XCTAssertEqual(CurrencyChoice.regionDefault(Locale(identifier: "en_US")), .dollar)
    XCTAssertEqual(
      CurrencyChoice.regionDefault(Locale(identifier: "fr_FR")),
      CurrencyChoice(symbol: "€", after: true))
    XCTAssertEqual(
      CurrencyChoice.regionDefault(Locale(identifier: "en_GB")),
      CurrencyChoice(symbol: "£", after: false))
    XCTAssertEqual(CurrencyChoice.regionDefault(Locale(identifier: "en_CA")).symbol, "$")
  }
}
