import XCTest

@testable import SparkGridCore

final class TypingSuggestionTests: XCTestCase {
  /// Column A: Region, West, East, west, Westfield, North, (blank), Western far away.
  private var sheet: Sheet {
    var sheet = Sheet(name: "Data")
    for (row, raw) in ["Region", "West", "East", "West", "North", "42", "=A2", ""].enumerated()
    where !raw.isEmpty {
      sheet.setCell(Cell(raw: raw), at: CellAddress(row: row, col: 0))
    }
    sheet.setCell(Cell(raw: "Western"), at: CellAddress(row: 9, col: 0))
    return sheet
  }

  private func suggest(_ typed: String, row: Int = 7, in sheet: Sheet? = nil) -> String? {
    TypingSuggestion.completion(
      for: typed, at: CellAddress(row: row, col: 0), in: sheet ?? self.sheet)
  }

  func testOffersTheOneEntryStartingWithWhatWasTyped() {
    XCTAssertEqual(suggest("We"), "West")
    XCTAssertEqual(suggest("we"), "West")
    XCTAssertEqual(suggest("N"), "North")
    XCTAssertEqual(suggest("Reg"), "Region")
  }

  func testNothingForNoMatchFullMatchNumbersOrFormulas() {
    XCTAssertNil(suggest("Z"))
    XCTAssertNil(suggest("West"), "already typed in full")
    XCTAssertNil(suggest("4"), "numbers are not offered")
    XCTAssertNil(suggest("=S"), "formulas complete function names instead")
    XCTAssertNil(suggest(""))
  }

  func testTwoDifferentEntriesOfferNothing() {
    var two = sheet
    two.setCell(Cell(raw: "Westfield"), at: CellAddress(row: 6, col: 0))
    XCTAssertNil(suggest("We", in: two))
    XCTAssertEqual(suggest("Westf", in: two), "Westfield")
  }

  func testStopsAtTheFirstEmptyCell() {
    // Western is below a blank row, so it is not part of this list.
    XCTAssertEqual(suggest("Wes"), "West")
    XCTAssertEqual(suggest("Wes", row: 10), "Western")
  }
}
