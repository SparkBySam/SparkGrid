import XCTest

@testable import SparkGridCore

/// Opening a CSV trimmed the spaces off text, so open and save changed the file (1.10 bug hunt,
/// Dec 8).
final class CSVSpacesTests: XCTestCase {
  private let csv = "Name,Amount,Flag\n Acme Corp ,  42 , TRUE\n\"  Quoted  \", 5% ,x \n"

  func testTextKeepsItsSpacesAndNumbersDoNot() {
    for cells in [CSVCodec.importCSV(csv), CSVCodec.importCSV(data: Data(csv.utf8)).cells] {
      func raw(_ row: Int, _ col: Int) -> String? { cells[CellAddress(row: row, col: col)]?.raw }
      XCTAssertEqual(raw(1, 0), " Acme Corp ")
      XCTAssertEqual(raw(1, 1), "42")
      XCTAssertEqual(raw(1, 2), "TRUE")
      XCTAssertEqual(raw(2, 0), "  Quoted  ")
      XCTAssertEqual(raw(2, 1), "5%")
      XCTAssertEqual(raw(2, 2), "x ")
      XCTAssertEqual(raw(0, 0), "Name")
    }
  }

  func testOpenAndSaveLeavesTheTextAsItWas() {
    let sheet = Sheet(name: "S", cells: CSVCodec.importCSV(" Acme Corp ,x\nb, c"))
    XCTAssertEqual(CSVCodec.exportCSV(from: sheet), " Acme Corp ,x\nb, c")
  }
}

/// A blank row sorted to the bottom ended a saved CSV with a line of commas (1.10 bug hunt).
final class CSVTrailingBlankTests: XCTestCase {
  func testRowsAndColumnsWithOnlyFormattingAreNotWritten() {
    var sheet = Sheet(name: "S", cells: CSVCodec.importCSV("a,b\nc,d"))
    var bold = CellFormat()
    bold.bold = true
    var blank = Cell(raw: "")
    blank.format = bold
    sheet.setCell(blank, at: CellAddress(row: 3, col: 0))
    sheet.setCell(blank, at: CellAddress(row: 3, col: 4))
    sheet.setCell(blank, at: CellAddress(row: 0, col: 5))
    XCTAssertEqual(CSVCodec.exportCSV(from: sheet), "a,b\nc,d")
    XCTAssertEqual(CSVCodec.exportTSV(from: sheet), "a\tb\nc\td")
  }

  func testABlankRowBetweenRowsStays() {
    let sheet = Sheet(name: "S", cells: CSVCodec.importCSV("a,b\n,\nc,d"))
    XCTAssertEqual(CSVCodec.exportCSV(from: sheet), "a,b\n,\nc,d")
  }
}
