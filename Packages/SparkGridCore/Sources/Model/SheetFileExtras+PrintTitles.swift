import Foundation

/// Rows set to print at the top of every page (a file's `_xlnm.Print_Titles`, "Rows to repeat
/// at top" in other apps). Printing ignored them, so a long report's header printed on page 1
/// only (1.10 bug hunt round two, P2). Columns to repeat, which the same name can hold, are kept
/// as they were.
extension SheetFileExtras {
  static let printTitlesName = "_xlnm.Print_Titles"

  private var printTitlesKey: String? {
    builtInNames.keys.first { $0.caseInsensitiveCompare(Self.printTitlesName) == .orderedSame }
  }

  /// The parts of the name, such as `'Q3 Report'!$1:$2` and `'Q3 Report'!$A:$A`.
  private var printTitleParts: [String] {
    guard let key = printTitlesKey, var body = builtInNames[key] else { return [] }
    if body.hasPrefix("=") { body.removeFirst() }
    return Self.splitOutsideQuotes(body)
  }

  /// The rows to repeat, zero-based; nil when the sheet has none.
  public var printTitleRows: ClosedRange<Int>? {
    for part in printTitleParts {
      if let rows = Self.rowSpan(part) { return rows }
    }
    return nil
  }

  /// Sets or clears the rows to repeat, keeping any columns to repeat.
  public mutating func setPrintTitleRows(_ rows: ClosedRange<Int>?, sheetName: String) {
    var parts = printTitleParts.filter { Self.rowSpan($0) == nil }
    if let rows {
      let quoted = "'" + sheetName.replacingOccurrences(of: "'", with: "''") + "'"
      parts.insert("\(quoted)!$\(rows.lowerBound + 1):$\(rows.upperBound + 1)", at: 0)
    }
    let key = printTitlesKey ?? Self.printTitlesName
    builtInNames[key] = parts.isEmpty ? nil : parts.joined(separator: ",")
  }

  /// `Sheet!$3:$4` → rows 2...3. Nil for a column span or anything else.
  static func rowSpan(_ part: String) -> ClosedRange<Int>? {
    var text = Substring(part.trimmingCharacters(in: .whitespaces))
    if let bang = text.lastIndex(of: "!") { text = text[text.index(after: bang)...] }
    let ends = text.replacingOccurrences(of: "$", with: "").split(separator: ":")
    guard ends.count == 2, let first = Int(ends[0]), let last = Int(ends[1]), first >= 1,
      last >= first
    else { return nil }
    return (first - 1)...(last - 1)
  }

  /// Splits at commas that are not inside a quoted sheet name.
  static func splitOutsideQuotes(_ text: String) -> [String] {
    var parts: [String] = []
    var current = ""
    var quoted = false
    for character in text {
      if character == "'" { quoted.toggle() }
      if character == ",", !quoted {
        parts.append(current)
        current = ""
      } else {
        current.append(character)
      }
    }
    if !current.isEmpty { parts.append(current) }
    return parts
  }
}
