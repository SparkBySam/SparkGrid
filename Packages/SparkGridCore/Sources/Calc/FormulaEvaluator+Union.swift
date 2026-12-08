import Formula
import Foundation
import GridCore
import Model

/// What CELL asks of a cell besides its value: its number format, its column's width and whether
/// it is locked (1.9).
public nonisolated struct CellFacts: Sendable {
  /// The format code as the cell-format viewer shows it ("General", "0.00", "$#,##0_);($#,##0)").
  public var formatCode: String
  /// Column width in points, and whether the column keeps the sheet's default width.
  public var columnWidth: Double
  public var defaultWidth: Bool
  public var locked: Bool

  public init(formatCode: String, columnWidth: Double, defaultWidth: Bool, locked: Bool) {
    self.formatCode = formatCode
    self.columnWidth = columnWidth
    self.defaultWidth = defaultWidth
    self.locked = locked
  }
}

extension CellFacts {
  /// What CELL reads of `address` on `sheet`.
  public static func read(from sheet: Sheet, at address: CellAddress) -> CellFacts {
    let format = sheet.cell(at: address).format
    let width = sheet.columnWidth(for: address.col, default: Workbook.defaultColumnWidth)
    return CellFacts(
      formatCode: format?.viewerFormatCode ?? "General",
      columnWidth: Double(width),
      // A hidden column is 0 wide, not the default.
      defaultWidth: sheet.columnWidths[address.col] == nil && width > 0,
      locked: format?.locked ?? true)
  }
}

/// The union operator `(A1:A3,C1:C3)`, ISFORMULA of a range, and the CELL info types that read
/// a cell's format, width and protection (docs/gaps.md item 6, 1.9).
extension FormulaEvaluator {
  /// Functions that take any number of values: a union given to one is its references listed
  /// as separate arguments, as SUM((B1:B3,B5:B6)) is SUM(B1:B3,B5:B6) in other apps.
  static let unionSplicingFunctions: Set<String> = [
    "SUM", "SUMSQ", "PRODUCT", "COUNT", "COUNTA", "AVERAGE", "AVERAGEA", "MAX", "MAXA", "MIN",
    "MINA", "MEDIAN", "MODE", "MODE.SNGL", "MODE.MULT", "STDEV", "STDEV.S", "STDEV.P", "STDEVA",
    "STDEVP", "STDEVPA", "VAR", "VAR.S", "VAR.P", "VARA", "VARP", "VARPA", "GEOMEAN", "HARMEAN",
    "AVEDEV", "DEVSQ", "KURT", "SKEW", "CONCAT", "GCD", "LCM",
  ]

  static func splicingUnions(_ name: String, _ args: [FormulaExpr]) -> [FormulaExpr] {
    // Looked at on every call: the arguments first, which is quick and almost never a union.
    guard args.contains(where: isUnion), unionSplicingFunctions.contains(name.uppercased())
    else { return args }
    return args.flatMap { arg -> [FormulaExpr] in
      if case .call(FormulaExpr.unionFunction, let items) = arg { return items }
      return [arg]
    }
  }

  private static func isUnion(_ expr: FormulaExpr) -> Bool {
    if case .call(let name, _) = expr { return name == FormulaExpr.unionFunction }
    return false
  }

  static func isCellWidth(_ args: [FormulaExpr]) -> Bool {
    guard args.count == 2, case .string(let info) = args[0] else { return false }
    return info.lowercased() == "width"
  }

  /// ISFORMULA(A1:B3): TRUE or FALSE for each cell, spilled.
  func isFormulaArray(_ args: [FormulaExpr]) -> ArrayResult? {
    guard args.count == 1, case .range = args[0], let target = referenceBounds(args[0]) else {
      return nil
    }
    let sheet = target.sheet ?? formulaSheetName ?? ""
    let n = target.n
    let rows = n.maxRow - n.minRow + 1
    let cols = n.maxCol - n.minCol + 1
    guard rows > 0, cols > 0,
      let count = InputBounds.materializedCount(rows: rows, cols: cols)
    else { return ArrayResult(.error(.value)) }
    var values: [CellValue] = []
    values.reserveCapacity(count)
    for row in n.minRow...n.maxRow {
      for col in n.minCol...n.maxCol {
        values.append(.bool(holdsFormula(sheet, CellAddress(row: row, col: col))))
      }
    }
    return ArrayResult(rows: rows, cols: cols, values: values)
  }

  /// CELL("width", A1): the column's width in characters (points / 7, as files store widths),
  /// whole characters, and TRUE when the column has the default width, spilled across. A default
  /// column reads 8, as Excel's own default (8.43) does.
  func cellWidthArray(_ args: [FormulaExpr]) -> ArrayResult {
    guard let target = referenceBounds(args[1]) else { return ArrayResult(.error(.value)) }
    let sheet = target.sheet ?? formulaSheetName ?? ""
    let address = CellAddress(row: target.n.minRow, col: target.n.minCol)
    guard let facts = cellFacts(sheet, address) else { return ArrayResult(.error(.value)) }
    let width = facts.defaultWidth ? 8 : (facts.columnWidth / 7).rounded(.down)
    return ArrayResult(rows: 1, cols: 2, values: [.number(width), .bool(facts.defaultWidth)])
  }

  /// CELL's "format", "color", "parentheses" and "protect"; nil for other info types.
  func cellFactsInfo(_ info: String, sheet: String, address: CellAddress) -> CellValue? {
    switch info {
    case "format", "color", "parentheses", "protect": break
    default: return nil
    }
    guard let facts = cellFacts(sheet, address) else { return .error(.value) }
    let sections = Self.formatSections(facts.formatCode)
    let positive = sections.first ?? ""
    let negative = sections.count > 1 ? sections[1] : ""
    let colorsNegatives = negative.contains("[") && Self.hasColor(negative)
    let parentheses = Self.outsideQuotes(positive).contains("(")
    switch info {
    case "color": return .number(colorsNegatives ? 1 : 0)
    case "parentheses": return .number(parentheses ? 1 : 0)
    case "protect": return .number(facts.locked ? 1 : 0)
    default:
      var code = Self.cellFormatLetter(positive)
      if colorsNegatives { code += "-" }
      if parentheses { code += "()" }
      return .string(code)
    }
  }

  /// A format code's sections, split at `;` outside quotes and brackets.
  static func formatSections(_ code: String) -> [String] {
    var sections: [String] = []
    var current = ""
    var quoted = false
    var bracket = false
    var escaped = false
    for ch in code {
      if escaped {
        current.append(ch)
        escaped = false
        continue
      }
      switch ch {
      case "\\": escaped = true
      case "\"": quoted.toggle()
      case "[" where !quoted: bracket = true
      case "]" where !quoted: bracket = false
      case ";" where !quoted && !bracket:
        sections.append(current)
        current = ""
        continue
      default: break
      }
      current.append(ch)
    }
    sections.append(current)
    return sections
  }

  /// The code with quoted text, escaped characters and `_x` padding taken out.
  static func outsideQuotes(_ section: String) -> String {
    var out = ""
    var quoted = false
    var skipNext = false
    for ch in section {
      if skipNext {
        skipNext = false
        continue
      }
      if ch == "\"" {
        quoted.toggle()
        continue
      }
      if quoted { continue }
      if ch == "\\" || ch == "_" || ch == "*" {
        skipNext = true
        continue
      }
      out.append(ch)
    }
    return out
  }

  private static let colorNames = [
    "[black]", "[blue]", "[cyan]", "[green]", "[magenta]", "[red]", "[white]", "[yellow]",
    "[color",
  ]

  static func hasColor(_ section: String) -> Bool {
    let lower = section.lowercased()
    return colorNames.contains { lower.contains($0) }
  }

  /// The letter code CELL("format") gives for a section, as Excel's table lists them: G, F0, ,2,
  /// C2, P0, S2, D1 to D9, @.
  static func cellFormatLetter(_ section: String) -> String {
    var plain = outsideQuotes(section).lowercased()
    // Colors, conditions and locales in brackets don't change the letter.
    while let open = plain.firstIndex(of: "["), let close = plain[open...].firstIndex(of: "]") {
      plain.removeSubrange(open...close)
    }
    plain = plain.trimmingCharacters(in: .whitespaces)
    if plain.isEmpty || plain == "general" { return "G" }
    if plain == "@" { return "@" }
    let hasDigits = plain.contains("0") || plain.contains("#")
    let isDate =
      !hasDigits
      && (plain.contains("d") || plain.contains("y") || plain.contains("m")
        || plain.contains("h") || plain.contains("s"))
    if isDate { return dateLetter(plain) }
    if plain.contains("?") && plain.contains("/") { return "G" }
    let decimals: Int = {
      guard let dot = plain.firstIndex(of: ".") else { return 0 }
      return plain[plain.index(after: dot)...].prefix { $0 == "0" || $0 == "#" }.count
    }()
    if plain.contains("e+") || plain.contains("e-") { return "S\(decimals)" }
    if plain.contains("%") { return "P\(decimals)" }
    let currency =
      section.contains("$") || section.contains("€") || section.contains("£")
      || section.contains("¥") || section.lowercased().contains("[$")
    if currency { return "C\(decimals)" }
    if plain.contains(",") { return ",\(decimals)" }
    return "F\(decimals)"
  }

  private static func dateLetter(_ plain: String) -> String {
    let ampm = plain.contains("am/pm") || plain.contains("a/p")
    let hasDay = plain.contains("d")
    let hasYear = plain.contains("y")
    let hasHour = plain.contains("h")
    let hasSeconds = plain.contains("s")
    if hasHour && !hasDay && !hasYear {
      if ampm { return hasSeconds ? "D6" : "D7" }
      return hasSeconds ? "D8" : "D9"
    }
    let hasMonthName = plain.contains("mmm")
    if hasMonthName {
      if hasDay && hasYear { return "D1" }
      if hasDay { return "D2" }
      if hasYear { return "D3" }
    }
    if hasDay && hasYear { return "D4" }
    if hasDay { return "D5" }
    return "D4"
  }
}
