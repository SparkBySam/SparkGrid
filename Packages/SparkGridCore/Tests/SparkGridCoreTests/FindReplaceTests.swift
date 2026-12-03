import XCTest

@testable import SparkGridCore

/// Find and Replace's shared rules (Nov 24), the Mac's behaviour moved into the engine for iPad.
@MainActor
final class FindReplaceTests: XCTestCase {
  private let plain = FindOptions()

  func testFindsByShownTextIgnoringCaseByDefault() {
    XCTAssertTrue(FindReplace.matches("West region", query: "west", options: plain))
    XCTAssertFalse(
      FindReplace.matches("West region", query: "west", options: FindOptions(matchCase: true)))
    XCTAssertFalse(FindReplace.matches("West", query: "", options: plain))
  }

  func testEntireCell() {
    let whole = FindOptions(entireCell: true)
    XCTAssertTrue(FindReplace.matches("West", query: "west", options: whole))
    XCTAssertFalse(FindReplace.matches("Westfield", query: "west", options: whole))
    XCTAssertEqual(
      FindReplace.newEntry(
        raw: "West", display: "West", query: "west", replacement: "East", options: whole),
      "East")
  }

  func testReplaceEveryMatchInTextOnce() {
    XCTAssertEqual(
      FindReplace.newEntry(
        raw: "a b A", display: "a b A", query: "a", replacement: "aa", options: plain),
      "aa b aa")
    XCTAssertNil(
      FindReplace.newEntry(
        raw: "b", display: "b", query: "a", replacement: "x", options: plain))
  }

  func testFormulaChangesOnlyWhenQueryIsInItsText() {
    // Shows 120, formula has no 120: left alone.
    XCTAssertNil(
      FindReplace.newEntry(
        raw: "=A1*2", display: "120", query: "120", replacement: "5", options: plain))
    // A formula whose shown text and formula both hold the query: the formula changes.
    XCTAssertEqual(
      FindReplace.newEntry(
        raw: "=\"North\"&B1", display: "North 4", query: "North", replacement: "South",
        options: plain),
      "=\"South\"&B1")
  }

  func testRegularExpression() {
    let regex = FindOptions(regularExpression: true)
    XCTAssertTrue(FindReplace.matches("Q3-2026", query: "Q\\d", options: regex))
    XCTAssertEqual(
      FindReplace.newEntry(
        raw: "Q3-2026", display: "Q3-2026", query: "Q(\\d)", replacement: "Quarter $1",
        options: regex),
      "Quarter 3-2026")
    XCTAssertTrue(FindReplace.patternIsInvalid("(ab", regex))
    XCTAssertFalse(FindReplace.matches("(ab", query: "(ab", options: regex))
    XCTAssertFalse(FindReplace.patternIsInvalid("(ab", plain))
  }
}
