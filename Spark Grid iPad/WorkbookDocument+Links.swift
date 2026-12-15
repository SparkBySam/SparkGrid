import SparkGridCore
import SwiftUI

/// Links on iPad, ported from the Mac's `SpreadsheetViewModel+Links` (Nov 23): a cell's link
/// from the file, or the address of its =HYPERLINK(…), and where it goes.
extension WorkbookDocument {
  func hyperlink(at address: CellAddress) -> CellHyperlink? {
    let links = activeSheet.fileExtras.hyperlinks
    guard !links.isEmpty else { return nil }
    return links.last { $0.range.contains(address) }
  }

  /// The link a cell can follow: its own, or one its =HYPERLINK formula makes.
  func followableLink(at address: CellAddress) -> CellHyperlink? {
    if let link = hyperlink(at: address) { return link }
    guard let target = hyperlinkFormulaTarget(at: address) else { return nil }
    let range = CellRange(start: address, end: address)
    if target.hasPrefix("#") {
      return CellHyperlink(range: range, location: String(target.dropFirst()))
    }
    if Self.workbookPlace(target, in: workbook) != nil, !target.contains(":/") {
      return CellHyperlink(range: range, location: target)
    }
    return CellHyperlink(range: range, target: Self.webAddress(from: target) ?? target)
  }

  /// The first argument of a cell's =HYPERLINK(address, [text]), worked out.
  private func hyperlinkFormulaTarget(at address: CellAddress) -> String? {
    let raw = activeSheet.cell(at: address).raw
    guard FormulaSyntax.isFormula(raw),
      let expr = try? FormulaParser.parse(raw),
      case .call(let name, let args) = expr,
      name.uppercased() == "HYPERLINK", !args.isEmpty
    else { return nil }
    if case .string(let text) = args[0] { return text }
    // IF(TRUE, a, b) is a; the rest of the formula is evaluated as written.
    guard let open = raw.range(of: "HYPERLINK(", options: .caseInsensitive) else { return nil }
    let rewritten = "=IF(TRUE," + raw[open.upperBound...]
    let value = engine.evaluateConditionalFormula(
      rewritten, at: address, relativeTo: address, sheet: activeSheet)
    let text: String
    switch value {
    case .blank: text = ""
    case .error(let error): text = error.displayCode
    case .bool(let flag): text = flag ? "TRUE" : "FALSE"
    case .number, .string: text = value.displayString
    }
    return text.isEmpty ? nil : text
  }

  /// `example.com` becomes `https://example.com`, `pat@example.com` a mail link.
  static func webAddress(from text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
    if trimmed.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#, options: .regularExpression) != nil {
      return trimmed
    }
    if trimmed.contains("@"), !trimmed.contains("/") { return "mailto:" + trimmed }
    return "https://" + trimmed
  }

  /// The sheet and range a place names: `Sheet2!B4`, `'Q1 Sales'!A1:C9`, `B4` or a name.
  static func workbookPlace(_ place: String, in workbook: Workbook, activeSheet: String? = nil)
    -> (sheet: String, range: CellRange)?
  {
    var text = place.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("#") { text.removeFirst() }
    if text.hasPrefix("=") { text.removeFirst() }
    guard !text.isEmpty else { return nil }
    if let named = workbook.namedRanges[text.uppercased()], named.resolvesToRange {
      return (named.sheetName, named.range)
    }
    let ends: (FormulaRef, FormulaRef)
    if let pair = A1Reference.parseFormulaRange(text) {
      ends = pair
    } else if let ref = A1Reference.parseFormulaRef(text) {
      ends = (ref, ref)
    } else {
      return nil
    }
    let sheetName = ends.0.sheet ?? activeSheet ?? workbook.activeSheet.name
    guard
      workbook.sheets.contains(where: {
        $0.name.caseInsensitiveCompare(sheetName) == .orderedSame
      })
    else { return nil }
    return (sheetName, CellRange(start: ends.0.address, end: ends.1.address))
  }

  /// A web or mail address to open, or nil when the link is a place in the workbook or a kind
  /// Spark Grid doesn't open (files), as on the Mac.
  static func openableURL(_ link: CellHyperlink) -> URL? {
    guard let target = link.outsideTarget, let url = URL(string: target),
      let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme)
    else { return nil }
    return url
  }

  /// Where a workbook link goes: the sheet's index and the range, when the sheet shows.
  func linkPlace(_ link: CellHyperlink) -> (sheet: Int, range: CellRange)? {
    guard let location = link.place,
      let place = Self.workbookPlace(location, in: workbook, activeSheet: activeSheet.name),
      let index = workbook.sheets.firstIndex(where: {
        $0.name.caseInsensitiveCompare(place.sheet) == .orderedSame
      }), !workbook.sheets[index].isHidden
    else { return nil }
    return (index, place.range)
  }

  /// What the link strip says: the address without `mailto:`, or the place.
  static func linkLabel(_ link: CellHyperlink) -> String {
    if let target = link.outsideTarget {
      return target.hasPrefix("mailto:") ? String(target.dropFirst(7)) : target
    }
    return link.place.map { String(localized: "Go to \($0)") } ?? String(localized: "Link")
  }
}
