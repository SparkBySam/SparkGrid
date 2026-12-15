import Formula
import Foundation
import GridCore
import Model
import NumberFormat

public nonisolated enum CSVCodec {
  /// Parse CSV/TSV text into a sparse sheet cell map.
  public static func importCSV(_ text: String) -> [CellAddress: Cell] {
    var normalized = normalizeLineEndings(stripBOM(text))
    let delimiter: Character
    if let named = separatorLine(normalized.utf8) {
      // The `sep=` line names the separator and is not part of the data.
      delimiter = Character(Unicode.Scalar(named.delimiter))
      normalized = String(normalized.utf8.dropFirst(named.length)) ?? ""
    } else {
      delimiter = detectDelimiter(in: normalized)
    }
    var cells: [CellAddress: Cell] = [:]
    let rows = parseRows(from: normalized, delimiter: delimiter)
    for (rowIndex, fields) in rows.enumerated() {
      for (colIndex, field) in fields.enumerated() {
        let value = field.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { continue }
        var cell = Cell(raw: value)
        if isZeroLedDigits(value) {
          cell.isText = true
        } else if let negative = accountingNegative(value) {
          cell = Cell(raw: negative.raw)
          if negative.currency { cell.format = inferredFormat(for: "$0") }
        } else if let format = inferredFormat(for: value) {
          cell.format = format
        } else if let date = inferredDate(value) {
          cell = Cell(raw: date.raw)
          cell.format = date.format
        } else if value.utf8.count != field.utf8.count {
          cell = Cell(raw: keptText(field, trimmed: value))
        }
        cells[CellAddress(row: rowIndex, col: colIndex)] = cell
      }
    }
    return cells
  }

  /// What a field with spaces at its ends is kept as: text keeps its spaces, so opening and
  /// saving a CSV leaves " Acme Corp " as it was (1.10 bug hunt, Dec 8). Numbers, TRUE and FALSE,
  /// errors and formulas are read without them, as before.
  static func keptText(_ field: String, trimmed: String) -> String {
    guard !trimmed.hasPrefix("=") else { return trimmed }
    if case .string = CellValue.fromLiteralRaw(trimmed) { return field }
    return trimmed
  }

  /// Digits that start with a zero, such as the ID 00123 or the ZIP code 02139: kept as text
  /// with their zeros, so opening and saving a CSV leaves them as they were. They opened as 123
  /// and 2139 (1.10 bug hunt round two, Dec 8). A lone 0 is a number.
  static func isZeroLedDigits(_ value: String) -> Bool {
    let bytes = value.utf8
    guard bytes.count >= 2, bytes.first == 48 else { return false }
    return bytes.allSatisfy { $0 >= 48 && $0 <= 57 }
  }

  /// An amount in brackets, as accounting exports write a negative: "(45.00)" is -45 and
  /// "($1,234.50)" is -1234.5 shown as currency. They opened as text (1.10 bug hunt round two,
  /// Dec 8). Gives the number's text and whether it had a dollar sign.
  static func accountingNegative(_ value: String) -> (raw: String, currency: Bool)? {
    guard value.utf8.first == 40, value.utf8.last == 41, value.utf8.count >= 3 else { return nil }
    var inner = value.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
    let currency = inner.hasPrefix("$")
    if currency { inner.removeFirst() }
    guard let first = inner.unicodeScalars.first, first == "." || ("0"..."9").contains(first),
      inner.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) || $0 == "," || $0 == "." }),
      let number = CellValue.numberReadingGroupCommas(inner), number.isFinite
    else { return nil }
    if number == 0 { return ("0", currency) }
    return ("-" + inner.replacingOccurrences(of: ",", with: ""), currency)
  }

  /// Detect simple typed literals so display matches what the formula bar shows (e.g. `12.5%`).
  static func inferredFormat(for value: String) -> CellFormat? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasSuffix("%"),
      Double(
        String(trimmed.dropLast())
          .trimmingCharacters(in: .whitespaces)
          .replacingOccurrences(of: ",", with: "")
      ) != nil
    {
      var format = CellFormat()
      format.numberFormat = .percent
      format.decimalPlaces = 2
      return format
    }
    if trimmed.hasPrefix("$"),
      Double(String(trimmed.dropFirst()).replacingOccurrences(of: ",", with: "")) != nil
    {
      var format = CellFormat()
      format.numberFormat = .currency
      format.decimalPlaces = 2
      return format
    }
    return nil
  }

  /// A date in a CSV (`2026-11-03`, `11/04/2026`, `Nov 6 2026`) is read as typing reads one: a
  /// date serial with a date format, so it sorts and adds as a date. CSV dates opened as text
  /// (1.10 bug hunt, Dec 8). The format shows it as the file wrote it.
  /// Slash dates read in the region's order: `05/04/2026` is 5 April on a French or UK Mac.
  /// Always month first, it opened as 4 May there (Dec 14).
  static func inferredDate(
    _ value: String, dayFirst: Bool = ColumnFilterRules.regionWritesDayFirst
  ) -> (raw: String, format: CellFormat)? {
    // Most fields are not dates: skip the date readers unless the field starts like one.
    guard let first = value.unicodeScalars.first, value.utf8.count >= 6, value.utf8.count <= 20,
      CharacterSet.decimalDigits.contains(first) || CharacterSet.letters.contains(first),
      Double(value) == nil, let reading = ColumnFilterRules.dateReading(value, dayFirst: dayFirst),
      reading.serial >= 1
    else { return nil }
    var format = CellFormat()
    format.numberFormat = .date
    format.formatCode = reading.formatCode
    return (String(Int(reading.serial)), format)
  }

  /// A cell as a CSV holds it. A date is written as shown (`2026-11-03`), as other apps save
  /// one; its serial (46329) meant nothing in the file (1.10 bug hunt, Dec 8).
  ///
  /// A formula is written as its result, as other apps save a CSV: the formula meant nothing
  /// there, and a defined name in it read as #NAME? (1.10 bug hunt round two, C1). The result is
  /// the one a save stamps on the cell (`FormulaCacheWriter.prepare`); a cell with none keeps its
  /// formula.
  static func savedText(_ cell: Cell) -> String {
    if FormulaSyntax.isFormula(cell.raw) {
      guard let result = cell.importedFormulaResult else { return cell.raw }
      switch cell.importedFormulaValueType {
      case .boolean: return result == "1" || result.uppercased() == "TRUE" ? "TRUE" : "FALSE"
      case .number:
        guard let number = Double(result) else { return result }
        return dateText(number, format: cell.format) ?? CellValue.number(number).displayString
      default: return result
      }
    }
    guard let serial = Double(cell.raw), let shown = dateText(serial, format: cell.format) else {
      return cell.raw
    }
    return shown
  }

  /// `serial` as its date format shows it, or nil when the cell does not show a date.
  private static func dateText(_ serial: Double, format: CellFormat?) -> String? {
    guard let format, format.showsDate,
      case .text(let shown) = ExcelFormatCode.render(
        serial, code: format.viewerFormatCode, fractionDigits: nil)
    else { return nil }
    return shown
  }

  /// Export the active sheet to CSV text. Pass a sheet from `FormulaCacheWriter.prepare` so
  /// formulas are written as their results.
  public static func exportCSV(from sheet: Sheet) -> String {
    savedRows(of: sheet).map { $0.map(escapeField).joined(separator: ",") }
      .joined(separator: "\n")
  }

  /// Tab-separated text of each cell's value (a formula's result), for Save As › Tab-Separated Text. A tab,
  /// return or quote in a cell puts the field in quotes, as other apps read it.
  public static func exportTSV(from sheet: Sheet) -> String {
    savedRows(of: sheet).map { row in
      row.map { value -> String in
        guard value.contains(where: { $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\"" })
        else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
      }.joined(separator: "\t")
    }.joined(separator: "\n")
  }

  /// Each row's saved text, without the empty rows and columns past the last one with text. A
  /// cell with only formatting (a blank row sorted to the bottom) counts as populated, which
  /// ended a saved CSV with a line of commas (1.10 bug hunt, Dec 8).
  static func savedRows(of sheet: Sheet) -> [[String]] {
    let maxRow = sheet.maxPopulatedRow
    let maxCol = sheet.maxPopulatedColumn
    guard maxRow >= 0, maxCol >= 0 else { return [] }
    var rows: [[String]] = []
    rows.reserveCapacity(maxRow + 1)
    var lastRow = -1
    var lastCol = -1
    for row in 0...maxRow {
      var fields: [String] = []
      fields.reserveCapacity(maxCol + 1)
      for col in 0...maxCol {
        let text = savedText(sheet.cell(at: CellAddress(row: row, col: col)))
        if !text.isEmpty {
          lastRow = row
          lastCol = max(lastCol, col)
        }
        fields.append(text)
      }
      rows.append(fields)
    }
    guard lastRow >= 0 else { return [] }
    return rows[0...lastRow].map { Array($0[0...lastCol]) }
  }

  /// CSV text from rows of text as given, such as each cell as it is shown.
  public static func exportCSV(rows: [[String]]) -> String {
    rows.map { $0.map(escapeField).joined(separator: ",") }.joined(separator: "\n")
  }

  // MARK: - Parsing

  private static func stripBOM(_ text: String) -> String {
    guard text.first == "\u{FEFF}" else { return text }
    return String(text.dropFirst())
  }

  /// Excel and many exports use CRLF; Swift can treat `\r\n` as one Character that is not `==` to `\r` or `\n`.
  static func normalizeLineEndings(_ text: String) -> String {
    text
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
  }

  /// A first line of `sep=;` (any case, quoted or not) names the file's separator, as some
  /// spreadsheet exports write it. Gives the separator and the line's length in bytes with its
  /// line end; nil when the file does not start with one. CSVs with this line opened with
  /// "sep=;" in A1 and the wrong columns (1.10 bug hunt round two, Dec 8).
  static func separatorLine<Bytes: Sequence<UInt8>>(_ bytes: Bytes) -> (
    delimiter: UInt8, length: Int
  )? {
    var head: [UInt8] = []
    for byte in bytes.prefix(16) { head.append(byte) }
    var index = 0
    let quoted = head.first == 34
    if quoted { index += 1 }
    let word: [UInt8] = [115, 101, 112, 61]  // "sep="
    guard head.count >= index + 5 else { return nil }
    for (offset, letter) in word.enumerated() where head[index + offset] | 0x20 != letter | 0x20 {
      return nil
    }
    index += 4
    let symbol = head[index]
    // A tab or a printable mark; not a letter, digit, space or quote, which the reader can't
    // split on.
    let usable =
      symbol == 9
      || (symbol > 32 && symbol < 127 && symbol != 34
        && !(48...57).contains(symbol) && !(65...90).contains(symbol)
        && !(97...122).contains(symbol))
    guard usable else { return nil }
    index += 1
    if quoted {
      guard index < head.count, head[index] == 34 else { return nil }
      index += 1
    }
    if index == head.count { return (symbol, index) }
    switch head[index] {
    case 10: return (symbol, index + 1)
    case 13: return (symbol, index + (index + 1 < head.count && head[index + 1] == 10 ? 2 : 1))
    default: return nil
    }
  }

  static func detectDelimiter(in text: String) -> Character {
    let sample = text.prefix(8_192)
    let firstLine =
      sample.split(whereSeparator: \.isNewline).first.map(String.init) ?? String(sample)
    let commaCount = firstLine.filter { $0 == "," }.count
    let tabCount = firstLine.filter { $0 == "\t" }.count
    let semicolonCount = firstLine.filter { $0 == ";" }.count
    if tabCount > commaCount && tabCount > semicolonCount { return "\t" }
    if semicolonCount > commaCount { return ";" }
    return ","
  }

  private static func parseRows(from text: String, delimiter: Character) -> [[String]] {
    var rows: [[String]] = []
    var currentRow: [String] = []
    var currentField = ""
    var inQuotes = false
    var index = text.startIndex

    func finishField() {
      currentRow.append(currentField)
      currentField = ""
    }

    func finishRow() {
      finishField()
      if !currentRow.isEmpty {
        rows.append(currentRow)
      }
      currentRow = []
    }

    while index < text.endIndex {
      let char = text[index]

      if inQuotes {
        if char == "\"" {
          let next = text.index(after: index)
          if next < text.endIndex, text[next] == "\"" {
            currentField.append("\"")
            index = next
          } else {
            inQuotes = false
          }
        } else {
          currentField.append(char)
        }
      } else if char == "\"" {
        inQuotes = true
      } else if char == delimiter {
        finishField()
      } else if char == "\n" {
        finishRow()
      } else {
        currentField.append(char)
      }

      index = text.index(after: index)
    }

    if inQuotes {
      finishField()
    }
    if !currentField.isEmpty || !currentRow.isEmpty {
      finishField()
      if !currentRow.isEmpty {
        rows.append(currentRow)
      }
    }

    return rows
  }

  private static func escapeField(_ value: String) -> String {
    let needsQuotes =
      value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r")
    guard needsQuotes else { return value }
    return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
  }
}
