import FileFormats
import Foundation
import GridCore
import Model
import NumberFormat
import XCTest

/// The byte-level CSV reader must give exactly the cells the text reader gives.
final class CSVByteImporterTests: XCTestCase {
  private func textPath(_ data: Data) -> [CellAddress: Cell] {
    CSVCodec.importCSV(CSVCodec.decodeText(from: data))
  }

  private func assertSame(
    _ data: Data, _ label: String, file: StaticString = #filePath, line: UInt = #line
  ) {
    let expected = textPath(data)
    let result = CSVCodec.importCSV(data: data)
    XCTAssertFalse(result.truncated, label, file: file, line: line)
    if result.cells != expected {
      let keys = Set(expected.keys).union(result.cells.keys).sorted {
        ($0.row, $0.col) < ($1.row, $1.col)
      }
      let differing = keys.filter { expected[$0] != result.cells[$0] }.prefix(3).map {
        "\($0.row),\($0.col): text \(String(reflecting: expected[$0]?.raw)) bytes \(String(reflecting: result.cells[$0]?.raw))"
      }
      XCTFail("\(label): \(differing.joined(separator: "; "))", file: file, line: line)
    }
  }

  func testHandWrittenCases() {
    let cases: [String] = [
      "", "a", "a,b,c", "a,b\nc,d", "a,b\r\nc,d\r\n", "a\rb\rc", "a\r\n\r\nb", "\n\n\na,b",
      "a,,b,,", ",,,\n,,,", "  a  ,\tb\t, c ", "\"a,b\",c", "\"a\"\"b\",c", "\"multi\nline\",x",
      "\"cr\r\nlf\",x", "\"lone\rcr\",x", "ab\"c,d\"e,f", "\"unterminated,a\nb", "\"\"", "\"\"\"\"",
      "a\"b", "x,\"", "12.5%,$1,234.56,$12,%", "$ 5, 5 %,-3%,$-2", "\u{00A0}a\u{00A0},\u{00A0}",
      "5%\u{00A0},\u{00A0}$3",
      "é,è;ê\të", "a;b;c\n1;2;3", "a\tb\tc\n1\t2\t3", "a,b;c;d", "a\tb,c\td", "\u{FEFF}a,b",
      "\u{FEFF}\u{FEFF}a", "a\u{2028}b,c\u{0085}d", "a\u{000B}b,\u{000C}c\u{000C}",
      "e\u{301},x", "a,\u{301}b", "\"\u{301}a\",b", "\u{0600},a", "a,b\u{200D}", "日本,語\n中,文",
      "😀,👍🏽,🇫🇷", "\0,a\0", "\"a\"\"\u{301}b\",c", "a;\u{301}b;c",
    ]
    for (index, text) in cases.enumerated() {
      assertSame(Data(text.utf8), "case \(index) \(String(reflecting: text))")
    }
  }

  func testOtherEncodingsMatch() {
    // UTF-16 with a BOM, Mac Roman, and bytes that are not UTF-8.
    var utf16 = Data([0xFF, 0xFE])
    utf16.append("a,b\nc,d".data(using: .utf16LittleEndian) ?? Data())
    assertSame(utf16, "utf16")
    assertSame(Data([0x61, 0x2C, 0x8E, 0x0A, 0x62]), "mac roman é")
    assertSame(Data([0x61, 0x2C, 0xC3, 0x28, 0x0A, 0x62]), "invalid utf8")
    assertSame(Data([0x61, 0x2C, 0xED, 0xA0, 0x80]), "surrogate")
  }

  func testSeededFuzzMatchesTheTextReader() {
    let alphabet = [
      "a", "b", ",", ",", "\"", "\"", "\n", "\r", "\r\n", "\t", ";", " ", " ", "é", "e\u{301}",
      "\u{00A0}", "%", "$", "1", "2", "0", ".", "-",
    ]
    var generator = SplitMix64(seed: 20_261_128)
    for round in 0..<4_000 {
      let length = Int(generator.next() % 40)
      var text = ""
      for _ in 0..<length {
        text += alphabet[Int(generator.next() % UInt64(alphabet.count))]
      }
      assertSame(Data(text.utf8), "round \(round) \(String(reflecting: text))")
    }
  }

  /// Rarer characters: ones that join a separator before or after them, other line and space
  /// characters, a BOM in the middle, emoji, and bytes that are not UTF-8.
  func testSeededFuzzWithJoiningAndOddCharacters() {
    let alphabet: [[UInt8]] =
      [
        "a", ",", ",", ";", "\t", "\"", "\"", "\n", "\r", " ", "%", "$", "7", "\u{301}", "\u{200D}",
        "\u{0600}", "\u{2028}", "\u{0085}", "\u{FEFF}", "\u{00A0}", "\u{3000}", "😀", "🏽", "日",
        "\u{000B}", "\u{0000}",
      ].map { Array($0.utf8) } + [[0xFF], [0xC3], [0x80], [0xE2, 0x82]]
    var generator = SplitMix64(seed: 7_202_611)
    for round in 0..<60_000 {
      let length = Int(generator.next() % 30)
      var bytes: [UInt8] = []
      for _ in 0..<length {
        bytes += alphabet[Int(generator.next() % UInt64(alphabet.count))]
      }
      assertSame(Data(bytes), "odd round \(round) \(bytes)")
    }
  }

  func testLongFirstLineStillPicksTheSameDelimiter() {
    // Past the 8,192 characters the text reader looks at, commas outnumber semicolons.
    let first = String(repeating: "x;", count: 5_000) + String(repeating: ",", count: 8_000)
    assertSame(Data((first + "\na,b;c").utf8), "long line")
    let late = String(repeating: "é", count: 9_000) + ",;;\nq;r"
    assertSame(Data(late.utf8), "late delimiters")
  }

  func testRowLimitTruncatesAndSaysSo() {
    var text = String(repeating: "1\n", count: CSVCodec.maxRows)
    var result = CSVCodec.importCSV(data: Data(text.utf8))
    XCTAssertFalse(result.truncated)
    XCTAssertEqual(result.cells.count, CSVCodec.maxRows)
    text += "\n\n,,\n"
    result = CSVCodec.importCSV(data: Data(text.utf8))
    XCTAssertFalse(result.truncated, "blank lines past the limit lose nothing")
    text += "lost"
    result = CSVCodec.importCSV(data: Data(text.utf8))
    XCTAssertTrue(result.truncated)
    XCTAssertEqual(result.rowsRead, CSVCodec.maxRows)
    XCTAssertEqual(result.cells.count, CSVCodec.maxRows)
  }

  func testColumnLimitTruncatesAndSaysSo() {
    let wide = String(repeating: ",", count: CSVCodec.maxColumns - 1) + "last,"
    var result = CSVCodec.importCSV(data: Data(wide.utf8))
    XCTAssertFalse(result.truncated)
    XCTAssertEqual(result.cells[CellAddress(row: 0, col: CSVCodec.maxColumns - 1)]?.raw, "last")
    result = CSVCodec.importCSV(data: Data((wide + "gone").utf8))
    XCTAssertTrue(result.truncated)
    XCTAssertEqual(result.cells.count, 1)
  }

  func testCallbacksReportChunksProgressAndCancel() {
    let text = (0..<20_000).map { "r\($0),\($0)%" }.joined(separator: "\n")
    var chunkRows: [Int] = []
    var lastProgress = 0
    let result = CSVCodec.importCSV(
      data: Data(text.utf8),
      callbacks: CSVImportCallbacks(
        progress: { done, total in
          XCTAssertLessThanOrEqual(done, total)
          lastProgress = done
        },
        chunk: { cells, rows in
          chunkRows.append(rows)
          XCTAssertEqual(cells.count, rows * 2)
        }))
    XCTAssertEqual(chunkRows, [1_000, 2_000, 4_000, 8_000, 16_000])
    XCTAssertEqual(lastProgress, text.utf8.count)
    XCTAssertEqual(result.cells.count, 40_000)
    XCTAssertEqual(result.cells[CellAddress(row: 7, col: 1)]?.format?.numberFormat, .percent)

    var asked = 0
    let stopped = CSVCodec.importCSV(
      data: Data(text.utf8),
      callbacks: CSVImportCallbacks(isCancelled: {
        asked += 1
        return asked >= 2
      }))
    XCTAssertTrue(stopped.cancelled)
    XCTAssertLessThan(stopped.cells.count, 40_000)
  }

  func testFormatsAreSharedAcrossCells() {
    let result = CSVCodec.importCSV(data: Data("1%,$2\n3%,$4".utf8))
    let first = result.cells[CellAddress(row: 0, col: 0)]?.sharedFormat
    XCTAssertNotNil(first)
    XCTAssertTrue(first === result.cells[CellAddress(row: 1, col: 0)]?.sharedFormat)
    XCTAssertTrue(
      result.cells[CellAddress(row: 0, col: 1)]?.sharedFormat
        === result.cells[CellAddress(row: 1, col: 1)]?.sharedFormat)
  }
}

private struct SplitMix64 {
  var state: UInt64
  init(seed: UInt64) { state = seed }
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var value = state
    value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
    return value ^ (value >> 31)
  }
}
