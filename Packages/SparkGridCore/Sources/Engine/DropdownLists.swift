import FileFormats
import Foundation
import GridCore
import Model

/// Making and removing dropdown lists (list data validation), shared by the Mac and iPad (moved
/// from the Mac's view model, Nov 24, so the two write lists the same way).
public enum DropdownLists {
  /// Where a list's choices come from.
  public enum Source: Equatable, Sendable {
    /// Choices typed in, saved in the file as `"Open,Won,Lost"`.
    case items([String])
    /// Cells holding the choices, such as `$F$2:$F$9` or `Lists!$A$1:$A$5`, or a defined name.
    case cells(String)
  }

  /// Other spreadsheet apps reject a typed-in list longer than this, so it isn't saved.
  public static let inlineListLimit = 255

  /// Typed choices, one per line, without blank lines and outer spaces.
  public static func items(fromLines text: String) -> [String] {
    text.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }

  /// True when typed choices are too long to save in the file.
  public static func isTooLong(_ items: [String]) -> Bool {
    items.joined(separator: ",").count > inlineListLimit
  }

  /// The source a list rule uses, for a dialog to start from.
  public static func source(of rule: DataValidationRule) -> Source? {
    guard rule.isList else { return nil }
    if let items = rule.inlineListItems { return .items(items) }
    return rule.listSourceFormula.map { .cells($0) }
  }

  /// A list rule over `ranges`, or nil when the source holds nothing.
  public static func rule(_ source: Source, over ranges: [CellRange]) -> DataValidationRule? {
    let formula: String
    switch source {
    case .items(let items):
      let cleaned = items.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      guard !cleaned.isEmpty else { return nil }
      // The file format keeps an inline list in one quoted string, comma separated.
      let joined = cleaned.map { $0.replacingOccurrences(of: ",", with: " ") }.joined(
        separator: ",")
      formula = "\"" + joined.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    case .cells(let reference):
      var text = reference.trimmingCharacters(in: .whitespacesAndNewlines)
      if text.hasPrefix("=") { text.removeFirst() }
      guard !text.isEmpty else { return nil }
      formula = text
    }
    return DataValidationRule(
      ranges: ranges,
      attributes: #"type="list" allowBlank="1" showErrorMessage="1""#,
      body: "<formula1>\(XLSXCodec.escapeXML(formula))</formula1>")
  }

  /// `rules` with the list from `source` on `ranges`, replacing any list there before. Nil when
  /// the source holds nothing.
  public static func setting(
    _ source: Source, on ranges: [CellRange], in rules: [DataValidationRule]
  ) -> [DataValidationRule]? {
    guard let rule = rule(source, over: ranges) else { return nil }
    return removingLists(from: rules, in: ranges) + [rule]
  }

  /// List rules with `ranges` cut out of them. Other kinds of rule are left alone.
  public static func removingLists(from rules: [DataValidationRule], in ranges: [CellRange])
    -> [DataValidationRule]
  {
    removing(from: rules, in: ranges) { $0.isList }
  }

  /// Every rule with `ranges` cut out of it.
  public static func removingRules(from rules: [DataValidationRule], in ranges: [CellRange])
    -> [DataValidationRule]
  {
    removing(from: rules, in: ranges) { _ in true }
  }

  private static func removing(
    from rules: [DataValidationRule], in ranges: [CellRange],
    where cuts: (DataValidationRule) -> Bool
  ) -> [DataValidationRule] {
    rules.compactMap { rule in
      guard cuts(rule) else { return rule }
      var kept = rule.ranges
      for cut in ranges {
        kept = kept.flatMap { subtract(cut, from: $0) }
      }
      guard !kept.isEmpty else { return nil }
      var next = rule
      next.ranges = kept
      return next
    }
  }

  /// `range` without the cells of `cut`, as up to four rectangles.
  public static func subtract(_ cut: CellRange, from range: CellRange) -> [CellRange] {
    let r = range.normalized
    let c = cut.normalized
    let top = max(r.minRow, c.minRow)
    let bottom = min(r.maxRow, c.maxRow)
    let left = max(r.minCol, c.minCol)
    let right = min(r.maxCol, c.maxCol)
    guard top <= bottom, left <= right else { return [range] }
    func rect(_ r0: Int, _ c0: Int, _ r1: Int, _ c1: Int) -> CellRange? {
      guard r0 <= r1, c0 <= c1 else { return nil }
      return CellRange(start: CellAddress(row: r0, col: c0), end: CellAddress(row: r1, col: c1))
    }
    return [
      rect(r.minRow, r.minCol, top - 1, r.maxCol),
      rect(bottom + 1, r.minCol, r.maxRow, r.maxCol),
      rect(top, r.minCol, bottom, left - 1),
      rect(top, right + 1, bottom, r.maxCol),
    ].compactMap { $0 }
  }
}
