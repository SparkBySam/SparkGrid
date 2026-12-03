import XCTest

@testable import SparkGridCore

final class BlankCellsTests: XCTestCase {
  private func sheet(_ cells: [(Int, Int, String)]) -> Sheet {
    var sheet = Sheet(name: "Data")
    for (row, col, raw) in cells {
      sheet.setCell(Cell(raw: raw), at: CellAddress(row: row, col: col))
    }
    return sheet
  }

  private func addresses(_ ranges: [CellRange]) -> Set<CellAddress> {
    Set(
      ranges.flatMap { range -> [CellAddress] in
        let n = range.normalized
        return (n.minRow...n.maxRow).flatMap { row in
          (n.minCol...n.maxCol).map { CellAddress(row: row, col: $0) }
        }
      })
  }

  func testOneCellLooksAtTheDataArea() {
    // A1:C3 with B1, A2 and C3 empty.
    let data = sheet([
      (0, 0, "id"), (0, 2, "when"), (1, 1, "x"), (1, 2, "y"), (2, 0, "3"), (2, 1, "z"),
    ])
    guard
      case .ranges(let ranges) = BlankCells.find(
        in: [CellRange(start: .origin, end: .origin)], of: data)
    else { return XCTFail("no ranges") }
    XCTAssertEqual(
      addresses(ranges),
      [CellAddress(row: 0, col: 1), CellAddress(row: 1, col: 0), CellAddress(row: 2, col: 2)])
    XCTAssertEqual(ranges.first?.start, CellAddress(row: 0, col: 1))
  }

  func testRunsGrowDownIntoRectangles() {
    // A1:C4 filled except B2:C3.
    var cells: [(Int, Int, String)] = []
    for row in 0..<4 {
      for col in 0..<3 where !(1...2).contains(row) || col == 0 { cells.append((row, col, "v")) }
    }
    let result = BlankCells.find(
      in: [CellRange(start: .origin, end: CellAddress(row: 3, col: 2))], of: sheet(cells))
    XCTAssertEqual(
      result,
      .ranges([CellRange(start: CellAddress(row: 1, col: 1), end: CellAddress(row: 2, col: 2))]))
  }

  func testMessages() {
    XCTAssertEqual(
      BlankCells.find(in: [CellRange(start: .origin, end: .origin)], of: Sheet(name: "E")),
      .emptySheet)
    let full = sheet([(0, 0, "a"), (0, 1, "b")])
    XCTAssertEqual(
      BlankCells.find(in: [CellRange(start: .origin, end: CellAddress(row: 0, col: 1))], of: full),
      .noneBlank)
    XCTAssertNotNil(BlankCells.Result.tooMany.message)
  }

  func testRowRuns() {
    let ranges = [
      CellRange(start: CellAddress(row: 4, col: 0), end: CellAddress(row: 5, col: 1)),
      CellRange(start: CellAddress(row: 1, col: 2), end: CellAddress(row: 1, col: 2)),
      CellRange(start: CellAddress(row: 6, col: 3), end: CellAddress(row: 6, col: 3)),
    ]
    XCTAssertEqual(BlankCells.rowRuns(ranges), [1...1, 4...6])
  }
}
