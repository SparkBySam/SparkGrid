import Engine
import Formula
import GridCore
import Model
import XCTest

/// Whole rows and columns dragged to a new place (asked for by a customer, Dec 10): the cells,
/// sizes, formulas and names follow, and the ones between close up behind them.
final class MoveRowsColumnsTests: XCTestCase {
  private func workbook(_ cells: [String: String]) -> Workbook {
    var sheet = Sheet(name: "Data")
    for (label, raw) in cells {
      guard let address = A1Reference.parseAddress(label) else { continue }
      sheet.setCell(Cell(raw: raw), at: CellAddress(row: address.row, col: address.col))
    }
    return Workbook(sheets: [sheet, Sheet(name: "Other")])
  }

  @discardableResult
  private func run(
    _ id: String, _ arguments: [String: String], on workbook: inout Workbook
  ) -> Bool {
    WorkbookSession().apply(id: id, arguments: arguments, to: &workbook).ok
  }

  private func raw(_ label: String, _ book: Workbook, sheet: Int = 0) -> String {
    guard let a = A1Reference.parseAddress(label) else { return "?" }
    return book.sheets[sheet].cell(at: CellAddress(row: a.row, col: a.col)).raw
  }

  func testMapping() throws {
    // B:C before F: D and E close up to B and C, B and C land on D and E.
    let right = try XCTUnwrap(AxisMove(from: 1, count: 2, to: 5))
    XCTAssertEqual((0..<7).map(right.map), [0, 3, 4, 1, 2, 5, 6])
    // D:E before B.
    let left = try XCTUnwrap(AxisMove(from: 3, count: 2, to: 1))
    XCTAssertEqual((0..<7).map(left.map), [0, 3, 4, 1, 2, 5, 6])
    XCTAssertNil(AxisMove(from: 1, count: 2, to: 2), "inside the block")
    XCTAssertNil(AxisMove(from: 1, count: 2, to: 3), "just after it")
    XCTAssertNil(AxisMove(from: 1, count: 2, to: 1), "just before it")
  }

  func testColumnsMoveRightWithFormulasAndWidths() {
    var book = workbook([
      "A1": "Name", "B1": "Cost", "C1": "Tax", "D1": "Total",
      "B2": "10", "C2": "2", "D2": "=B2+C2", "E2": "=SUM(A2:D2)",
    ])
    book.sheets[0].columnWidths = [1: 120]
    book.sheets[1].setCell(Cell(raw: "=Data!B2*2"), at: CellAddress(row: 0, col: 0))
    // Cost (B) goes after Total (D).
    XCTAssertTrue(run("sheet.moveColumns", ["index": "1", "count": "1", "to": "4"], on: &book))
    XCTAssertEqual(
      ["A1", "B1", "C1", "D1"].map { raw($0, book) }, ["Name", "Tax", "Total", "Cost"])
    XCTAssertEqual(raw("D2", book), "10")
    XCTAssertEqual(raw("C2", book), "=D2+B2", "the total still adds cost and tax")
    XCTAssertEqual(raw("E2", book), "=SUM(A2:D2)", "a range over every moved column stays")
    XCTAssertEqual(raw("A1", book, sheet: 1), "=Data!D2*2", "another sheet follows too")
    XCTAssertEqual(book.sheets[0].columnWidths, [3: 120])
  }

  func testRowsMoveUpWithNamesAndComments() {
    var book = workbook(["A1": "Head", "A2": "a", "A3": "b", "A4": "c", "B4": "=A2&A4"])
    book.namedRanges["PICK"] = NamedRange(
      name: "Pick", sheetName: "Data",
      range: CellRange(start: CellAddress(row: 3, col: 0), end: CellAddress(row: 3, col: 0)))
    book.sheets[0].fileExtras.comments = [
      CellComment(address: CellAddress(row: 3, col: 0), author: "Me", text: "note")
    ]
    book.sheets[0].fileExtras.hiddenRows = [2]
    // Row 4 goes before row 2.
    XCTAssertTrue(run("sheet.moveRows", ["index": "3", "count": "1", "to": "1"], on: &book))
    XCTAssertEqual(["A1", "A2", "A3", "A4"].map { raw($0, book) }, ["Head", "c", "a", "b"])
    XCTAssertEqual(raw("B2", book), "=A3&A2")
    XCTAssertEqual(book.namedRanges["PICK"]?.startRow, 1)
    XCTAssertEqual(book.sheets[0].fileExtras.comments.first?.address, CellAddress(row: 1, col: 0))
    XCTAssertEqual(book.sheets[0].fileExtras.hiddenRows, [3], "the hidden row b moved down")
  }

  func testMoveThatSplitsAMergeIsRefused() {
    var book = workbook(["A1": "x", "B1": "y", "C1": "z"])
    book.sheets[0].mergedRanges = [
      CellRange(start: CellAddress(row: 0, col: 0), end: CellAddress(row: 0, col: 1))
    ]
    XCTAssertFalse(run("sheet.moveColumns", ["index": "1", "count": "1", "to": "3"], on: &book))
    XCTAssertEqual(raw("C1", book), "z", "nothing changed")
    // The whole merge can move.
    XCTAssertTrue(run("sheet.moveColumns", ["index": "0", "count": "2", "to": "3"], on: &book))
    XCTAssertEqual(["A1", "B1", "C1"].map { raw($0, book) }, ["z", "x", "y"])
    XCTAssertEqual(
      book.sheets[0].mergedRanges,
      [CellRange(start: CellAddress(row: 0, col: 1), end: CellAddress(row: 0, col: 2))])
  }

  func testTableColumnsAreNotReordered() {
    var book = workbook(["A1": "One", "B1": "Two", "C1": "Three", "E1": "free"])
    let xml =
      #"<table id="1" name="T" displayName="T" ref="A1:C3"><tableColumns count="3"><tableColumn id="1" name="One"/><tableColumn id="2" name="Two"/><tableColumn id="3" name="Three"/></tableColumns></table>"#
    book.sheets[0].fileExtras.tables = [
      SheetTable(
        range: CellRange(start: CellAddress(row: 0, col: 0), end: CellAddress(row: 2, col: 2)),
        xml: xml)
    ]
    XCTAssertFalse(run("sheet.moveColumns", ["index": "0", "count": "1", "to": "2"], on: &book))
    // A column outside the table can move past it, and the table moves whole.
    XCTAssertTrue(run("sheet.moveColumns", ["index": "4", "count": "1", "to": "0"], on: &book))
    XCTAssertEqual(raw("A1", book), "free")
    XCTAssertEqual(
      book.sheets[0].fileExtras.tables.first?.range,
      CellRange(start: CellAddress(row: 0, col: 1), end: CellAddress(row: 2, col: 3)))
    // Its data rows can be reordered, but not its header row.
    XCTAssertTrue(run("sheet.moveRows", ["index": "2", "count": "1", "to": "1"], on: &book))
    XCTAssertFalse(run("sheet.moveRows", ["index": "0", "count": "1", "to": "2"], on: &book))
  }

  /// A table's totals row stays last: it can't be moved, and data can't be dropped below it
  /// (Dec 14).
  func testTableTotalsRowStaysLast() {
    var book = workbook([
      "A1": "Amount", "A2": "1", "A3": "2", "A4": "3", "A5": "=SUBTOTAL(109,A2:A4)",
    ])
    let xml =
      #"<table id="1" name="T" displayName="T" ref="A1:A5" totalsRowCount="1"><tableColumns count="1"><tableColumn id="1" name="Amount"/></tableColumns></table>"#
    book.sheets[0].fileExtras.tables = [
      SheetTable(
        range: CellRange(start: CellAddress(row: 0, col: 0), end: CellAddress(row: 4, col: 0)),
        xml: xml)
    ]
    XCTAssertFalse(run("sheet.moveRows", ["index": "4", "count": "1", "to": "1"], on: &book))
    XCTAssertFalse(run("sheet.moveRows", ["index": "1", "count": "1", "to": "5"], on: &book))
    XCTAssertEqual(raw("A5", book), "=SUBTOTAL(109,A2:A4)")
    // Data rows still reorder above it.
    XCTAssertTrue(run("sheet.moveRows", ["index": "3", "count": "1", "to": "1"], on: &book))
    XCTAssertEqual(raw("A2", book), "3")
  }

  /// A highlight rule written as a formula follows moved, inserted and deleted columns as cell
  /// formulas do (Dec 14: it kept pointing at the old column).
  func testRuleFormulasFollowTheColumns() {
    var book = workbook(["A1": "Status", "D1": "Late"])
    let rows = CellRange(start: CellAddress(row: 1, col: 0), end: CellAddress(row: 9, col: 0))
    book.sheets[0].conditionalFormats = [
      ConditionalFormatRule(range: rows, predicate: .formula("=$D2=\"Late\""), style: .redFill)
    ]
    func formula() -> String? {
      guard case .formula(let text) = book.sheets[0].conditionalFormats.first?.predicate else {
        return nil
      }
      return text
    }
    XCTAssertTrue(run("sheet.moveColumns", ["index": "3", "count": "1", "to": "1"], on: &book))
    XCTAssertEqual(formula(), "=$B2=\"Late\"")
    XCTAssertTrue(run("sheet.insertColumns", ["index": "0", "count": "1"], on: &book))
    XCTAssertEqual(formula(), "=$C2=\"Late\"")
    XCTAssertTrue(run("sheet.insertRows", ["index": "0", "count": "2"], on: &book))
    XCTAssertEqual(formula(), "=$C4=\"Late\"")
  }

  func testMovingBackRestoresTheSheet() {
    var book = workbook(["A1": "1", "B1": "2", "C1": "=A1-B1"])
    let before = book
    XCTAssertTrue(run("sheet.moveColumns", ["index": "0", "count": "1", "to": "2"], on: &book))
    XCTAssertEqual(raw("C1", book), "=B1-A1")
    XCTAssertTrue(run("sheet.moveColumns", ["index": "1", "count": "1", "to": "0"], on: &book))
    XCTAssertEqual(book.sheets[0].cells, before.sheets[0].cells)
  }

  /// A range only partly in the moved rows keeps the cells it had that stayed, and gains or
  /// loses nothing else (Dec 14: `SUM(A5:A10)` became `SUM(A2:A7)` = 25 instead of 45 when rows
  /// 9 and 10 moved to the top).
  func testRangePartlyMovedKeepsItsOtherCells() throws {
    var cells: [String: String] = [:]
    for row in 1...30 { cells["A\(row)"] = "\(row)" }
    cells["C1"] = "=SUM(A5:A10)"
    var book = workbook(cells)
    XCTAssertTrue(run("sheet.moveRows", ["index": "8", "count": "2", "to": "0"], on: &book))
    // Rows 5 to 8 are now 7 to 10; rows 9 and 10 left the range.
    XCTAssertEqual(raw("C3", book), "=SUM(A7:A10)")

    cells["C1"] = "=SUM(A1:A5)"
    book = workbook(cells)
    // Rows 4 to 7 to before row 21: the range loses rows 4 and 5, nothing is added.
    XCTAssertTrue(run("sheet.moveRows", ["index": "3", "count": "4", "to": "20"], on: &book))
    XCTAssertEqual(raw("C1", book), "=SUM(A1:A3)")

    // Rows dropped inside a range join it, as inserted rows do.
    cells["C1"] = "=SUM(A1:A10)"
    book = workbook(cells)
    XCTAssertTrue(run("sheet.moveRows", ["index": "19", "count": "2", "to": "4"], on: &book))
    XCTAssertEqual(raw("C1", book), "=SUM(A1:A12)")

    // A range inside the moved rows moves with them; one covering them all stays.
    let move = try XCTUnwrap(AxisMove(from: 8, count: 2, to: 0))
    XCTAssertEqual(move.mapSpan(8, 9).0, 0)
    XCTAssertEqual(move.mapSpan(8, 9).1, 1)
    XCTAssertEqual(move.mapSpan(0, 9).0, 0)
    XCTAssertEqual(move.mapSpan(0, 9).1, 9)
    // Every partly moved span stays in order and keeps exactly the cells that didn't move.
    for from in 0..<6 {
      for count in 1..<4 {
        for to in 0..<10 {
          guard let move = AxisMove(from: from, count: count, to: to) else { continue }
          for low in 0..<9 {
            for high in low..<9 {
              let (a, b) = move.mapSpan(low, high)
              XCTAssertLessThanOrEqual(a, b)
              let block = from..<(from + count)
              let inside = low >= from && high < from + count
              let covers = low <= move.windowLow && high >= move.windowHigh - 1
              if inside || covers { continue }
              let stayed = (low...high).filter { !block.contains($0) }.map(move.map)
              for row in stayed {
                XCTAssertTrue((a...b).contains(row), "\(from),\(count),\(to) \(low)...\(high)")
              }
              let moved = (a...b).filter { row in
                !stayed.contains(row) && !block.map(move.map).contains(row)
              }
              XCTAssertEqual(moved, [], "\(from),\(count),\(to) \(low)...\(high) gained \(moved)")
            }
          }
        }
      }
    }
  }
}
