import SparkGridCore
import XCTest

/// A CSV holds values, so a formula is saved as its result, as other apps write one
/// (1.10 bug hunt round two, C1).
final class CSVFormulaResultTests: XCTestCase {
  private func sheet() -> Sheet {
    var sheet = Sheet(name: "Orders")
    let cells = ["2", "=A1*3", "=A1>1", "=1/0", "=DATE(2026,11,3)", "=0.1+0.2", "=\"x\"&A1"]
    for (col, raw) in cells.enumerated() {
      sheet.setCell(Cell(raw: raw), at: CellAddress(row: 0, col: col))
    }
    var date = CellFormat()
    date.numberFormat = .date
    date.formatCode = "m/d/yyyy"
    var cell = sheet.cell(at: CellAddress(row: 0, col: 4))
    cell.format = date
    sheet.setCell(cell, at: CellAddress(row: 0, col: 4))
    return sheet
  }

  func testFormulasAreSavedAsTheirResults() {
    let prepared = FormulaCacheWriter.prepare(Workbook(sheets: [sheet()]))
    XCTAssertEqual(
      CSVCodec.exportCSV(from: prepared.activeSheet), "2,6,TRUE,#DIV/0!,11/3/2026,0.3,x2")
    XCTAssertEqual(
      CSVCodec.exportTSV(from: prepared.activeSheet), "2\t6\tTRUE\t#DIV/0!\t11/3/2026\t0.3\tx2")
  }

  func testAFormulaWithNoResultKeepsItsText() {
    XCTAssertEqual(CSVCodec.exportCSV(from: sheet()).split(separator: ",")[1], "=A1*3")
  }
}
