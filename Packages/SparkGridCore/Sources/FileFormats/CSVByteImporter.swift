import Foundation
import GridCore
import Model
import NumberFormat

/// What a CSV import read.
public nonisolated struct CSVImportResult: Sendable {
  public var cells: [CellAddress: Cell]
  /// Rows read, blank ones included (the last row number plus one).
  public var rowsRead: Int
  /// The file had more rows or columns than a sheet holds, and only the first ones were read.
  public var truncated: Bool
  /// `isCancelled` said yes; `cells` is what was read until then.
  public var cancelled: Bool

  public init(cells: [CellAddress: Cell], rowsRead: Int, truncated: Bool, cancelled: Bool) {
    self.cells = cells
    self.rowsRead = rowsRead
    self.truncated = truncated
    self.cancelled = cancelled
  }
}

/// Callbacks for a long CSV import. All are called on the importing thread.
public nonisolated struct CSVImportCallbacks {
  /// Bytes read so far and the file's size.
  public var progress: ((_ done: Int, _ total: Int) -> Void)?
  /// The cells read so far and the rows they cover: first after `firstChunkRows` rows, then
  /// each time the row count doubles, up to `lastChunkRows`. Each is a copy sized to what was
  /// read (the importer's own table is sized for the whole file, so sharing it would make the
  /// next added cell copy all of that); doubling and stopping at `lastChunkRows` keep the
  /// copies to a few screens' worth rather than a second copy of a big file.
  public var chunk: ((_ cells: [CellAddress: Cell], _ rows: Int) -> Void)?
  public var firstChunkRows: Int
  public var lastChunkRows: Int
  /// Asked every few thousand rows; yes stops the import.
  public var isCancelled: (() -> Bool)?

  public init(
    progress: ((Int, Int) -> Void)? = nil,
    chunk: (([CellAddress: Cell], Int) -> Void)? = nil,
    firstChunkRows: Int = 1_000,
    lastChunkRows: Int = 65_536,
    isCancelled: (() -> Bool)? = nil
  ) {
    self.progress = progress
    self.chunk = chunk
    self.firstChunkRows = firstChunkRows
    self.lastChunkRows = lastChunkRows
    self.isCancelled = isCancelled
  }
}

extension CSVCodec {
  /// Most rows a CSV fills: a sheet's row limit.
  public static let maxRows = InputBounds.maxStructureCount
  /// Most columns a CSV fills: a sheet's column limit (XFD).
  public static let maxColumns = 16_384

  /// Reads a CSV or tab-separated file straight from its bytes, mapped rather than copied into
  /// memory. Gives the same cells as `importCSV(_:)` on the decoded text (`CSVByteImporterTests`),
  /// stopping at a sheet's row and column limits.
  public static func importCSV(
    contentsOf url: URL, callbacks: CSVImportCallbacks = CSVImportCallbacks()
  ) throws -> CSVImportResult {
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    return importCSV(data: data, callbacks: callbacks)
  }

  /// `importCSV(contentsOf:)` for bytes already in memory.
  public static func importCSV(
    data: Data, callbacks: CSVImportCallbacks = CSVImportCallbacks()
  ) -> CSVImportResult {
    let fast: CSVImportResult? = data.withUnsafeBytes { raw in
      guard let base = raw.bindMemory(to: UInt8.self).baseAddress, raw.count > 0 else {
        return CSVImportResult(cells: [:], rowsRead: 0, truncated: false, cancelled: false)
      }
      var parser = CSVByteParser(bytes: base, count: raw.count, callbacks: callbacks)
      return parser.run()
    }
    if let fast { return fast }
    // Text the byte reader leaves to the text path: not UTF-8, UTF-16, or a separator joined
    // to an accent. Decoded and read as before, then held to the same limits.
    let cells = importCSV(decodeText(from: data))
    callbacks.progress?(data.count, data.count)
    return capped(cells)
  }

  /// The text of a CSV's bytes: UTF-8, else UTF-16, else Mac Roman, as files have always opened.
  public static func decodeText(from data: Data) -> String {
    if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
    if let utf16 = String(data: data, encoding: .utf16) { return utf16 }
    if let macRoman = String(data: data, encoding: .macOSRoman) { return macRoman }
    return String(decoding: data, as: UTF8.self)
  }

  static func capped(_ cells: [CellAddress: Cell]) -> CSVImportResult {
    var kept = cells
    var truncated = false
    var lastRow = -1
    for address in cells.keys {
      if address.row >= maxRows || address.col >= maxColumns {
        kept[address] = nil
        truncated = true
      } else {
        lastRow = max(lastRow, address.row)
      }
    }
    return CSVImportResult(
      cells: kept, rowsRead: lastRow + 1, truncated: truncated, cancelled: false)
  }
}

/// The byte-level CSV reader. Nil from `run()` means the bytes need the text path.
nonisolated struct CSVByteParser {
  let bytes: UnsafePointer<UInt8>
  let count: Int
  let callbacks: CSVImportCallbacks

  private var cells: [CellAddress: Cell] = [:]
  private var delimiter: UInt8 = 44
  private var field: [UInt8] = []
  /// Accent checks already made: a scalar and whether it joins a separator or quote before it.
  private var joinsAfter: [UInt32: Bool] = [:]
  private var joinsBefore: [UInt32: Bool] = [:]
  private let percentFormat: SharedCellFormat
  private let currencyFormat: SharedCellFormat
  /// One shared format per date format code met, such as `yyyy-mm-dd`.
  private var dateFormats: [String: SharedCellFormat] = [:]

  /// ASCII bytes `trimmingCharacters(in: .whitespacesAndNewlines)` removes: tab to return, space.
  @inline(__always) private static func isTrimmed(_ byte: UInt8) -> Bool {
    byte == 32 || (byte >= 9 && byte <= 13)
  }

  init(bytes: UnsafePointer<UInt8>, count: Int, callbacks: CSVImportCallbacks) {
    self.bytes = bytes
    self.count = count
    self.callbacks = callbacks
    var percent = CellFormat()
    percent.numberFormat = .percent
    percent.decimalPlaces = 2
    var currency = CellFormat()
    currency.numberFormat = .currency
    currency.decimalPlaces = 2
    percentFormat = SharedCellFormat.intern(percent)
    currencyFormat = SharedCellFormat.intern(currency)
  }

  mutating func run() -> CSVImportResult? {
    // UTF-16 text goes to the text path.
    if count >= 2, (bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF)
    {
      return nil
    }
    var index = 0
    if count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
      index = 3
      // A BOM with an accent joined to it is not stripped by the text path.
      if index < count, bytes[index] >= 0xC0 { return nil }
    }
    if let named = CSVCodec.separatorLine(
      UnsafeBufferPointer(start: bytes + index, count: min(16, count - index)))
    {
      // The `sep=` line names the separator and is not part of the data.
      delimiter = named.delimiter
      index += named.length
    } else {
      guard let detected = detectDelimiter(from: index) else { return nil }
      delimiter = detected
    }
    cells.reserveCapacity(estimatedCells(from: index))
    return parse(from: index)
  }

  // MARK: - Setup

  /// The text path's own delimiter rule, run on the start of the file. Nil when the start is not
  /// UTF-8.
  private func detectDelimiter(from start: Int) -> UInt8? {
    var length = 65_536
    while true {
      var end = min(count, start + length)
      // Don't cut a character in two.
      while end < count, end > start, bytes[end] & 0xC0 == 0x80 { end -= 1 }
      guard
        let text = String(
          checkedUTF8: UnsafeBufferPointer(start: bytes + start, count: end - start))
      else { return nil }
      // The text path looks at the first 8,192 characters; make sure they are all here.
      if end == count || text.count > 8_300 {
        switch CSVCodec.detectDelimiter(in: CSVCodec.normalizeLineEndings(text)) {
        case "\t": return 9
        case ";": return 59
        default: return 44
        }
      }
      length *= 4
    }
  }

  /// A guess at the cell count from the first 64 KB, so the table is sized once.
  private func estimatedCells(from start: Int) -> Int {
    let sample = min(count - start, 65_536)
    guard sample > 0 else { return 0 }
    var fields = 0
    var rows = 0
    for offset in start..<(start + sample) {
      let byte = bytes[offset]
      if byte == delimiter {
        fields += 1
      } else if byte == 10 {
        fields += 1
        rows += 1
      }
    }
    guard rows > 0 else { return 1_024 }
    let perRow = Double(fields) / Double(rows)
    let rowsGuess = min(Double(count) / Double(sample) * Double(rows), Double(CSVCodec.maxRows))
    let guess = perRow * rowsGuess * 1.05
    // A cell takes at least two bytes (a character and a separator), and the table is never
    // sized past 16 million cells up front; it grows past that if the file needs it.
    return Int(min(guess, Double(count / 2), 16_000_000))
  }

  // MARK: - Parsing

  private mutating func parse(from start: Int) -> CSVImportResult? {
    var index = start
    var row = 0
    var col = 0
    var inQuotes = false
    /// Where the field's bytes start. Once a quote turns up, the field is copied into `field`
    /// (`usesBuffer`), since quotes and line endings inside them change its bytes.
    var runStart = index
    var usesBuffer = false
    var nextChunkRow = max(1, callbacks.firstChunkRows)
    var nextCheckRow = 4_096
    var truncated = false
    field.removeAll(keepingCapacity: true)

    while index < count {
      let byte = bytes[index]
      if inQuotes {
        if byte == 34 {
          if needsJoinCheck(at: index), joinsNeighbor(at: index) { return nil }
          if index + 1 < count, bytes[index + 1] == 34 {
            if needsJoinCheck(at: index + 1), joinsNeighbor(at: index + 1) { return nil }
            field.append(34)
            index += 2
            continue
          }
          inQuotes = false
          index += 1
          continue
        }
        if byte == 13 {
          if returnJoinsNext(at: index) { return nil }
          field.append(10)
          index += (index + 1 < count && bytes[index + 1] == 10) ? 2 : 1
          continue
        }
        field.append(byte)
        index += 1
        continue
      }
      switch byte {
      case 34:
        if needsJoinCheck(at: index), joinsNeighbor(at: index) { return nil }
        if !usesBuffer {
          field.removeAll(keepingCapacity: true)
          field.append(
            contentsOf: UnsafeBufferPointer(start: bytes + runStart, count: index - runStart))
          usesBuffer = true
        }
        inQuotes = true
        index += 1
      case delimiter:
        if delimiter != 9, needsJoinCheck(at: index), joinsNeighbor(at: index) { return nil }
        guard emit(row: row, col: col, end: index, runStart: runStart, usesBuffer: usesBuffer)
        else { return nil }
        col += 1
        index += 1
        runStart = index
        usesBuffer = false
        field.removeAll(keepingCapacity: true)
      case 10, 13:
        if byte == 13, returnJoinsNext(at: index) { return nil }
        guard emit(row: row, col: col, end: index, runStart: runStart, usesBuffer: usesBuffer)
        else { return nil }
        index += (byte == 13 && index + 1 < count && bytes[index + 1] == 10) ? 2 : 1
        row += 1
        col = 0
        runStart = index
        usesBuffer = false
        field.removeAll(keepingCapacity: true)
        if row >= CSVCodec.maxRows {
          if hasContent(from: index) { truncated = true }
          return finish(rows: row, truncated: truncated, cancelled: false)
        }
        if row >= nextCheckRow {
          nextCheckRow = row + 4_096
          callbacks.progress?(index, count)
          if callbacks.isCancelled?() == true {
            return finish(rows: row, truncated: truncated, cancelled: true)
          }
        }
        if row >= nextChunkRow, row <= callbacks.lastChunkRows, let chunk = callbacks.chunk {
          nextChunkRow = row * 2
          var early = [CellAddress: Cell](minimumCapacity: cells.count)
          for (address, cell) in cells { early[address] = cell }
          chunk(early, row)
        }
      default:
        if usesBuffer { field.append(byte) }
        index += 1
      }
    }
    // The last field, even inside an unfinished quote, as the text path ends.
    guard emit(row: row, col: col, end: count, runStart: runStart, usesBuffer: usesBuffer)
    else { return nil }
    return finish(rows: start < count ? row + 1 : 0, truncated: truncated, cancelled: false)
  }

  private var emittedPastLimit = false

  private func finish(rows: Int, truncated: Bool, cancelled: Bool) -> CSVImportResult {
    callbacks.progress?(count, count)
    return CSVImportResult(
      cells: cells, rowsRead: rows, truncated: truncated || emittedPastLimit, cancelled: cancelled)
  }

  /// True when something other than blank lines and empty fields follows `index`.
  private func hasContent(from index: Int) -> Bool {
    var offset = index
    while offset < count {
      let byte = bytes[offset]
      if !(Self.isTrimmed(byte) || byte == delimiter) { return true }
      offset += 1
    }
    return false
  }

  // MARK: - Fields

  /// Adds the field ending at `end` as a cell. False when its bytes need the text path.
  private mutating func emit(row: Int, col: Int, end: Int, runStart: Int, usesBuffer: Bool) -> Bool
  {
    if usesBuffer {
      return field.withUnsafeBufferPointer { buffer in
        guard let base = buffer.baseAddress else { return true }
        return add(base, buffer.count, row: row, col: col)
      }
    }
    return add(bytes + runStart, end - runStart, row: row, col: col)
  }

  private mutating func add(_ start: UnsafePointer<UInt8>, _ length: Int, row: Int, col: Int)
    -> Bool
  {
    var lower = 0
    var upper = length
    while lower < upper, Self.isTrimmed(start[lower]) { lower += 1 }
    while upper > lower, Self.isTrimmed(start[upper - 1]) { upper -= 1 }
    guard lower < upper else { return true }
    let slice = UnsafeBufferPointer(start: start + lower, count: upper - lower)
    var ascii = true
    for byte in slice where byte >= 0x80 {
      ascii = false
      break
    }
    let value: String
    if ascii {
      value = String(decoding: slice, as: UTF8.self)
    } else {
      guard let text = String(checkedUTF8: slice) else { return false }
      if slice[0] >= 0x80 || slice[slice.count - 1] >= 0x80 {
        value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return true }
      } else {
        value = text
      }
    }
    if col >= CSVCodec.maxColumns {
      emittedPastLimit = true
      return true
    }
    if value.utf8.first == 48, CSVCodec.isZeroLedDigits(value) {
      var cell = Cell(raw: value)
      cell.isText = true
      cells[CellAddress(row: row, col: col)] = cell
      return true
    }
    if value.utf8.first == 40, let negative = CSVCodec.accountingNegative(value) {
      cells[CellAddress(row: row, col: col)] = Cell(
        raw: negative.raw, sharedFormat: negative.currency ? currencyFormat : nil)
      return true
    }
    var format: SharedCellFormat?
    // Checked on the trimmed text: a no-break space after "5%" is trimmed off too.
    if value.utf8.last == 37 || value.utf8.first == 36,
      let inferred = CSVCodec.inferredFormat(for: value)
    {
      format = inferred.numberFormat == .percent ? percentFormat : currencyFormat
    } else if let date = CSVCodec.inferredDate(value) {
      let code = date.format.formatCode ?? ""
      let shared = dateFormats[code] ?? SharedCellFormat.intern(date.format)
      dateFormats[code] = shared
      cells[CellAddress(row: row, col: col)] = Cell(raw: date.raw, sharedFormat: shared)
      return true
    }
    var raw = value
    if format == nil, lower > 0 || upper < length || value.utf8.count != slice.count,
      let field = String(checkedUTF8: UnsafeBufferPointer(start: start, count: length))
    {
      // Text keeps the spaces at its ends, as `CSVCodec.importCSV` does.
      raw = CSVCodec.keptText(field, trimmed: value)
    }
    cells[CellAddress(row: row, col: col)] = Cell(raw: raw, sharedFormat: format)
    return true
  }

  // MARK: - Accents next to separators

  /// A comma, semicolon or quote with a byte of a non-ASCII character just before or after it.
  @inline(__always) private func needsJoinCheck(at index: Int) -> Bool {
    (index + 1 < count && bytes[index + 1] >= 0xC0) || (index > 0 && bytes[index - 1] >= 0x80)
  }

  /// A return (or return and line feed) with a non-ASCII character right after it. The text
  /// reader turns returns into line feeds with a search that skips a return an accent is
  /// joined to, so such a return stays in the text; the text reader takes these files.
  @inline(__always) private func returnJoinsNext(at index: Int) -> Bool {
    var next = index + 1
    if next < count, bytes[next] == 10 { next += 1 }
    return next < count && bytes[next] >= 0xC0
  }

  /// Whether the character after `index` is an accent that joins it, or the one before is a
  /// character that joins what follows. The text path reads such a pair as one character, not
  /// a separator.
  private mutating func joinsNeighbor(at index: Int) -> Bool {
    let symbol = Character(Unicode.Scalar(bytes[index]))
    if index + 1 < count, bytes[index + 1] >= 0xC0, let next = scalar(startingAt: index + 1) {
      if let known = joinsAfter[next.value] {
        if known { return true }
      } else {
        var text = String(symbol)
        text.unicodeScalars.append(next)
        let joins = text.count == 1
        joinsAfter[next.value] = joins
        if joins { return true }
      }
    }
    if index > 0, bytes[index - 1] >= 0x80, let previous = scalar(endingBefore: index) {
      if let known = joinsBefore[previous.value] { return known }
      var text = String(Character(previous))
      text.append(symbol)
      let joins = text.count == 1
      joinsBefore[previous.value] = joins
      return joins
    }
    return false
  }

  private func scalar(startingAt index: Int) -> Unicode.Scalar? {
    let lead = bytes[index]
    let length = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : 2
    guard index + length <= count else { return nil }
    let text = String(checkedUTF8: UnsafeBufferPointer(start: bytes + index, count: length))
    return text?.unicodeScalars.first
  }

  private func scalar(endingBefore index: Int) -> Unicode.Scalar? {
    var start = index - 1
    while start > 0, index - start < 4, bytes[start] & 0xC0 == 0x80 { start -= 1 }
    let text = String(checkedUTF8: UnsafeBufferPointer(start: bytes + start, count: index - start))
    return text?.unicodeScalars.last
  }
}

extension String {
  /// `String(checkedUTF8:as:)` for macOS 14: nil when the bytes are not UTF-8.
  fileprivate init?(checkedUTF8 buffer: UnsafeBufferPointer<UInt8>) {
    let text = String(decoding: buffer, as: UTF8.self)
    guard text.utf8.elementsEqual(buffer) else { return nil }
    self = text
  }
}
