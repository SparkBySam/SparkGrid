import XCTest

@testable import SparkGridCore

/// Dropdown lists, shared by the Mac and iPad (Nov 24).
@MainActor
final class DropdownListsTests: XCTestCase {
  private func range(_ a1: String) -> CellRange {
    if let parts = A1Reference.parseRange(a1) { return CellRange(start: parts.0, end: parts.1) }
    let parsed = A1Reference.parseAddress(a1)!
    let cell = CellAddress(row: parsed.row, col: parsed.col)
    return CellRange(start: cell, end: cell)
  }

  func testTypedChoicesAreSavedAsOneQuotedList() {
    let rule = DropdownLists.rule(
      .items(["Open", " Won ", "", "Lost, late"]), over: [range("B2:B9")])
    XCTAssertEqual(rule?.inlineListItems, ["Open", "Won", "Lost  late"])
    XCTAssertTrue(rule?.isList ?? false)
    XCTAssertNil(DropdownLists.rule(.items(["", " "]), over: [range("B2")]))
  }

  func testCellsSource() {
    let rule = DropdownLists.rule(.cells("=Lists!$A$1:$A$5"), over: [range("C2:C4")])
    XCTAssertEqual(rule?.listSourceFormula, "Lists!$A$1:$A$5")
    XCTAssertEqual(rule.flatMap(DropdownLists.source(of:)), .cells("Lists!$A$1:$A$5"))
  }

  func testSettingReplacesTheListOnlyWhereItGoes() {
    let old = DropdownLists.rule(.items(["A", "B"]), over: [range("B2:B10")])!
    let rules = DropdownLists.setting(.items(["X"]), on: [range("B5")], in: [old])!
    XCTAssertEqual(rules.count, 2)
    // The old list keeps B2:B4 and B6:B10.
    XCTAssertEqual(Set(rules[0].ranges.map(\.a1Label)), ["B2:B4", "B6:B10"])
    XCTAssertEqual(rules[1].inlineListItems, ["X"])
    let removed = DropdownLists.removingLists(from: rules, in: [range("B1:B20")])
    XCTAssertTrue(removed.isEmpty)
  }

  func testTooLong() {
    XCTAssertFalse(DropdownLists.isTooLong(["short"]))
    XCTAssertTrue(DropdownLists.isTooLong([String(repeating: "x", count: 256)]))
    XCTAssertEqual(DropdownLists.items(fromLines: "a\n\n b \n"), ["a", "b"])
  }
}
