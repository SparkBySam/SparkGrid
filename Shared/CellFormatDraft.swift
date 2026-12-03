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
      case .general: return "General"
      case .number: return "Number"
      case .currency: return "Currency"
      case .percent: return "Percent"
      case .scientific: return "Scientific"
      case .date: return "Date"
      case .time: return "Time"
      case .custom: return "Custom"
      }
    }

    var usesDecimals: Bool { [.number, .currency, .percent, .scientific].contains(self) }
    var usesThousands: Bool { self == .number || self == .currency }
  }

  enum Negative: String, CaseIterable, Identifiable {
    case minus, minusRed, parentheses, parenthesesRed
    var id: String { rawValue }
    var title: String {
      switch self {
      case .minus: return "-1,234.10"
      case .minusRed: return "-1,234.10 in red"
      case .parentheses: return "(1,234.10)"
      case .parenthesesRed: return "(1,234.10) in red"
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

  /// The number format code, or nil for General.
  var code: String? {
    let zeros = decimals > 0 ? "." + String(repeating: "0", count: decimals) : ""
    switch category {
    case .general:
      return nil
    case .number, .currency:
      let body = (category == .currency ? "$" : "") + (thousands ? "#,##0" : "0") + zeros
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
    for category in Category.allCases where category != .general && category != .custom {
      for candidate in candidates(for: category) where candidate.code == stored {
        return candidate
      }
    }
    var custom = CellFormatDraft()
    custom.category = .custom
    custom.customCode = stored
    return custom
  }

  private static func candidates(for category: Category) -> [CellFormatDraft] {
    var found: [CellFormatDraft] = []
    var base = CellFormatDraft()
    base.category = category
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
