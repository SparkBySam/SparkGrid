import AppKit
import SparkGridCore

/// Dropdown lists, comments and links a file carries on its cells.
extension SpreadsheetViewModel {
  /// Longest list a dropdown shows.
  static let dropdownItemLimit = 500

  /// The list rule on this cell; the last one wins when rules overlap, as in other apps.
  func listRule(at address: CellAddress) -> DataValidationRule? {
    let rules = activeSheet.fileExtras.dataValidations
    guard !rules.isEmpty else { return nil }
    return rules.last { $0.isList && $0.ranges.contains { $0.contains(address) } }
  }

  /// The choices of the dropdown list on this cell, or nil when it has none.
  func dropdownItems(at address: CellAddress) -> [String]? {
    guard let rule = listRule(at: address) else { return nil }
    if let items = rule.inlineListItems {
      return Array(items.prefix(Self.dropdownItemLimit))
    }
    guard let source = rule.listSourceFormula else { return nil }
    return listItems(fromSource: source)
  }

  /// Values in the cells a list rule points at, such as `$F$2:$F$9`, `Lists!$A$1:$A$5`, or a name.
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
          ? displayString(at: address)
          : (cell.importedFormulaResult ?? (FormulaSyntax.isFormula(cell.raw) ? "" : cell.raw))
        if !text.isEmpty { items.append(text) }
        if items.count >= Self.dropdownItemLimit { break rows }
      }
      // A whole-column source stops at the end of the data.
      if row > sheet.maxPopulatedRow { break }
    }
    return items
  }

  /// Puts a dropdown choice in the selected cell, as typing it would.
  func chooseDropdownItem(_ item: String, at address: CellAddress) {
    commitEditIfNeeded()
    setCellValue(item, at: address)
    syncEditTextFromSelection()
  }

  func comment(at address: CellAddress) -> CellComment? {
    let comments = activeSheet.fileExtras.comments
    guard !comments.isEmpty else { return nil }
    let anchor = activeSheet.mergeAnchor(for: address)
    return comments.first { $0.address == anchor }
  }

  func hyperlink(at address: CellAddress) -> CellHyperlink? {
    let links = activeSheet.fileExtras.hyperlinks
    guard !links.isEmpty else { return nil }
    return links.last { $0.range.contains(address) }
  }

  /// Text shown when the pointer rests on a cell with a comment or a link.
  func noteToolTip(at address: CellAddress) -> String? {
    var parts: [String] = []
    if let prompt = validationPrompt(at: address) { parts.append(prompt) }
    if let comment = comment(at: address) {
      parts.append(comment.author.isEmpty ? comment.text : "\(comment.author): \(comment.text)")
    }
    if let link = followableLink(at: address) {
      var line = String(localized: "Command-click to open.")
      if let tip = link.tooltip, !tip.isEmpty {
        line = tip + "\n" + line
      } else if let target = link.outsideTarget {
        line = (target.hasPrefix("mailto:") ? String(target.dropFirst(7)) : target) + "\n" + line
      } else if let location = link.place {
        line = String(localized: "Go to \(location)\n") + line
      }
      parts.append(line)
    }
    return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
  }
}

extension SpreadsheetViewModel {
  /// True when the cell has a dropdown list. Cheaper than reading the list.
  func hasDropdown(at address: CellAddress) -> Bool { listRule(at: address) != nil }
}

// MARK: - Making and changing dropdown lists and comments

extension SpreadsheetViewModel {
  /// Where a dropdown list's choices come from.
  /// Where a dropdown's choices come from: typed in, or cells (the engine's, shared with iPad).
  typealias DropdownSource = DropdownLists.Source

  /// The selection's ranges, for rules and comments.
  private var targetRanges: [CellRange] {
    selectionRanges.isEmpty ? [selectionRange] : selectionRanges
  }

  /// The list rule on the selected cell, if any.
  var selectedDropdownSource: DropdownSource? {
    listRule(at: selectionAnchor).flatMap(DropdownLists.source(of:))
  }

  /// Gives the selected cells a dropdown list, replacing any list they had.
  func setDropdown(_ source: DropdownSource) {
    let ranges = targetRanges
    guard
      let rules = DropdownLists.setting(
        source, on: ranges, in: activeSheet.fileExtras.dataValidations)
    else { return }
    updateFileExtras(actionName: "Dropdown List") { $0.dataValidations = rules }
    notifyGridRefresh()
  }

  /// Removes dropdown lists from the selected cells. The rest of each list stays.
  func removeDropdown() {
    let ranges = targetRanges
    updateFileExtras(actionName: "Remove Dropdown List") { extras in
      extras.dataValidations = DropdownLists.removingLists(from: extras.dataValidations, in: ranges)
    }
    notifyGridRefresh()
  }

  /// The comment on the selected cell, if any.
  var selectedComment: CellComment? { comment(at: selectionAnchor) }

  /// Adds or replaces the selected cell's comment. Empty text removes it.
  func setComment(_ text: String) {
    let address = activeSheet.mergeAnchor(for: selectionAnchor)
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let author = NSFullUserName()
    updateFileExtras(actionName: trimmed.isEmpty ? "Delete Comment" : "Comment") { extras in
      let existing = extras.comments.firstIndex { $0.address == address }
      if trimmed.isEmpty {
        if let existing { extras.comments.remove(at: existing) }
      } else if let existing {
        extras.comments[existing].text = trimmed
      } else {
        extras.comments.append(CellComment(address: address, author: author, text: trimmed))
      }
    }
    notifyGridRefresh()
  }

  func deleteComment() { setComment("") }
}
