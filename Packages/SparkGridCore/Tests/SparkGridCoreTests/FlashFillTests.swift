import XCTest

@testable import Engine

final class FlashFillTests: XCTestCase {
  private func fill(_ sources: [[String]], _ targets: [String?]) -> Result<
    FlashFill.Fill, FlashFill.Failure
  > {
    FlashFill.fill(sources: sources, targets: targets)
  }

  private func values(_ sources: [[String]], _ targets: [String?]) -> [Int: String]? {
    if case .success(let fill) = fill(sources, targets) { return fill.values }
    return nil
  }

  private let names = [
    ["Ava Brooks"], ["Liam Chen"], ["Maya Patel"], ["Noah Kim"], ["Zoe Garcia"],
  ]

  func testFirstWordFromOneExample() {
    XCTAssertEqual(
      values(names, ["Ava", nil, nil, nil, nil]),
      [1: "Liam", 2: "Maya", 3: "Noah", 4: "Zoe"])
  }

  func testLastWordAndReorderWithLiteralSeparator() {
    XCTAssertEqual(
      values(names, ["Brooks, Ava", nil, nil, nil, nil]),
      [1: "Chen, Liam", 2: "Patel, Maya", 3: "Kim, Noah", 4: "Garcia, Zoe"])
  }

  func testInitialsAndCaseChange() {
    XCTAssertEqual(
      values(names, ["A. BROOKS", nil, nil, nil, nil])?[1], "L. CHEN")
    XCTAssertEqual(values(names, ["ava", nil, nil, nil, nil])?[4], "zoe")
  }

  func testPartBetweenDelimiters() {
    let emails = [["ava.brooks@example.com"], ["liam.chen@shop.net"], ["maya@corp.org"]]
    XCTAssertEqual(values(emails, ["example.com", nil, nil])?[1], "shop.net")
    XCTAssertEqual(values(emails, ["example.com", nil, nil])?[2], "corp.org")
  }

  func testJoinsColumnsWithText() {
    let rows = [["Ava", "Brooks", "West"], ["Liam", "Chen", "East"], ["Maya", "Patel", "North"]]
    XCTAssertEqual(
      values(rows, ["Brooks Ava (West)", nil, nil]),
      [1: "Chen Liam (East)", 2: "Patel Maya (North)"])
  }

  func testCodesFromParts() {
    let rows = [["SO-100001", "2026-03-14"], ["SO-100002", "2026-11-02"]]
    XCTAssertEqual(values(rows, ["100001/03", nil]), [1: "100002/11"])
  }

  func testAmbiguousUntilASecondExample() {
    // One example can't tell "the second word" from "the last word" when a row has three.
    let rows = [["Ava Brooks"], ["Mary Ann Lee"], ["Liam Chen"]]
    XCTAssertEqual(fill(rows, ["Brooks", nil, nil]), .failure(.ambiguous))
    XCTAssertEqual(values(rows, ["Brooks", "Lee", nil]), [2: "Chen"])
    XCTAssertEqual(values(rows, ["Brooks", "Ann", nil]), [2: "Chen"])
  }

  func testExamplesThatDisagreeFindNothing() {
    XCTAssertEqual(fill(names, ["Ava", "Chen", nil, nil, nil]), .failure(.noPattern))
  }

  func testNothingTypedOrNothingLeft() {
    XCTAssertEqual(fill(names, [nil, nil, nil, nil, nil]), .failure(.noExamples))
    XCTAssertEqual(fill([["a b"]], ["a"]), .failure(.nothingToFill))
  }

  func testAConstantIsNotAPattern() {
    XCTAssertEqual(fill([["x"], ["y"]], ["done", nil]), .failure(.noPattern))
  }

  func testBlankRowsAreLeftAlone() {
    let rows = [["Ava Brooks"], [""], ["Liam Chen"]]
    XCTAssertEqual(values(rows, ["Ava", nil, nil]), [2: "Liam"])
  }

  func testLongColumnIsQuick() {
    var rows: [[String]] = []
    var targets: [String?] = []
    for index in 0..<15_000 {
      rows.append(["Rep\(index) Name\(index % 97)", "Region\(index % 5)"])
      targets.append(nil)
    }
    targets[0] = "Name0-Region0"
    let start = Date()
    let result = values(rows, targets)
    XCTAssertEqual(result?[14_999], "Name\(14_999 % 97)-Region\(14_999 % 5)")
    XCTAssertLessThan(Date().timeIntervalSince(start), 10)
  }
}
