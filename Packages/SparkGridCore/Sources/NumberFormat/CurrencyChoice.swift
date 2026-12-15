import Foundation

/// A currency symbol and which side of the number it goes: `$1,234.50`, `1 234,50 €`,
/// `CHF 1,234.50`. The Currency button and Format Cells write it into the format code, so the
/// file shows the same symbol in any app (asked for by a customer in France, Dec 9).
public nonisolated struct CurrencyChoice: Hashable, Sendable, Identifiable {
  public var symbol: String
  public var after: Bool

  public init(symbol: String, after: Bool) {
    self.symbol = symbol
    self.after = after
  }

  public var id: String { symbol + (after ? ">" : "<") }

  public static let dollar = CurrencyChoice(symbol: "$", after: false)

  /// The symbols Format Cells offers, with a name for each.
  public static let common: [(symbol: String, name: String)] = [
    ("$", "Dollar"), ("€", "Euro"), ("£", "Pound"), ("¥", "Yen and Yuan"), ("₹", "Rupee"),
    ("CHF", "Swiss Franc"), ("kr", "Krona and Krone"), ("zł", "Złoty"), ("R$", "Real"),
    ("₩", "Won"), ("₽", "Ruble"), ("₺", "Lira"), ("₪", "Shekel"), ("Kč", "Koruna"),
    ("Ft", "Forint"),
  ]

  /// A symbol with letters in it (CHF, kr) is kept apart from the number by a space, as other
  /// apps show it; `$` and `€` sit against it when they go first.
  private var spaced: Bool { after || symbol.contains(where: \.isLetter) }

  private var literal: String {
    symbol == "$" ? "$" : "\"" + symbol.replacingOccurrences(of: "\"", with: "") + "\""
  }

  /// `body` (`#,##0.00`) with the symbol on its side: `"€"#,##0.00` or `#,##0.00 "€"`.
  public func wrap(_ body: String) -> String {
    let gap = spaced ? " " : ""
    return after ? body + gap + literal : literal + gap + body
  }

  /// `digits` (already written out) with the symbol on its side: `$1.2M`, `1,2M €`.
  public func place(_ digits: String) -> String {
    let gap = spaced ? " " : ""
    return after ? digits + gap + symbol : symbol + gap + digits
  }

  /// The currency a region writes money in, and where its symbol goes: `€` after the number in
  /// France, before it in Ireland. Dollars when the region has none.
  public static func regionDefault(_ locale: Locale = .current) -> CurrencyChoice {
    let formatter = NumberFormatter()
    formatter.locale = locale
    formatter.numberStyle = .currency
    let symbol = formatter.currencySymbol ?? "$"
    guard !symbol.isEmpty, symbol != "¤" else { return .dollar }
    let pattern = formatter.positiveFormat ?? "¤#,##0.00"
    let after = pattern.trimmingCharacters(in: .whitespaces).hasSuffix("¤")
    // US$, CA$ and A$ are dollars to anyone in that region.
    let plain = symbol.hasSuffix("$") && symbol.count <= 3 && !symbol.hasPrefix("R") ? "$" : symbol
    return CurrencyChoice(symbol: plain, after: after)
  }

  /// The currency in `code`'s first section, if it has one: a bare `$`, a quoted symbol, or
  /// `[$€-40C]`. `after` is true when it comes after the digits.
  public static func detect(in code: String) -> CurrencyChoice? {
    let first = ExcelFormatCode.splitSections(code).first ?? code
    let chars = Array(first)
    var i = 0
    var sawDigit = false
    while i < chars.count {
      let c = chars[i]
      if c == "\"" {
        let (text, end) = ExcelFormatCode.quoted(chars, from: i)
        if let symbol = currencySymbol(in: text) {
          return CurrencyChoice(symbol: symbol, after: sawDigit)
        }
        i = end
        continue
      }
      if c == "\\", i + 1 < chars.count {
        if let symbol = currencySymbol(in: String(chars[i + 1])) {
          return CurrencyChoice(symbol: symbol, after: sawDigit)
        }
        i += 2
        continue
      }
      if c == "[" {
        var j = i + 1
        while j < chars.count, chars[j] != "]" { j += 1 }
        let inside = String(chars[(i + 1)..<min(j, chars.count)])
        if inside.hasPrefix("$") {
          let symbol = ExcelFormatCode.localeTagSymbol(inside)
          if !symbol.isEmpty {
            return CurrencyChoice(symbol: symbol, after: sawDigit)
          }
        }
        i = j + 1
        continue
      }
      if c == "0" || c == "#" || c == "?" { sawDigit = true }
      if c == "$" || CurrencySymbols.all.contains(c) {
        return CurrencyChoice(symbol: String(c), after: sawDigit)
      }
      i += 1
    }
    return nil
  }

  private static func currencySymbol(in text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }
    if common.contains(where: { $0.symbol == trimmed }) { return trimmed }
    if trimmed.contains(where: { CurrencySymbols.all.contains($0) }), trimmed.count <= 4 {
      return trimmed
    }
    return nil
  }
}
