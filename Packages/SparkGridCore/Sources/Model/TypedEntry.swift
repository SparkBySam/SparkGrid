import Foundation
import NumberFormat

/// Numbers and times typed into a cell the way people write them, read as other spreadsheet
/// apps read them: `1,234`, `$1,234.50`, `(5)`, `10:30`, `9:05 am`, `25:00`. Each gives the
/// stored number and the format code the cell shows it with. Checked against Excel 16.115.
public enum TypedEntry {
  public struct Reading: Equatable, Sendable {
    public var value: Double
    /// Nil when the cell keeps General.
    public var formatCode: String?
    public var isTime: Bool
  }

  public static func read(_ text: String) -> Reading? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.hasPrefix("=") else { return nil }
    return time(trimmed) ?? number(trimmed)
  }

  // MARK: Numbers

  /// `1,234`, `-1,234`, `1,234.5`, `$1,234.50`, `($5)`, `(5)`, `€12.50`, `12.50 €`. A plain
  /// number with no comma, currency symbol or parentheses is left to the usual reading.
  private static func number(_ text: String) -> Reading? {
    var body = Substring(text)
    var negative = false
    if body.hasPrefix("("), body.hasSuffix(")") {
      negative = true
      body = body.dropFirst().dropLast()
    } else if body.hasPrefix("-") {
      negative = true
      body = body.dropFirst()
    }
    var symbol: Character?
    var symbolAfter = false
    if let first = body.first, CurrencySymbols.all.contains(first) {
      symbol = first
      body = body.dropFirst()
    } else if let last = body.last, last != "$", CurrencySymbols.all.contains(last) {
      // `12.50 €` and `12.50€`, as money is written where the symbol goes last.
      symbol = last
      symbolAfter = true
      body = body.dropLast()
      while body.last == " " || body.last == "\u{00A0}" || body.last == "\u{202F}" {
        body = body.dropLast()
      }
      if !negative, body.hasPrefix("-") {
        negative = true
        body = body.dropFirst()
      }
    }
    let currency = symbol != nil
    if !negative, !currency, body.hasPrefix("-") { return nil }
    if currency, !negative, body.hasPrefix("-") {
      negative = true
      body = body.dropFirst()
    }
    let parentheses = text.hasPrefix("(")
    let grouped = body.contains(",")
    guard currency || grouped || parentheses else { return nil }
    guard let digits = groupedDigits(String(body)), let magnitude = Double(digits.plain) else {
      return nil
    }
    let value = negative ? -magnitude : magnitude
    if let symbol {
      if symbol == "$" {
        let code =
          digits.hasFraction
          ? "$#,##0.00_);[Red]($#,##0.00)" : "$#,##0_);[Red]($#,##0)"
        return Reading(value: value, formatCode: code, isTime: false)
      }
      let choice = CurrencyChoice(symbol: String(symbol), after: symbolAfter)
      let code = choice.wrap(digits.hasFraction ? "#,##0.00" : "#,##0")
      return Reading(value: value, formatCode: code, isTime: false)
    }
    if grouped {
      return Reading(
        value: value, formatCode: digits.hasFraction ? "#,##0.00" : "#,##0", isTime: false)
    }
    return Reading(value: value, formatCode: nil, isTime: false)
  }

  /// Digits with commas only between groups of three in the whole part: `1,234.5` but not
  /// `1,23` or `12,34,567`, which stay text in other apps.
  public static func groupedDigits(_ text: String) -> (plain: String, hasFraction: Bool)? {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count <= 2, let whole = parts.first, !whole.isEmpty else { return nil }
    let fraction = parts.count == 2 ? parts[1] : ""
    guard fraction.allSatisfy(\.isASCIIDigit) else { return nil }
    let groups = whole.split(separator: ",", omittingEmptySubsequences: false)
    guard let first = groups.first, (1...3).contains(first.count) || groups.count == 1 else {
      return nil
    }
    for (index, group) in groups.enumerated() {
      guard !group.isEmpty, group.allSatisfy(\.isASCIIDigit) else { return nil }
      if index > 0, group.count != 3 { return nil }
    }
    let plain = groups.joined() + (parts.count == 2 ? "." + fraction : "")
    return (plain, parts.count == 2 && !fraction.isEmpty)
  }

  // MARK: Times

  /// `10:30`, `10:30:15`, `9:05 am`, `10:30:15 PM`, `25:00`. A day is 1, so 10:30 is 0.4375.
  /// AM or PM needs the space before it, as in other apps; `10:30PM` stays text.
  private static func time(_ text: String) -> Reading? {
    var clock = Substring(text)
    var meridiem: String?
    let words = text.split(separator: " ")
    if words.count == 2 {
      let mark = words[1].uppercased()
      guard mark == "AM" || mark == "PM" else { return nil }
      meridiem = mark
      clock = words[0]
    } else if words.count != 1 {
      return nil
    }
    let fields = clock.split(separator: ":", omittingEmptySubsequences: false)
    guard (2...3).contains(fields.count),
      fields.allSatisfy({ !$0.isEmpty && $0.count <= 2 && $0.allSatisfy(\.isASCIIDigit) }),
      let hours = Int(fields[0]), let minutes = Int(fields[1])
    else { return nil }
    let seconds = fields.count == 3 ? Int(fields[2]) ?? 0 : 0
    guard fields[1].count == 2, fields.count < 3 || fields[2].count == 2, minutes < 60,
      seconds < 60
    else { return nil }
    var hour = hours
    if let meridiem {
      guard (1...12).contains(hours) else { return nil }
      hour = hours % 12 + (meridiem == "PM" ? 12 : 0)
    }
    let value = Double(hour * 3600 + minutes * 60 + seconds) / 86_400
    let code: String
    if meridiem != nil {
      code = fields.count == 3 ? "h:mm:ss AM/PM" : "h:mm AM/PM"
    } else if hour >= 24 {
      code = "[h]:mm:ss"
    } else {
      code = fields.count == 3 ? "h:mm:ss" : "h:mm"
    }
    return Reading(value: value, formatCode: code, isTime: true)
  }

  /// A stored time as it was typed, for editing: `10:30`, `10:30:15`, `9:05 AM`, `25:00:00`.
  public static func timeText(_ value: Double, formatCode: String) -> String? {
    guard value >= 0, value < 10_000 else { return nil }
    let total = Int((value * 86_400).rounded())
    var hours = total / 3600
    let minutes = total / 60 % 60
    let seconds = total % 60
    let showsSeconds = formatCode.contains("ss")
    var suffix = ""
    if formatCode.uppercased().contains("AM/PM") {
      guard hours < 24 else { return nil }
      suffix = hours >= 12 ? " PM" : " AM"
      hours = hours % 12 == 0 ? 12 : hours % 12
    } else if !formatCode.hasPrefix("[h]"), hours >= 24 {
      return nil
    }
    var text = "\(hours):" + String(format: "%02d", minutes)
    if showsSeconds { text += ":" + String(format: "%02d", seconds) }
    return text + suffix
  }
}

extension Character {
  fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}

// MARK: - Short dates and fractions

extension TypedEntry {
  /// A date typed without its year (`3/4`, `15-Mar`, `Mar 15`, `March 15`) is that day of
  /// `year`. It is shown the way it was typed: `11/28` stays `11/28` (`m/d`), `15-Mar` stays
  /// `15-Mar` (`d-mmm`), `March 15` stays `March 15` (`mmmm d`). Excel shows all of them
  /// `d-mmm` (28-Nov), which Sam found surprising (Nov 28); the stored day is Excel's. A day
  /// too large for the month makes the number a year instead: `2/30` is February 1930, shown
  /// `m/yy` (2/30). Serials as Excel 16.115 reads them (Nov 20).
  public static func shortDate(_ text: String, year: Int) -> (serial: Int, formatCode: String)? {
    let t = text.trimmingCharacters(in: .whitespaces)
    guard t.count >= 3, t.count <= 14 else { return nil }
    func date(_ y: Int, _ m: Int, _ d: Int) -> Int? {
      var components = DateComponents()
      components.year = y
      components.month = m
      components.day = d
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = .gmt
      guard let day = calendar.date(from: components),
        calendar.component(.month, from: day) == m
      else { return nil }
      return Int((day.timeIntervalSince1970 / 86_400).rounded()) + 25_569
    }
    /// `code` builds the format from the day's code (`dayCode`), or from `yy` when the number
    /// is read as a year, keeping the order and separator typed.
    func resolve(month: Int, number: Int, code: (_ dayOrYear: String) -> String, dayCode: String)
      -> (serial: Int, formatCode: String)?
    {
      guard (1...12).contains(month), number >= 0 else { return nil }
      if number >= 1, let serial = date(year, month, number) { return (serial, code(dayCode)) }
      guard number <= 99 else { return nil }
      let fullYear = number < 30 ? 2000 + number : 1900 + number
      return date(fullYear, month, 1).map { ($0, code("yy")) }
    }
    /// `03` gives `mm` or `dd`, `3` gives `m` or `d`, as typed.
    func digitsCode(_ typed: Substring, _ letter: String) -> String {
      let digits = typed.trimmingCharacters(in: .whitespaces)
      return digits.count >= 2 && digits.hasPrefix("0") ? letter + letter : letter
    }
    // m/d, with spaces allowed around the slash.
    let slash = t.split(separator: "/", omittingEmptySubsequences: false)
    if slash.count == 2,
      let m = Int(slash[0].trimmingCharacters(in: .whitespaces)),
      let n = Int(slash[1].trimmingCharacters(in: .whitespaces))
    {
      let monthCode = digitsCode(slash[0], "m")
      return resolve(
        month: m, number: n, code: { "\(monthCode)/\($0)" }, dayCode: digitsCode(slash[1], "d"))
    }
    // m-d, as m/d (`1-2` is 2 January, as in other apps).
    let dash = t.split(separator: "-", omittingEmptySubsequences: false)
    if dash.count == 2, let m = Int(dash[0]), let n = Int(dash[1]) {
      let monthCode = digitsCode(dash[0], "m")
      return resolve(
        month: m, number: n, code: { "\(monthCode)-\($0)" }, dayCode: digitsCode(dash[1], "d"))
    }
    // d-mmm, d mmm, mmm d, mmm-d, with a month's short or full English name.
    let parts = t.split(whereSeparator: { $0 == "-" || $0 == " " })
    guard parts.count == 2 else { return nil }
    let between = t.contains("-") ? "-" : " "
    if let d = Int(parts[0]), let m = monthNumber(String(parts[1])) {
      let monthCode = monthNameCode(String(parts[1]))
      return resolve(
        month: m, number: d,
        code: { $0 == "yy" ? "\(monthCode)-yy" : "\($0)\(between)\(monthCode)" },
        dayCode: digitsCode(parts[0], "d"))
    }
    if let m = monthNumber(String(parts[0])), let d = Int(parts[1]) {
      let monthCode = monthNameCode(String(parts[0]))
      return resolve(
        month: m, number: d, code: { "\(monthCode)\(between)\($0)" },
        dayCode: digitsCode(parts[1], "d"))
    }
    return nil
  }

  /// `mmm` for a short month name (`Mar`, `Sept`), `mmmm` for a full one (`March`, and `May`).
  private static func monthNameCode(_ name: String) -> String {
    name.count > 4 || name.lowercased() == "june" || name.lowercased() == "july" ? "mmmm" : "mmm"
  }

  private static func monthNumber(_ name: String) -> Int? {
    let names = [
      "january", "february", "march", "april", "may", "june", "july", "august", "september",
      "october", "november", "december",
    ]
    let lower = name.lowercased()
    guard lower.count >= 3 else { return nil }
    if let index = names.firstIndex(of: lower) { return index + 1 }
    if lower.count == 3, let index = names.firstIndex(where: { $0.hasPrefix(lower) }) {
      return index + 1
    }
    if lower == "sept" { return 9 }
    return nil
  }

  /// `1 1/2`, `-1 1/2`, `0 1/2`, `3 10/16`: a whole number and a fraction, shown as a fraction
  /// with as many digits as the denominator has (`# ?/?`, `# ??/??`, `# ???/???`).
  public static func fraction(_ text: String) -> (value: Double, formatCode: String)? {
    let t = text.trimmingCharacters(in: .whitespaces)
    guard t.contains("/"), t.contains(" ") else { return nil }
    var body = Substring(t)
    var negative = false
    if body.hasPrefix("-") {
      negative = true
      body = body.dropFirst()
    }
    let pieces = body.split(separator: " ", omittingEmptySubsequences: true)
    guard pieces.count == 2, let whole = Int(pieces[0]) else { return nil }
    let ratio = pieces[1].split(separator: "/", omittingEmptySubsequences: false)
    guard ratio.count == 2, let numerator = Int(ratio[0]), let denominator = Int(ratio[1]),
      denominator > 0, denominator <= 999, numerator >= 0, numerator < denominator
    else { return nil }
    let magnitude = Double(whole) + Double(numerator) / Double(denominator)
    let digits = String(denominator).count
    let marks = String(repeating: "?", count: digits)
    return (negative ? -magnitude : magnitude, "# \(marks)/\(marks)")
  }
}
