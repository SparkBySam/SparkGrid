import Foundation
import SparkGridCore

/// Format › Cells' number types (General, Number, Currency, Percent, Scientific, Date, Time,
/// Custom), shared by the Mac's dialog and iPad's (moved from the Mac's `CellFormatViewerSheet`,
/// Nov 25): what each choice writes as a format code, and which choice a cell's code is. A draft
/// is what the dialog would apply.
struct CellFormatDraft: Equatable {
  enum Category: String, CaseIterable, Identifiable {
    case general, number, currency, percent, scientific, date, time, custom

    var id: String { rawValue }

    var title: String {
      switch self {
      case .general: return String(localized: "General")
      case .number: return String(localized: "Number")
      case .currency: return String(localized: "Currency")
      case .percent: return String(localized: "Percent")
      case .scientific: return String(localized: "Scientific")
      case .date: return String(localized: "Date")
      case .time: return String(localized: "Time")
      case .custom: return String(localized: "Custom")
      }
    }

    var usesDecimals: Bool { [.number, .currency, .percent, .scientific].contains(self) }
    var usesThousands: Bool { self == .number || self == .currency }
  }

  enum Negative: String, CaseIterable, Identifiable {
    case minus, minusRed, parentheses, parenthesesRed
    var id: String { rawValue }
    var title: String {
      // Written as the grid writes numbers: `-1 234,10` on a French Mac.
      let number = NumberMarks.display.localized("1,234.10")
      switch self {
      case .minus: return String(localized: "-\(number)")
      case .minusRed: return String(localized: "-\(number) in red")
      case .parentheses: return String(localized: "(\(number))")
      case .parenthesesRed: return String(localized: "(\(number)) in red")
      }
    }
  }

  static let dateCodes = ["m/d/yyyy", "mmm d, yyyy", "mmmm d, yyyy", "d-mmm-yy", "yyyy-mm-dd"]
  static let timeCodes = ["h:mm AM/PM", "h:mm:ss AM/PM", "HH:mm", "HH:mm:ss"]

  var category: Category = .general
  var decimals = 2
  var thousands = true
  var negative: Negative = .minus
  var dateCode = CellFormatDraft.dateCodes[0]
  var timeCode = CellFormatDraft.timeCodes[0]
  var customCode = ""
  /// The symbol and its side for Currency: Settings' choice, else the region's (Dec 9).
  var currency = RegionalNumbers.currency

  /// The symbols Format Cells offers: the common ones, and this draft's own if it is another.
  var currencyChoices: [String] {
    var symbols = CurrencyChoice.common.map(\.symbol)
    if !symbols.contains(currency.symbol) { symbols.insert(currency.symbol, at: 0) }
    return symbols
  }

  static func currencyName(_ symbol: String) -> String {
    guard let name = CurrencyChoice.common.first(where: { $0.symbol == symbol })?.name else {
      return symbol
    }
    return "\(symbol)  \(name)"
  }

  /// The number format code, or nil for General.
  var code: String? {
    let zeros = decimals > 0 ? "." + String(repeating: "0", count: decimals) : ""
    switch category {
    case .general:
      return nil
    case .number, .currency:
      let digits = (thousands ? "#,##0" : "0") + zeros
      let body = category == .currency ? currency.wrap(digits) : digits
      switch negative {
      case .minus: return body
      case .minusRed: return "\(body);[Red]-\(body)"
      case .parentheses: return "\(body);(\(body))"
      case .parenthesesRed: return "\(body);[Red](\(body))"
      }
    case .percent:
      return "0\(zeros)%"
    case .scientific:
      return "0\(zeros)E+00"
    case .date:
      return dateCode
    case .time:
      return timeCode
    case .custom:
      let trimmed = customCode.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty || trimmed.caseInsensitiveCompare("General") == .orderedSame
        ? nil : trimmed
    }
  }

  /// The draft that writes `format`, or a custom code when no preset matches it.
  static func reading(_ format: CellFormat) -> CellFormatDraft {
    let code = format.formatCode?.trimmingCharacters(in: .whitespacesAndNewlines)
    let stored = (code?.isEmpty == false ? code : nil) ?? format.viewerFormatCode
    if stored.caseInsensitiveCompare("General") == .orderedSame { return CellFormatDraft() }
    let money = CurrencyChoice.detect(in: stored)
    for category in Category.allCases where category != .general && category != .custom {
      for candidate in candidates(for: category, currency: money) where candidate.code == stored {
        return candidate
      }
    }
    var custom = CellFormatDraft()
    if let money { custom.currency = money }
    custom.category = .custom
    custom.customCode = stored
    return custom
  }

  private static func candidates(for category: Category, currency: CurrencyChoice?)
    -> [CellFormatDraft]
  {
    var found: [CellFormatDraft] = []
    var base = CellFormatDraft()
    base.category = category
    if category == .currency {
      guard let currency else { return [] }
      base.currency = currency
    }
    switch category {
    case .date:
      for code in dateCodes {
        base.dateCode = code
        found.append(base)
      }
    case .time:
      for code in timeCodes {
        base.timeCode = code
        found.append(base)
      }
    default:
      for decimals in 0...10 {
        base.decimals = decimals
        for thousands in [true, false] {
          base.thousands = thousands
          for negative in Negative.allCases {
            base.negative = negative
            found.append(base)
          }
        }
      }
    }
    return found
  }
}
