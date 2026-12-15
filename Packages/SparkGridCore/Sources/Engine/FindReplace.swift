import Formula
import Foundation

/// Find and Replace's rules, shared by the Mac and iPad (moved from the Mac's view model, Nov 24,
/// so the two can't drift apart). A cell is found by the text it shows; Replace types the new
/// text in, changing a formula's own text when the query is in it.
public struct FindOptions: Equatable, Sendable {
  public var matchCase: Bool
  public var entireCell: Bool
  public var regularExpression: Bool

  public init(matchCase: Bool = false, entireCell: Bool = false, regularExpression: Bool = false) {
    self.matchCase = matchCase
    self.entireCell = entireCell
    self.regularExpression = regularExpression
  }
}

public enum FindReplace {
  /// The query as a pattern, or nil when Regular Expression is off or the pattern is unfinished.
  public static func regex(_ query: String, _ options: FindOptions) -> NSRegularExpression? {
    guard options.regularExpression, !query.isEmpty else { return nil }
    var pattern = query
    if options.entireCell { pattern = "^(?:" + pattern + ")$" }
    return try? NSRegularExpression(
      pattern: pattern, options: options.matchCase ? [] : [.caseInsensitive])
  }

  /// True when Regular Expression is on and the query is not a pattern yet (such as `(ab`).
  public static func patternIsInvalid(_ query: String, _ options: FindOptions) -> Bool {
    options.regularExpression && !query.isEmpty && regex(query, options) == nil
  }

  /// Whether a cell showing `text` is found.
  public static func matches(_ text: String, query: String, options: FindOptions) -> Bool {
    guard !query.isEmpty else { return false }
    if options.regularExpression {
      guard let regex = regex(query, options) else { return false }
      return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    if options.entireCell {
      return options.matchCase
        ? text == query : text.caseInsensitiveCompare(query) == .orderedSame
    }
    return options.matchCase
      ? text.contains(query) : text.range(of: query, options: .caseInsensitive) != nil
  }

  /// What to type into a found cell, or nil to leave it: a formula changes only when the query is
  /// in its own text (not just in its result); other cells change what they show.
  ///
  /// `plainAmount` says the cell shows its number as an amount (`CellFormat.showsPlainAmount`).
  /// Such a number is changed where it is stored when the query is in it, so 3.14159 shown as
  /// 3.14 becomes 4.14159, not 4.14, for 3 → 4, as other apps replace (round two, R1).
  public static func newEntry(
    raw: String, display: String, query: String, replacement: String, options: FindOptions,
    plainAmount: Bool = false
  ) -> String? {
    guard matches(display, query: query, options: options) else { return nil }
    if FormulaSyntax.isFormula(raw) {
      return replacing(in: raw, query: query, replacement: replacement, options: options)
    }
    if options.entireCell, !options.regularExpression { return replacement }
    if plainAmount, raw != display, Double(raw) != nil,
      let stored = replacing(in: raw, query: query, replacement: replacement, options: options)
    {
      return stored
    }
    return replacing(in: display, query: query, replacement: replacement, options: options)
  }

  /// `text` with every match of `query` replaced, or nil when there is none.
  public static func replacing(
    in text: String, query: String, replacement: String, options: FindOptions
  ) -> String? {
    guard !query.isEmpty else { return nil }
    if options.regularExpression {
      guard let regex = regex(query, options) else { return nil }
      let whole = NSRange(text.startIndex..., in: text)
      guard regex.firstMatch(in: text, range: whole) != nil else { return nil }
      return regex.stringByReplacingMatches(in: text, range: whole, withTemplate: replacement)
    }
    if options.matchCase {
      guard text.contains(query) else { return nil }
      return text.replacingOccurrences(of: query, with: replacement)
    }
    // Case-insensitive: walk once left to right. Never search again from the start, or a
    // replacement that still holds the query (a → aa) loops forever.
    var result = ""
    result.reserveCapacity(text.count)
    var searchStart = text.startIndex
    var replaced = false
    while searchStart < text.endIndex,
      let match = text.range(
        of: query, options: .caseInsensitive, range: searchStart..<text.endIndex)
    {
      result.append(contentsOf: text[searchStart..<match.lowerBound])
      result.append(replacement)
      searchStart = match.upperBound
      replaced = true
    }
    guard replaced else { return nil }
    result.append(contentsOf: text[searchStart..<text.endIndex])
    return result
  }
}
