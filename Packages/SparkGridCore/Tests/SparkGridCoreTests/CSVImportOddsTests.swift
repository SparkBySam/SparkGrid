import XCTest

@testable import SparkGridCore

/// CSVs from other apps that opened wrong (1.10 bug hunt round two, Dec 8). Each check runs both
/// readers: the text one and the byte one big files use.
final class CSVImportOddsTests: XCTestCase {
  private func bothReaders(_ csv: String) -> [[CellAddress: Cell]] {
    [CSVCodec.importCSV(csv), CSVCodec.importCSV(data: Data(csv.utf8)).cells]
  }

  func testASeparatorLineNamesTheSeparatorAndIsDropped() {
    for csv in [
      "sep=;\nName;Amount\nAcme;1,5\n", "\"SEP=;\"\r\nName;Amount\r\nAcme;1,5\r\n",
      "\u{FEFF}sep=;\nName;Amount\nAcme;1,5",
    ] {
      for cells in bothReaders(csv) {
        func raw(_ row: Int, _ col: Int) -> String? { cells[CellAddress(row: row, col: col)]?.raw }
        XCTAssertEqual(raw(0, 0), "Name", csv)
        XCTAssertEqual(raw(0, 1), "Amount", csv)
        XCTAssertEqual(raw(1, 0), "Acme", csv)
        XCTAssertEqual(raw(1, 1), "1,5", csv)
        XCTAssertEqual(cells.count, 4, csv)
      }
    }
  }

  func testAPipeOrTabSeparatorLineWorks() {
    for cells in bothReaders("sep=|\na|b,c\n") + bothReaders("sep=\t\na\tb,c\n") {
      XCTAssertEqual(cells[CellAddress(row: 0, col: 0)]?.raw, "a")
      XCTAssertEqual(cells[CellAddress(row: 0, col: 1)]?.raw, "b,c")
    }
  }

  func testAFirstLineThatOnlyLooksLikeOneIsData() {
    for cells in bothReaders("sep=a\nx,y\n") {
      XCTAssertEqual(cells[CellAddress(row: 0, col: 0)]?.raw, "sep=a")
      XCTAssertEqual(cells.count, 3)
    }
    for cells in bothReaders("separator,x\n1,2\n") {
      XCTAssertEqual(cells[CellAddress(row: 0, col: 0)]?.raw, "separator")
      XCTAssertEqual(cells.count, 4)
    }
  }

  func testAmountsInBracketsAreNegative() {
    let csv = "a,b,c,d,e\n(45.00),\"($1,234.50)\",( 7 ),(note),\"(1,23)\"\n"
    for cells in bothReaders(csv) {
      func cell(_ col: Int) -> Cell? { cells[CellAddress(row: 1, col: col)] }
      XCTAssertEqual(cell(0)?.raw, "-45.00")
      XCTAssertNil(cell(0)?.format)
      XCTAssertEqual(cell(1)?.raw, "-1234.50")
      XCTAssertEqual(cell(1)?.format?.numberFormat, .currency)
      XCTAssertEqual(cell(1)?.format?.decimalPlaces, 2)
      XCTAssertEqual(cell(2)?.raw, "-7")
      XCTAssertEqual(cell(3)?.raw, "(note)")
      XCTAssertEqual(cell(4)?.raw, "(1,23)")
      XCTAssertEqual(CellValue.fromLiteralRaw(cell(1)?.raw ?? ""), .number(-1234.5))
    }
  }

  func testDigitsThatStartWithZeroKeepTheirZeros() {
    let csv = "ID,ZIP,Count,Rate\n00123,02139,0,0.5\n"
    for cells in bothReaders(csv) {
      func cell(_ col: Int) -> Cell? { cells[CellAddress(row: 1, col: col)] }
      XCTAssertEqual(cell(0)?.literalValue, .string("00123"))
      XCTAssertEqual(cell(1)?.literalValue, .string("02139"))
      XCTAssertEqual(cell(2)?.literalValue, .number(0))
      XCTAssertEqual(cell(3)?.literalValue, .number(0.5))
      let sheet = Sheet(name: "S", cells: cells)
      XCTAssertEqual(CSVCodec.exportCSV(from: sheet), csv.trimmingCharacters(in: .newlines))
    }
  }
}
