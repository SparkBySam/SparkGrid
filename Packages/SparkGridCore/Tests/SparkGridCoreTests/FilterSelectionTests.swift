import XCTest

@testable import SparkGridCore

final class FilterSelectionTests: XCTestCase {
  private func range(_ top: Int, _ left: Int, _ bottom: Int, _ right: Int) -> CellRange {
    CellRange(start: CellAddress(row: top, col: left), end: CellAddress(row: bottom, col: right))
  }

  func testNothingRevealedKeepsTheSelection() {
    let ranges = [range(1, 0, 9, 2)]
    XCTAssertEqual(FilterSelection.ranges(ranges, without: []), ranges)
  }

  func testRevealedRowsAreCutOutOfABlock() {
    // B2:C10 picked while rows 4, 5 and 8 were filtered out.
    let kept = FilterSelection.ranges([range(1, 1, 9, 2)], without: [3, 4, 7])
    XCTAssertEqual(kept, [range(1, 1, 2, 2), range(5, 1, 6, 2), range(8, 1, 9, 2)])
  }

  func testRevealedRowsAtTheEdgesLeaveNoEmptyPieces() {
    let kept = FilterSelection.ranges([range(2, 0, 6, 0)], without: [2, 6, 7, 1])
    XCTAssertEqual(kept, [range(3, 0, 5, 0)])
  }

  func testABlockMadeOnlyOfRevealedRowsGoesAway() {
    XCTAssertEqual(FilterSelection.ranges([range(3, 0, 4, 3)], without: [3, 4]), [])
  }

  func testRangesMissingTheRowsStayInOrder() {
    let first = range(0, 0, 0, 5)
    let last = range(20, 0, 22, 1)
    let kept = FilterSelection.ranges([first, range(4, 2, 6, 2), last], without: [5])
    XCTAssertEqual(kept, [first, range(4, 2, 4, 2), range(6, 2, 6, 2), last])
  }

  func testWholeColumnsKeepEverythingButTheRevealedRows() {
    // Columns B:C picked while the filter hid rows 3 to 5 of a list in rows 1 to 10.
    let rowCount = 1_048_576
    let kept = FilterSelection.ranges([range(0, 1, rowCount - 1, 2)], without: [2, 3, 4])
    XCTAssertEqual(kept, [range(0, 1, 1, 2), range(5, 1, rowCount - 1, 2)])
  }

  func testABlockDrawnUpwardsIsSplitTheSameWay() {
    let upward = CellRange(start: CellAddress(row: 9, col: 2), end: CellAddress(row: 1, col: 0))
    XCTAssertEqual(
      FilterSelection.ranges([upward], without: [5]), [range(1, 0, 4, 2), range(6, 0, 9, 2)])
  }
}
