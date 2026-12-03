import Formula
import Foundation
import GridCore
import Model

/// Suggestions while typing in a cell (1.8, Sam's request of Nov 24), as other spreadsheet
/// apps offer them: typing the start of text already in the column offers the rest ("We"
/// offers "West"). Only text, from the run of filled cells above and below, and only when one
/// entry matches. Shared by the Mac and iPad.
public enum TypingSuggestion {
  /// The defaults key for the setting, on unless turned off (Mac and iPad).
  public static let settingKey = "typingSuggestions"

  /// Cells looked at each way, so a long column stays quick to type in.
  public static let reach = 5_000

  public static var isOn: Bool {
    UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
  }

  /// The entry `typed` is the start of, or nil: nothing typed, a formula or a number, no
  /// match, or two entries that differ beyond the case of their letters.
  public static func completion(for typed: String, at address: CellAddress, in sheet: Sheet)
    -> String?
  {
    guard !typed.isEmpty, !FormulaSyntax.isFormula(typed), !looksNumeric(typed) else {
      return nil
    }
    var matches: [String] = []
    /// False at an empty cell, where the run ends.
    func look(at row: Int) -> Bool {
      let cell = sheet.cell(at: CellAddress(row: row, col: address.col))
      let raw = cell.raw
      guard !raw.isEmpty else { return false }
      let isText = !FormulaSyntax.isFormula(raw) && (cell.isText == true || !looksNumeric(raw))
      if isText, raw.count > typed.count,
        raw.range(of: typed, options: [.caseInsensitive, .anchored]) != nil
      {
        matches.append(raw)
      }
      return true
    }
    var row = address.row - 1
    while row >= 0, address.row - row <= reach, look(at: row) { row -= 1 }
    row = address.row + 1
    while row <= sheet.maxPopulatedRow, row - address.row <= reach, look(at: row) { row += 1 }
    guard let first = matches.first,
      matches.allSatisfy({ $0.caseInsensitiveCompare(first) == .orderedSame })
    else { return nil }
    return first
  }

  private static func looksNumeric(_ text: String) -> Bool {
    CellValue.numberReadingGroupCommas(text.trimmingCharacters(in: .whitespaces)) != nil
  }
}
