import XCTest

@testable import SparkGridCore

/// Saved charts gained vertical gridlines in other apps: the category axis had them too (1.10
/// bug hunt, Dec 8). Spark Grid draws lines across the value axis only.
final class ChartGridlineExportTests: XCTestCase {
  func testOnlyTheValueAxisHasGridlines() {
    let range = CellRange(start: .origin, end: CellAddress(row: 3, col: 1))
    for kind in [SheetChart.Kind.bar, .line, .area] {
      let chart = SheetChart(
        kind: kind, title: "T", dataRange: range, categoryColumn: 0, valueColumn: 1,
        anchorRow: 6, anchorCol: 0)
      let xml = XLSXCodec.chartPartXML(chart, sheetName: "S")
      guard let cat = xml.range(of: "<c:catAx>"), let catEnd = xml.range(of: "</c:catAx>"),
        let val = xml.range(of: "<c:valAx>"), let valEnd = xml.range(of: "</c:valAx>")
      else { return XCTFail("\(kind) axes missing") }
      XCTAssertFalse(xml[cat.upperBound..<catEnd.lowerBound].contains("majorGridlines"), "\(kind)")
      XCTAssertTrue(xml[val.upperBound..<valEnd.lowerBound].contains("majorGridlines"), "\(kind)")
    }
  }
}
