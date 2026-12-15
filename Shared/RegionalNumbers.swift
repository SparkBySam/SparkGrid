import Foundation
import SparkGridCore

/// How numbers are shown and typed, and the currency the Currency button uses, on Mac and iPad.
/// Both follow the device's region unless changed in Settings: a French Mac shows `1 234,50`
/// and the Currency button gives `1 234,50 €` (asked for by a customer in France, Dec 9).
/// Files, formulas and TEXT keep `1,234.50` whatever the setting, so they open the same anywhere.
enum RegionalNumbers {
  enum Style: String, CaseIterable, Identifiable {
    /// The region's decimal mark and thousands separator.
    case region
    /// `1,234.50` on any device.
    case standard

    var id: String { rawValue }
  }

  static let styleKey = "numberStyle"
  static let currencySymbolKey = "currencySymbol"
  static let currencyAfterKey = "currencySymbolAfter"

  private static var defaults: UserDefaults { .standard }

  /// The bug test and benchmarks compare against `1,234.50` and `$`; they keep those on any Mac.
  static var isAutomatedRun: Bool {
    let environment = ProcessInfo.processInfo.environment
    return environment["SPARK_GRID_BUG_BASH"] == "1" || environment["SPARK_GRID_BENCHMARK"] == "1"
      || environment["XCTestConfigurationFilePath"] != nil
  }

  static var style: Style {
    get { defaults.string(forKey: styleKey).flatMap(Style.init(rawValue:)) ?? .region }
    set {
      defaults.set(newValue.rawValue, forKey: styleKey)
      apply()
    }
  }

  /// The device's region in the person's own language: `fr_FR` for someone who reads French in
  /// France. Spark Grid's own locale is English there (`en_FR`, its only language until it is
  /// translated), which writes money `€1 234,50`; French writes it `1 234,50 €`.
  static var personalLocale: Locale {
    let current = Locale.current
    guard let region = current.region?.identifier,
      let language = Locale.preferredLanguages.first.map(Locale.init(identifier:))?.language
        .languageCode?.identifier
    else { return current }
    return Locale(identifier: "\(language)_\(region)")
  }

  /// The region's marks, whatever the setting: what Settings shows as the region choice.
  static var regionMarks: NumberMarks { NumberMarks(locale: .current) }

  /// The currency the Currency button gives: the one chosen in Settings, else the region's.
  /// The bug test's own currency, to check the Currency button with € after the number.
  static var testingCurrency: CurrencyChoice?

  static var currency: CurrencyChoice {
    get {
      if let testingCurrency { return testingCurrency }
      if isAutomatedRun { return .dollar }
      guard let symbol = defaults.string(forKey: currencySymbolKey), !symbol.isEmpty else {
        return CurrencyChoice.regionDefault(personalLocale)
      }
      return CurrencyChoice(symbol: symbol, after: defaults.bool(forKey: currencyAfterKey))
    }
    set {
      defaults.set(newValue.symbol, forKey: currencySymbolKey)
      defaults.set(newValue.after, forKey: currencyAfterKey)
    }
  }

  /// True when Settings follows the region's currency rather than one chosen there.
  static var currencyFollowsRegion: Bool {
    get { (defaults.string(forKey: currencySymbolKey) ?? "").isEmpty }
    set {
      if newValue {
        defaults.removeObject(forKey: currencySymbolKey)
        defaults.removeObject(forKey: currencyAfterKey)
      } else if currencyFollowsRegion {
        currency = CurrencyChoice.regionDefault(personalLocale)
      }
    }
  }

  /// The format code the Currency button writes, or nil for the plain `$` currency format
  /// (`$1,234.50`), which needs no code.
  static func currencyCode(decimals: Int = 2) -> String? {
    let choice = currency
    guard choice != .dollar else { return nil }
    let zeros = decimals > 0 ? "." + String(repeating: "0", count: decimals) : ""
    return choice.wrap("#,##0" + zeros)
  }

  /// Sets what the grid shows numbers with and redraws open sheets. Called at launch, when the
  /// setting changes, and when the device's region changes.
  static func apply() {
    let marks: NumberMarks = isAutomatedRun || style == .standard ? .standard : regionMarks
    guard marks != NumberMarks.display else { return }
    NumberMarks.display = marks
    NotificationCenter.default.post(name: SparkTheme.didChangeNotification, object: nil)
  }

  private static var observer: NSObjectProtocol?

  /// `apply()` now and whenever the region changes in System Settings.
  static func start() {
    apply()
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main
    ) { _ in
      apply()
    }
  }

  /// The SF Symbol for the Currency button: a euro sign where the currency is euros.
  static var currencyIcon: String {
    switch currency.symbol {
    case "€": return "eurosign"
    case "£": return "sterlingsign"
    case "¥": return "yensign"
    case "₹": return "indianrupeesign"
    case "₩": return "wonsign"
    case "₽": return "rublesign"
    case "₺": return "turkishlirasign"
    case "₪": return "shekelsign"
    case "CHF": return "francsign"
    case "R$": return "brazilianrealsign"
    case "zł": return "polishzlotysign"
    case "kr": return "banknote"
    case "$": return "dollarsign"
    default: return "banknote"
    }
  }

  /// `1,234.56` written with `marks`, for Settings.
  static func example(_ marks: NumberMarks) -> String {
    ExcelFormatCode.formatted(1234.56, code: "#,##0.00", fractionDigits: nil, marks: marks)
      ?? "1,234.56"
  }

  /// `€ after the number (1 234,56 €)`, for pickers.
  static func example(_ choice: CurrencyChoice, marks: NumberMarks = NumberMarks.display) -> String
  {
    ExcelFormatCode.formatted(
      1234.56, code: choice.wrap("#,##0.00"), fractionDigits: nil, marks: marks)
      ?? choice.symbol
  }

  /// Where money in `symbol` usually puts it: after the number for €, kr, zł and the like.
  static func usualSide(of symbol: String, else fallback: Bool) -> Bool {
    switch symbol {
    case "": return fallback
    case "€":
      let region = CurrencyChoice.regionDefault(personalLocale)
      return region.symbol == "€" ? region.after : true
    case "kr", "zł", "Kč", "Ft", "₽", "₫": return true
    default: return false
    }
  }

  private static let standardLocale = Locale(identifier: "en_US")

  /// `value` with thousands grouping and `decimals` places, written as the grid writes numbers:
  /// `1,234.5`, or `1 234,5` on a French Mac. For the status bar and chart labels.
  static func shown(_ value: Double, decimals: ClosedRange<Int>) -> String {
    let text = value.formatted(
      .number.precision(.fractionLength(decimals)).locale(standardLocale))
    return NumberMarks.display.localized(text)
  }
}
