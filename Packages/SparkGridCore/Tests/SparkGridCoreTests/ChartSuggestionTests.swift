import XCTest

@testable import SparkGridCore

/// The columns a new chart starts with (1.10 bug hunt, Dec 8): Region, Rep, Date, Amount made
/// "Date by Region", plotting date serials.
final class ChartSuggestionTests: XCTestCase {
  /// Region, Rep, Date, Amount with a header row; column C holds dates.
  private let rows: [[String]] = [
    ["Region", "Rep", "Date", "Amount"],
    ["West", "Ann", "46023", "100"],
    ["East", "Bo", "46030", "40"],
    ["West", "Cy", "46113", "30"],
  ]

  private func suggest(_ range: CellRange, dates: Set<Int> = [2])
    -> ChartPreviewSeries.Suggestion
  {
    ChartPreviewSeries.suggest(
      in: range,
      labelFor: { self.rows[$0.row][$0.col] },
      numberFor: { Double(self.rows[$0.row][$0.col]) },
      isDate: { $0.row > 0 && dates.contains($0.col) })
  }

  func testDatesAreNotPlottedWhenThereIsAnAmount() {
    let s = suggest(CellRange(start: .origin, end: CellAddress(row: 3, col: 3)))
    XCTAssertEqual(s.categoryColumn, 0)
    XCTAssertEqual(s.valueColumn, 3)
    XCTAssertEqual(s.valueMode, .values)
  }

  func testDatesAndAnAmountMakeATimeAxis() {
    let s = suggest(CellRange(start: CellAddress(row: 0, col: 2), end: CellAddress(row: 3, col: 3)))
    XCTAssertEqual(s.categoryColumn, 2)
    XCTAssertEqual(s.valueColumn, 3)
  }

  func testWithoutDateInformationTheFirstNumberColumnIsStillUsed() {
    let s = suggest(CellRange(start: .origin, end: CellAddress(row: 3, col: 3)), dates: [])
    XCTAssertEqual(s.valueColumn, 2)
  }

  func testAOneRowRangeDoesNotTrap() {
    let options = ChartPreviewSeries.columnOptions(
      in: CellRange(start: CellAddress(row: 1, col: 0), end: CellAddress(row: 1, col: 3)),
      labelFor: { self.rows[$0.row][$0.col] },
      numberFor: { Double(self.rows[$0.row][$0.col]) })
    XCTAssertEqual(options.count, 4)
  }
}
