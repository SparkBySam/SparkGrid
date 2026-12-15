import SparkGridCore
import SwiftUI

/// Data validation on iPad, ported from the Mac's `SpreadsheetViewModel+Validation` and its
/// list code in `+CellNotes` (Nov 23): the rule on a cell, its dropdown list, and whether a typed
/// entry breaks it. The two copies should move into the engine so they can't drift apart.
extension WorkbookDocument {
  /// Longest list a dropdown shows, as on the Mac.
  static let dropdownItemLimit = 500

  /// The rule on this cell; the last one wins when rules overlap, as in other apps.
  func validationRule(at address: CellAddress) -> DataValidationRule? {
    activeSheet.fileExtras.dataValidations.last { $0.ranges.contains { $0.contains(address) } }
  }

  /// The rule's input message, shown under the formula bar while the cell is selected.
  func validationPrompt(at address: CellAddress) -> String? {
    guard let parts = validationRule(at: address)?.parts, parts.showInput,
      !(parts.prompt.isEmpty && parts.promptTitle.isEmpty)
    else { return nil }
    return [parts.promptTitle, parts.prompt].filter { !$0.isEmpty }.joined(separator: ": ")
  }

  /// The choices of the dropdown list on this cell, or nil when it has none.
  /// Data Validation…, as the Mac's: gives `range` the rule `parts`, replacing any rule there;
  /// nil clears it. One Undo step.
  func setValidation(
    _ parts: DataValidationRule.Parts?, on range: CellRange, undoManager: UndoManager?
  ) {
    guard refusal([range], structural: true) == nil else { return }
    var rules = DropdownLists.removingRules(
      from: activeSheet.fileExtras.dataValidations, in: [range])
    if let parts { rules.append(DataValidationRule(ranges: [range], parts: parts)) }
    guard rules != activeSheet.fileExtras.dataValidations else { return }
    var copy = workbook
    copy.activeSheet.fileExtras.dataValidations = rules
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(parts == nil ? "Clear Data Validation" : "Data Validation")
  }

  /// The list on `address`, for Dropdown List… to start from.
  func dropdownSource(at address: CellAddress) -> DropdownLists.Source? {
    validationRule(at: address).flatMap(DropdownLists.source(of:))
  }

  /// Dropdown List…, as the Mac's: gives `range` a list of choices, replacing any list it had;
  /// nil `source` removes the list. One Undo step. False when the sheet refuses it.
  @discardableResult
  func setDropdown(
    _ source: DropdownLists.Source?, on range: CellRange, undoManager: UndoManager?
  ) -> Bool {
    // A protected sheet keeps its rules, as in other spreadsheet apps.
    guard refusal([range], structural: true) == nil else { return false }
    let rules = activeSheet.fileExtras.dataValidations
    let next: [DataValidationRule]
    if let source {
      guard let set = DropdownLists.setting(source, on: [range], in: rules) else { return false }
      next = set
    } else {
      next = DropdownLists.removingLists(from: rules, in: [range])
    }
    guard next != rules else { return false }
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.fileExtras.dataValidations = next
    copy.activeSheet = sheet
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(source == nil ? "Remove Dropdown List" : "Dropdown List")
    return true
  }

  func dropdownItems(at address: CellAddress) -> [String]? {
    guard let rule = validationRule(at: address), rule.isList else { return nil }
    if let items = rule.inlineListItems {
      return Array(items.prefix(Self.dropdownItemLimit))
    }
    guard let source = rule.listSourceFormula else { return nil }
    return listItems(fromSource: source)
  }

  /// Values in the cells a list rule points at, such as `$F$2:$F$9`, `Lists!$A$1:$A$5` or a name.
  private func listItems(fromSource source: String) -> [String]? {
    var text = source.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("=") { text.removeFirst() }
    let named =
      workbook.namedRanges[text.uppercased()]
      ?? DefinedNameFormula.make(
        name: "List", formula: text, sheets: workbook.sheets, localSheet: activeSheet.name)
    guard named.resolvesToRange,
      let sheetIndex = workbook.sheets.firstIndex(where: {
        $0.name.caseInsensitiveCompare(named.sheetName) == .orderedSame
      })
    else { return nil }
    let sheet = workbook.sheets[sheetIndex]
    let isActive = sheetIndex == workbook.activeSheetIndex
    let n = named.range.normalized
    var items: [String] = []
    rows: for row in n.minRow...n.maxRow {
      for col in n.minCol...n.maxCol {
        let address = CellAddress(row: row, col: col)
        let cell = sheet.cell(at: address)
        let text =
          isActive
          ? displayText(at: address)
          : (cell.importedFormulaResult ?? (FormulaSyntax.isFormula(cell.raw) ? "" : cell.raw))
        if !text.isEmpty { items.append(text) }
        if items.count >= Self.dropdownItemLimit { break rows }
      }
      // A whole-column source stops at the end of the data.
      if row > sheet.maxPopulatedRow { break }
    }
    return items
  }

  /// The rule `text` breaks if typed into `address`, when that rule shows an alert.
  func brokenValidationRule(for text: String, at address: CellAddress) -> DataValidationRule? {
    guard let rule = validationRule(at: address) else { return nil }
    let parts = rule.parts
    guard parts.showError, parts.kind != .any else { return nil }
    // Clearing a cell is not an entry, and a formula is checked by its owner, not here.
    guard !text.isEmpty, !FormulaSyntax.isFormula(text) else { return nil }
    return passes(text, rule: rule, parts: parts, at: address) ? nil : rule
  }

  /// What typing `text` puts in the cell, as the rule sees it.
  private static func enteredValue(_ text: String) -> CellValue {
    if text.hasPrefix("'") { return .string(String(text.dropFirst())) }
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    if let number = Double(trimmed) { return .number(number) }
    if let reading = TypedEntry.read(trimmed) { return .number(reading.value) }
    if let serial = FormulaEvaluator.dateSerial(trimmed) { return .number(serial) }
    if trimmed.caseInsensitiveCompare("TRUE") == .orderedSame { return .bool(true) }
    if trimmed.caseInsensitiveCompare("FALSE") == .orderedSame { return .bool(false) }
    return .string(text)
  }

  private func limit(_ formula: String, rule: DataValidationRule, at address: CellAddress)
    -> Double?
  {
    let trimmed = formula.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }
    if let number = Double(trimmed) { return number }
    if let serial = FormulaEvaluator.dateSerial(trimmed) { return serial }
    let origin =
      rule.ranges.first.map { CellAddress(row: $0.normalized.minRow, col: $0.normalized.minCol) }
      ?? address
    return engine.evaluateConditionalFormula(
      trimmed, at: address, relativeTo: origin, sheet: activeSheet
    ).asNumber
  }

  private func passes(
    _ text: String, rule: DataValidationRule, parts: DataValidationRule.Parts,
    at address: CellAddress
  ) -> Bool {
    let value = Self.enteredValue(text)
    switch parts.kind {
    case .any:
      return true
    case .list:
      guard let items = dropdownItems(at: address) else { return true }
      let entered = text.trimmingCharacters(in: .whitespaces)
      return items.contains { $0.caseInsensitiveCompare(entered) == .orderedSame }
    case .custom:
      let origin =
        rule.ranges.first.map { CellAddress(row: $0.normalized.minRow, col: $0.normalized.minCol) }
        ?? address
      let result = engine.evaluateConditionalFormula(
        parts.formula1, at: address, relativeTo: origin, sheet: activeSheet,
        replacing: (address, value))
      switch result {
      case .bool(let b): return b
      case .number(let n): return n != 0
      default: return false
      }
    case .whole, .decimal, .date, .time, .textLength:
      let measured: Double
      if parts.kind == .textLength {
        let shown: String
        switch value {
        case .number: shown = value.displayString
        case .string(let s): shown = s
        default: shown = text
        }
        measured = Double(shown.count)
      } else {
        guard case .number(let n) = value else { return false }
        if parts.kind == .whole, n != n.rounded() { return false }
        measured = n
      }
      guard let low = limit(parts.formula1, rule: rule, at: address) else { return true }
      let high = limit(parts.formula2, rule: rule, at: address) ?? low
      switch parts.comparison {
      case .between: return measured >= min(low, high) && measured <= max(low, high)
      case .notBetween: return measured < min(low, high) || measured > max(low, high)
      case .equal: return measured == low
      case .notEqual: return measured != low
      case .greaterThan: return measured > low
      case .lessThan: return measured < low
      case .greaterThanOrEqual: return measured >= low
      case .lessThanOrEqual: return measured <= low
      }
    }
  }
}

/// An entry a validation rule refuses or questions, and the alert it asks for.
struct ValidationQuestion: Identifiable {
  let id = UUID()
  let parts: DataValidationRule.Parts
  let entry: String
  let address: CellAddress
  let moveDown: Bool

  /// The rule's own title and message, or the Mac's (`ValidationAlertSheet`).
  var title: String {
    if !parts.errorTitle.isEmpty { return parts.errorTitle }
    switch parts.alertStyle {
    case .stop: return String(localized: "That entry isn't allowed here")
    case .warning: return String(localized: "Keep this entry?")
    case .information: return String(localized: "That entry doesn't match the rule")
    }
  }

  var message: String {
    let rule =
      parts.error.isEmpty
      ? String(localized: "It doesn't match the rule for this cell.") : parts.error
    let body: String
    switch parts.alertStyle {
    case .stop: body = rule
    case .warning:
      body = parts.errorTitle.isEmpty ? rule : rule + String(localized: " Keep it anyway?")
    case .information: body = rule + String(localized: " It's kept unless you cancel.")
    }
    return String(localized: "\"\(entry)\" in \(address.a1)\n\n") + body
  }

  var keepTitle: String { parts.alertStyle == .warning ? "Keep" : "OK" }

  /// Nil for Stop, which only refuses.
  var cancelTitle: String? {
    switch parts.alertStyle {
    case .stop: return nil
    case .warning: return "Don't Keep"
    case .information: return "Cancel"
    }
  }
}
