import FileFormats
import Foundation
import GridCore
import Model
import NumberFormat
import XCTest

/// Cell keeps its format by reference (`SharedCellFormat`). These check that saved JSON is the
/// same as before that change and that equal formats share one object.
final class CellCodingTests: XCTestCase {
  /// Cell as it was before Nov 28, with Swift's generated Codable.
  private struct OldCell: Codable, Equatable {
    var raw: String = ""
    var format: CellFormat?
    var importedFormulaResult: String?
    var importedFormulaValueType: ImportedFormulaValueType?
    var isText: Bool?
    var opensAsOneValue: Bool?
  }

  private func samples() -> [(OldCell, Cell)] {
    var bold = CellFormat()
    bold.bold = true
    bold.numberFormat = .currency
    bold.decimalPlaces = 2
    bold.fillColor = CodableColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)
    var results: [(OldCell, Cell)] = []
    for raw in ["", "12", "=A1*2", "02134", "héllo, \"world\""] {
      for format in [nil, CellFormat(), bold] {
        for cached in [nil, "24"] as [String?] {
          for flag in [nil, true] as [Bool?] {
            let old = OldCell(
              raw: raw, format: format, importedFormulaResult: cached,
              importedFormulaValueType: cached == nil ? nil : .number,
              isText: flag, opensAsOneValue: flag)
            var cell = Cell(
              raw: raw, format: format, importedFormulaResult: cached,
              importedFormulaValueType: cached == nil ? nil : .number)
            cell.isText = flag
            cell.opensAsOneValue = flag
            results.append((old, cell))
          }
        }
      }
    }
    return results
  }

  func testJSONMatchesTheGeneratedCodable() throws {
    // Sorted keys give the same bytes; without sorting, key order is the encoder's own
    // (it changes from run to run for the old shape too), so the parsed objects are compared.
    let sorted = JSONEncoder()
    sorted.outputFormatting = [.sortedKeys]
    let plain = JSONEncoder()
    let plist = PropertyListEncoder()
    plist.outputFormat = .binary
    for (old, cell) in samples() {
      XCTAssertEqual(
        String(decoding: try sorted.encode(cell), as: UTF8.self),
        String(decoding: try sorted.encode(old), as: UTF8.self))
      let oldData = try plain.encode(old)
      let newData = try plain.encode(cell)
      XCTAssertEqual(
        try JSONSerialization.jsonObject(with: newData) as? NSDictionary,
        try JSONSerialization.jsonObject(with: oldData) as? NSDictionary)
      XCTAssertEqual(try JSONDecoder().decode(Cell.self, from: oldData), cell)
      XCTAssertEqual(try JSONDecoder().decode(OldCell.self, from: newData), old)
      XCTAssertEqual(
        try PropertyListSerialization.propertyList(from: plist.encode(cell), format: nil)
          as? NSDictionary,
        try PropertyListSerialization.propertyList(from: plist.encode(old), format: nil)
          as? NSDictionary)
    }
  }

  func testMissingRawIsRejectedAsBefore() {
    let json = Data(#"{"isText":true}"#.utf8)
    let oldThrows = (try? JSONDecoder().decode(OldCell.self, from: json)) == nil
    let newThrows = (try? JSONDecoder().decode(Cell.self, from: json)) == nil
    XCTAssertEqual(newThrows, oldThrows)
  }

  func testEqualFormatsShareOneObject() {
    var format = CellFormat()
    format.italic = true
    format.formatCode = "0.000"
    var first = Cell(raw: "1")
    first.format = format
    let second = Cell(raw: "2", format: format)
    var copy = format
    copy.formatCode = "0.000"
    var third = Cell()
    third.format = copy
    XCTAssertNotNil(first.sharedFormat)
    XCTAssertTrue(first.sharedFormat === second.sharedFormat)
    XCTAssertTrue(first.sharedFormat === third.sharedFormat)
    // Changing one cell's format leaves the others alone.
    first.format?.bold = true
    XCTAssertEqual(second.format?.bold, false)
    XCTAssertEqual(first.format?.bold, true)
    XCTAssertFalse(first.sharedFormat === second.sharedFormat)
  }

  func testEqualityComparesFormatValues() {
    var format = CellFormat()
    format.underline = true
    let shared = Cell(raw: "x", format: format)
    let separate = Cell(raw: "x", sharedFormat: SharedCellFormat(format))
    XCTAssertEqual(shared, separate)
    XCTAssertNotEqual(shared, Cell(raw: "x"))
    XCTAssertNotEqual(shared, Cell(raw: "x", format: CellFormat()))
    XCTAssertTrue(Cell(raw: "", format: CellFormat()).isEmpty)
    XCTAssertFalse(shared.isEmpty)
  }

  func testCellIsSmallerThanItsFormat() {
    // Before Nov 28 a Cell held its format inline: 392 bytes.
    XCTAssertLessThan(MemoryLayout<Cell>.size, 80)
    XCTAssertGreaterThan(MemoryLayout<CellFormat>.size, 300)
  }

  func testXLSXCellsWithOneStyleShareOneFormat() throws {
    var bold = CellFormat()
    bold.bold = true
    bold.numberFormat = .percent
    var sheet = Sheet(name: "Sheet1")
    for row in 0..<50 {
      sheet.setCell(Cell(raw: "\(row)", format: bold), at: CellAddress(row: row, col: 0))
      sheet.setCell(Cell(raw: "x\(row)"), at: CellAddress(row: row, col: 1))
    }
    let data = try XLSXCodec.exportWorkbook(Workbook(sheets: [sheet]))
    let back = try XLSXCodec.importWorkbook(from: data)
    let column = (0..<50).compactMap {
      back.sheets.first?.cells[CellAddress(row: $0, col: 0)]?.sharedFormat
    }
    XCTAssertEqual(column.count, 50)
    XCTAssertEqual(column.first?.value.bold, true)
    XCTAssertTrue(column.allSatisfy { $0 === column.first })
  }
}
