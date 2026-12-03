import XCTest

@testable import SparkGridCore

/// Row and column groups, shared by the Mac and iPad (Nov 25).
final class SheetOutlineTests: XCTestCase {
  func testNestedGroupsFoldAndUnfoldKeepingInnerFolds() {
    var extras = SheetFileExtras()
    SheetOutline.group(1...6, .rows, in: &extras)
    SheetOutline.group(2...3, .rows, in: &extras)
    let groups = SheetOutline.groups(.rows, in: extras)
    XCTAssertEqual(
      groups,
      [
        SheetOutline.Group(start: 1, end: 6, level: 1),
        SheetOutline.Group(start: 2, end: 3, level: 2),
      ])
    XCTAssertEqual(SheetOutline.depth(.rows, in: extras), 2)
    XCTAssertEqual(SheetOutline.buttons(.rows, in: extras)[4]?.level, 2)

    // Fold the inner group, then the outer; unfolding the outer keeps the inner folded.
    XCTAssertTrue(SheetOutline.toggle(groups[1], .rows, in: &extras))
    XCTAssertEqual(extras.hiddenRows, [2, 3])
    XCTAssertTrue(SheetOutline.toggle(groups[0], .rows, in: &extras))
    XCTAssertEqual(extras.hiddenRows, Set(1...6))
    XCTAssertFalse(SheetOutline.toggle(groups[0], .rows, in: &extras))
    XCTAssertEqual(extras.hiddenRows, [2, 3])
    XCTAssertTrue(SheetOutline.isCollapsed(groups[1], .rows, in: extras))
  }

  func testLevelButtonsAndUngroup() {
    var extras = SheetFileExtras()
    SheetOutline.group(1...6, .rows, in: &extras)
    SheetOutline.group(2...3, .rows, in: &extras)
    SheetOutline.showLevelButton(2, .rows, in: &extras)
    XCTAssertEqual(extras.hiddenRows, [2, 3])
    XCTAssertEqual(extras.collapsedRows, [4])
    SheetOutline.showLevelButton(3, .rows, in: &extras)
    XCTAssertTrue(extras.hiddenRows.isEmpty)

    SheetOutline.showLevelButton(1, .rows, in: &extras)
    SheetOutline.ungroup(1...6, .rows, in: &extras)
    // Rows 1 and 4–6 leave every group and show; 2–3 stay grouped at level 1.
    XCTAssertEqual(extras.rowOutlineLevels, [2: 1, 3: 1])
    XCTAssertEqual(extras.hiddenRows, [2, 3])
    XCTAssertEqual(SheetOutline.group(at: 4, .rows, in: extras)?.start, 2)
    XCTAssertTrue(SheetOutline.canUngroup(2...3, .rows, in: extras))
    XCTAssertFalse(SheetOutline.canUngroup(5...9, .rows, in: extras))
  }

  func testColumnsStopAtSevenLevels() {
    var extras = SheetFileExtras()
    for _ in 1...SheetOutline.maxLevel { SheetOutline.group(0...1, .columns, in: &extras) }
    XCTAssertFalse(SheetOutline.canGroup(0...1, .columns, in: extras))
    XCTAssertTrue(SheetOutline.canGroup(0...2, .columns, in: extras))
    XCTAssertEqual(SheetOutline.depth(.columns, in: extras), 7)
    XCTAssertTrue(extras.rowOutlineLevels.isEmpty)
  }
}
