import Foundation

/// A number in the General format as other spreadsheet apps draw it in a cell (1.8, Nov 25):
/// at most 11 characters besides the minus sign, rounded to fit the column, then scientific
/// when the whole part does not fit, then `#` across the cell. Read from Excel 16.115 at five
/// column widths (`GeneralNumberDisplayTests`). Only the drawing changes: the formula bar,
/// copies and files keep the full number.
public enum GeneralNumberDisplay {
  /// Characters General shows at most, the minus sign aside.
  public static let maxCharacters = 11

  /// The text for `number`; `fits` says whether a text fits the cell.
  public static func text(for number: Double, fits: (String) -> Bool) -> String {
    guard number.isFinite else { return String(number) }
    // Each width is measured once: rounding to fewer places often gives the same text.
    var measured: [String: Bool] = [:]
    let fits: (String) -> Bool = { text in
      if let known = measured[text] { return known }
      let result = fits(text)
      measured[text] = result
      return result
    }
    let digits = Digits(number)
    let exact = digits.fixed(places: digits.decimals)
    let fixed = bestFixed(digits, exact: exact, fits: fits)
    // The whole number, shown: scientific can't show more of it, so it isn't tried (most
    // numbers, and the quick path for drawing a screen of them).
    if let fixed, fixed == exact { return fixed }
    let scientific = bestScientific(digits, fits: fits)
    switch (fixed, scientific) {
    case (let f?, let s?):
      // The one that shows more of the number; the plain one when they tie.
      return significantDigits(f) >= s.digits ? f : s.text
    case (let f?, nil): return f
    case (nil, let s?): return s.text
    case (nil, nil): return hashes(fits: fits)
    }
  }

  /// As many `#` as fit, at least one.
  public static func hashes(fits: (String) -> Bool) -> String {
    var text = "#"
    while text.count < 255, fits(text + "#") { text += "#" }
    return text
  }

  /// The most places that fit in the cell, starting at the most that fit in 11 characters.
  private static func bestFixed(_ digits: Digits, exact: String, fits: (String) -> Bool)
    -> String?
  {
    let whole = max(digits.exponent + 1, 1)
    let start = min(digits.decimals, max(maxCharacters - whole - 1, 0))
    var previous = ""
    for places in stride(from: start, through: 0, by: -1) {
      let text = places == digits.decimals ? exact : digits.fixed(places: places)
      guard text != previous, length(text) <= maxCharacters else { continue }
      previous = text
      if fits(text) { return text }
    }
    return nil
  }

  private static func bestScientific(_ digits: Digits, fits: (String) -> Bool) -> (
    text: String, digits: Int
  )? {
    guard !digits.isZero else { return nil }
    for places in stride(from: 5, through: 0, by: -1) {
      let text = digits.scientific(places: places)
      guard length(text) <= maxCharacters else { continue }
      // Digits the mantissa shows once its trailing zeros are gone: 5E-01 shows one.
      let mantissa = text.prefix { $0 != "E" }
      if fits(text) { return (text, significantDigits(String(mantissa))) }
    }
    return nil
  }

  /// `number` rounded half away from zero to `places`, without trailing zeros. A negative
  /// number that rounds to zero keeps its sign ("-0"), as Excel shows it.
  public static func fixedText(_ number: Double, places: Int) -> String {
    Digits(number).fixed(places: places)
  }

  /// `1.23457E+13`: the mantissa to `places` without trailing zeros, the exponent signed and at
  /// least two digits.
  public static func scientificText(_ number: Double, places: Int) -> String {
    Digits(number).scientific(places: places)
  }

  private static func length(_ text: String) -> Int {
    text.hasPrefix("-") ? text.count - 1 : text.count
  }

  /// Digits shown after any leading zeros: "0.000123" has 3, "0" has none.
  static func significantDigits(_ text: String) -> Int {
    let digits = text.filter(\.isNumber)
    return digits.drop(while: { $0 == "0" }).count
  }

  /// The number's 15 significant digits, as spreadsheets keep it, rounded as text: much
  /// quicker than decimal arithmetic for a screen of numbers.
  struct Digits {
    /// Significant digits, no trailing zeros; empty for zero.
    var digits: [UInt8]
    /// The power of ten of the first digit: 471.78 has 2.
    var exponent: Int
    var negative: Bool

    var isZero: Bool { digits.isEmpty }

    /// Places after the point the 15 digits reach.
    var decimals: Int { max(digits.count - exponent - 1, 0) }

    init(_ number: Double) {
      negative = number.sign == .minus && number != 0
      let text = String(format: "%.14e", abs(number))
      let parts = text.split(separator: "e")
      var found = parts[0].compactMap { $0.wholeNumberValue.map(UInt8.init) }
      exponent = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
      while found.last == 0 { found.removeLast() }
      digits = found
      if digits.isEmpty { exponent = 0 }
    }

    /// The first `count` digits, rounded half up; the exponent grows when 9s carry.
    private func rounded(keeping count: Int) -> (digits: [UInt8], exponent: Int) {
      guard count < digits.count else { return (digits, exponent) }
      guard count >= 0 else { return ([], 0) }
      var kept = Array(digits.prefix(count))
      var shift = 0
      if digits[count] >= 5 {
        var i = kept.count - 1
        while i >= 0, kept[i] == 9 {
          kept[i] = 0
          i -= 1
        }
        if i >= 0 {
          kept[i] += 1
        } else {
          kept.insert(1, at: 0)
          shift = 1
        }
      }
      while kept.last == 0 { kept.removeLast() }
      return (kept, kept.isEmpty ? 0 : exponent + shift)
    }

    func fixed(places: Int) -> String {
      let (kept, exp) = rounded(keeping: exponent + 1 + places)
      var text: String
      if kept.isEmpty {
        text = "0"
      } else if exp >= 0 {
        var whole = ""
        var fraction = ""
        for (i, d) in kept.enumerated() {
          if i <= exp {
            whole.append(Character(String(d)))
          } else {
            fraction.append(Character(String(d)))
          }
        }
        if kept.count <= exp { whole += String(repeating: "0", count: exp + 1 - kept.count) }
        text = fraction.isEmpty ? whole : whole + "." + fraction
      } else {
        text =
          "0." + String(repeating: "0", count: -exp - 1) + kept.map { String($0) }.joined()
      }
      return negative ? "-" + text : text
    }

    func scientific(places: Int) -> String {
      let (kept, exp) = rounded(keeping: places + 1)
      guard let first = kept.first else { return negative ? "-0E+00" : "0E+00" }
      let rest = kept.dropFirst().map { String($0) }.joined()
      let mantissa = rest.isEmpty ? String(first) : "\(first).\(rest)"
      let power = String(abs(exp))
      let padded = power.count < 2 ? "0" + power : power
      return (negative ? "-" : "") + mantissa + "E" + (exp < 0 ? "-" : "+") + padded
    }
  }
}
