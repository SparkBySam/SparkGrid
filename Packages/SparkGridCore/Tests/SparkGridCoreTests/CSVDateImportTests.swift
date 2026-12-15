import XCTest

@testable import SparkGridCore

/// CSV dates opened as text, so they did not sort or add as dates (1.10 bug hunt, Dec 8).
final class CSVDateImportTests: XCTestCase {
  private let csv = """
    Date,Note
    2026-11-03,Acme Corp
    11/04/2026,Suite 200
    Nov 6 2026,2026
    """

  private func shown(_ cells: [CellAddress: Cell], _ row: Int, _ col: Int = 0) -> String {
    let cell = cells[CellAddress(row: row, col: col)]!
    return CellFormatRenderer.displayText(raw: cell.raw, format: cell.format)
  }

  func testDatesBecomeDatesShownAsWritten() {
    for cells in [CSVCodec.importCSV(csv), CSVCodec.importCSV(data: Data(csv.utf8)).cells] {
      let rows = (1...3).map { cells[CellAddress(row: $0, col: 0)]! }
      XCTAssertEqual(rows.map(\.raw), ["46329", "46330", "46332"])
      XCTAssertTrue(rows.allSatisfy { $0.format?.numberFormat == .date })
      XCTAssertEqual(shown(cells, 1), "2026-11-03")
      XCTAssertEqual(shown(cells, 2), "11/4/2026")
      XCTAssertEqual(shown(cells, 3), "Nov 6 2026")
      // Text and plain numbers stay as they were.
      XCTAssertEqual(cells[CellAddress(row: 1, col: 1)]?.raw, "Acme Corp")
      XCTAssertEqual(cells[CellAddress(row: 2, col: 1)]?.raw, "Suite 200")
      XCTAssertNil(cells[CellAddress(row: 3, col: 1)]?.format)
      XCTAssertEqual(cells[CellAddress(row: 0, col: 0)]?.raw, "Date")
    }
  }

  func testATwoDigitYearIsThisCentury() {
    XCTAssertEqual(ColumnFilterRules.dateReading("11/4/26")?.formatCode, "m/d/yy")
    XCTAssertEqual(ColumnFilterRules.dateReading("11/4/26")?.serial, 46330)
    XCTAssertEqual(ColumnFilterRules.dateReading("Nov 6, 2026")?.formatCode, "mmm d, yyyy")
  }

  func testSavingAgainKeepsTheISODates() {
    let sheet = Sheet(name: "S", cells: CSVCodec.importCSV("Date\n2026-11-03\n2026-12-25\n"))
    XCTAssertEqual(CSVCodec.exportCSV(from: sheet), "Date\n2026-11-03\n2026-12-25")
  }

  /// A date typed by hand was saved as its serial.
  func testATypedDateSavesAsShown() {
    var date = CellFormat()
    date.numberFormat = .date
    let sheet = Sheet(
      name: "S",
      cells: [
        CellAddress(row: 0, col: 0): Cell(raw: "46329", format: date),
        CellAddress(row: 0, col: 1): Cell(raw: "46329"),
      ])
    XCTAssertEqual(CSVCodec.exportCSV(from: sheet), "11/3/2026,46329")
    XCTAssertEqual(CSVCodec.exportTSV(from: sheet), "11/3/2026\t46329")
  }

  /// A day-first region's CSV reads `05/04/2026` as 5 April, and `25/12/2026` as a date at all
  /// (Dec 14: always month first, the one opened as 4 May and the other as text).
  func testSlashDatesReadDayFirstForADayFirstRegion() {
    XCTAssertEqual(ColumnFilterRules.dateReading("05/04/2026", dayFirst: true)?.serial, 46117)
    XCTAssertEqual(
      ColumnFilterRules.dateReading("05/04/2026", dayFirst: true)?.formatCode, "d/m/yyyy")
    XCTAssertEqual(ColumnFilterRules.dateReading("25/12/2026", dayFirst: true)?.serial, 46381)
    XCTAssertEqual(ColumnFilterRules.dateReading("05/04/2026")?.serial, 46146)
    XCTAssertNil(ColumnFilterRules.dateReading("25/12/2026"))
    // Other forms read the same either way.
    XCTAssertEqual(ColumnFilterRules.dateReading("2026-11-03", dayFirst: true)?.serial, 46329)
  }
}
