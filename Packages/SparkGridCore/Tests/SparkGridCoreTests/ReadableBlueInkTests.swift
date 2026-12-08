import XCTest

@testable import Model

final class ReadableBlueInkTests: XCTestCase {
  private func hex(_ value: Int) -> CodableColor {
    CodableColor(
      red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
      blue: Double(value & 0xFF) / 255, alpha: 1)
  }
  private let white = CodableColor(red: 1, green: 1, blue: 1, alpha: 1)
  /// Spark Grid's dark canvas (graphiteRaised).
  private var darkCanvas: CodableColor { hex(0x17_1B_1F) }

  func testBlueInksAreRecognised() {
    XCTAssertTrue(hex(0x0000FF).isBlueInk)
    XCTAssertTrue(hex(0x3F3F76).isBlueInk)  // Input style
    XCTAssertTrue(hex(0x4472C4).isBlueInk)
    XCTAssertTrue(hex(0x1F4E79).isBlueInk)
    XCTAssertFalse(hex(0xFF0000).isBlueInk)
    XCTAssertFalse(hex(0x00B050).isBlueInk)
    XCTAssertFalse(hex(0x7F7F7F).isBlueInk)
    XCTAssertFalse(hex(0x000000).isBlueInk)
    XCTAssertFalse(hex(0xFA7D00).isBlueInk)
  }

  func testBlueOnDarkCanvasIsLightenedToReadableContrast() {
    for ink in [hex(0x0000FF), hex(0x3F3F76), hex(0x1F4E79), hex(0x4472C4)] {
      XCTAssertLessThan(CodableColor.contrastRatio(ink, darkCanvas), 4.5)
      let shown = ink.readableBlueInk(on: darkCanvas)
      let contrast = CodableColor.contrastRatio(shown, darkCanvas)
      XCTAssertGreaterThanOrEqual(contrast, 4.5)
      XCTAssertLessThan(contrast, 4.7, "lightened only as far as it takes")
      XCTAssertGreaterThan(shown.blue, shown.red, "still reads as blue")
      XCTAssertGreaterThan(shown.contrastLuminance, ink.contrastLuminance)
    }
  }

  func testReadableBlueIsLeftAlone() {
    XCTAssertEqual(hex(0x0000FF).readableBlueInk(on: white), hex(0x0000FF))
    // The Input style's own text on its own fill already reads (6.5:1).
    XCTAssertEqual(hex(0x3F3F76).readableBlueInk(on: hex(0xFFCC99)), hex(0x3F3F76))
    XCTAssertEqual(hex(0xFF0000).readableBlueInk(on: darkCanvas), hex(0xFF0000))
  }

  func testBlueOnMidBlueFillIsMovedAwayFromTheFill() {
    let fill = hex(0x4472C4)
    let shown = hex(0x0000FF).readableBlueInk(on: fill)
    XCTAssertGreaterThanOrEqual(CodableColor.contrastRatio(shown, fill), 4.5)
  }

  func testContrastRatioMatchesWCAG() {
    XCTAssertEqual(CodableColor.contrastRatio(white, hex(0x000000)), 21, accuracy: 0.01)
    XCTAssertEqual(CodableColor.contrastRatio(hex(0x0000FF), white), 8.59, accuracy: 0.01)
  }
}
