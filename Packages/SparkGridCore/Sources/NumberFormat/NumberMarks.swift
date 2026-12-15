import Foundation

/// The decimal mark and thousands separator numbers are shown and typed with. Files, formulas,
/// TEXT and CSV always use `.standard` (`1,234.50`); the grid, the formula bar and printing use
/// `display`, which the app sets from the Mac's region, so a French Mac shows `1 234,50` as
/// other spreadsheet apps do there (asked for by a customer, Dec 9).
public nonisolated struct NumberMarks: Equatable, Hashable, Sendable {
  public var decimal: String
  public var grouping: String

  public init(decimal: String, grouping: String) {
    self.decimal = decimal
    self.grouping = grouping
  }

  public static let standard = NumberMarks(decimal: ".", grouping: ",")

  /// The marks `locale` writes numbers with. A locale whose marks are missing or clash
  /// falls back to `.standard`.
  public init(locale: Locale) {
    let decimal = locale.decimalSeparator ?? "."
    let grouping = locale.groupingSeparator ?? ","
    guard !decimal.isEmpty, decimal != grouping, decimal.count == 1, grouping.count <= 1 else {
      self = .standard
      return
    }
    self.init(decimal: decimal, grouping: grouping.isEmpty ? "," : grouping)
  }

  public var isStandard: Bool { self == .standard }

  // MARK: The marks the app shows

  private static let lock = NSLock()
  nonisolated(unsafe) private static var shown: NumberMarks = .standard

  /// What the grid shows numbers with. `.standard` until the app sets it.
  public static var display: NumberMarks {
    get {
      lock.lock()
      defer { lock.unlock() }
      return shown
    }
    set {
      lock.lock()
      shown = newValue
      lock.unlock()
    }
  }

  // MARK: Converting

  /// `text` written with `.standard` marks, written with these: `1,234.5` → `1 234,5`. Only the
  /// characters of a plain number change, so `1.5E+20` and `12.5%` convert and words do not.
  public func localized(_ text: String) -> String {
    guard !isStandard else { return text }
    var out = ""
    out.reserveCapacity(text.count)
    for ch in text {
      switch ch {
      case ".": out += decimal
      case ",": out += grouping
      default: out.append(ch)
      }
    }
    return out
  }

  /// A plain number such as `1234.5` or `-0.25` shown with these marks. Anything else comes
  /// back unchanged.
  public func localizedPlainNumber(_ text: String) -> String {
    guard !isStandard, text.contains("."),
      text.allSatisfy({ $0.isASCIIDigit || "+-.eE".contains($0) })
    else { return text }
    return text.replacingOccurrences(of: ".", with: decimal)
  }

  /// Typed text written with these marks, rewritten with `.standard` marks so the usual reading
  /// takes it: `1 234,50 €` → `1,234.50 €`, `12,5 %` → `12.5%`, `-3,25` → `-3.25`. Text that is
  /// not a number written this way (a formula, words, a date) comes back unchanged.
  public func standardizedEntry(_ text: String) -> String {
    guard !isStandard else { return text }
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, !trimmed.hasPrefix("="), !trimmed.hasPrefix("'") else { return text }
    // Split off what may surround the digits: sign, brackets, currency symbol, percent.
    let chars = Array(trimmed)
    var start = 0
    var end = chars.count
    while start < end, Self.isSurround(chars[start]) { start += 1 }
    while end > start, Self.isSurround(chars[end - 1]) { end -= 1 }
    guard start < end else { return text }
    let body = String(chars[start..<end])
    let groupings = Self.groupingVariants(grouping)
    guard body.first?.isASCIIDigit == true, body.last?.isASCIIDigit == true,
      body.allSatisfy({ $0.isASCIIDigit || String($0) == decimal || groupings.contains($0) }),
      body.filter({ String($0) == decimal }).count <= 1
    else { return text }
    // Groups of three after the first, as `groupedDigits` wants.
    let parts = body.split(separator: Character(decimal), omittingEmptySubsequences: false)
    let whole = parts[0]
    let groups = whole.split(whereSeparator: { groupings.contains($0) })
    if groups.count > 1 {
      guard (1...3).contains(groups[0].count), groups.dropFirst().allSatisfy({ $0.count == 3 })
      else { return text }
    }
    if parts.count == 2, parts[1].contains(where: { groupings.contains($0) }) { return text }
    var standard = groups.joined(separator: ",")
    if parts.count == 2 { standard += "." + parts[1] }
    let before = String(chars[..<start]).replacingOccurrences(of: " ", with: "")
    var after = String(chars[end...])
    // `12,5 %` → `12.5%`; `12,50 €` keeps its space, which the reading allows.
    if after.trimmingCharacters(in: .whitespaces) == "%" { after = "%" }
    return before + standard + after
  }

  private static func isSurround(_ ch: Character) -> Bool {
    ch == "-" || ch == "+" || ch == "(" || ch == ")" || ch == "%" || ch == " " || ch == "\u{00A0}"
      || ch == "\u{202F}" || CurrencySymbols.all.contains(ch)
  }

  /// A French Mac groups with a narrow no-break space; people type a plain space.
  private static func groupingVariants(_ grouping: String) -> Set<Character> {
    var set = Set(grouping)
    if grouping == "\u{202F}" || grouping == "\u{00A0}" || grouping == " " {
      set.formUnion([" ", "\u{00A0}", "\u{202F}"])
    }
    if grouping == "'" || grouping == "’" { set.formUnion(["'", "’"]) }
    return set
  }
}

/// Currency symbols typing and the Currency choice know about.
public nonisolated enum CurrencySymbols {
  public static let all: Set<Character> = [
    "$", "€", "£", "¥", "₹", "₩", "₽", "₺", "₪", "₫", "₱", "₦", "₴", "฿", "₣",
  ]
}

extension Character {
  fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
