import Model
import Rendering
import XCTest

/// A memo with a line break drew as "line oneline two" in a cell that does not wrap (1.10 bug
/// hunt round two, Dec 8).
final class LineBreakDrawingTests: XCTestCase {
  func testABreakShowsAsASpaceOnOneLine() {
    XCTAssertEqual(CellFormatRenderer.onOneLine("line one\nline two"), "line one line two")
    XCTAssertEqual(CellFormatRenderer.onOneLine("a\r\nb\rc"), "a b c")
    XCTAssertEqual(CellFormatRenderer.onOneLine("plain"), "plain")
  }

  func testRunOnWidthCountsTheSpace() {
    let broken = CellFormatRenderer.overflowWidth(for: "line one\nline two", format: nil)
    let spaced = CellFormatRenderer.overflowWidth(for: "line one line two", format: nil)
    XCTAssertEqual(broken, spaced, accuracy: 0.01)
  }
}
