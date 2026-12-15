import SparkGridCore
import UIKit

/// Defined names and adding or removing links on iPad (Nov 24), as the Mac's Name Manager and
/// Insert › Link.
extension WorkbookDocument {
  // MARK: - Names

  var definedNames: [NamedRange] {
    workbook.namedRanges.values.sorted {
      $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
  }

  /// Why a name can't be used, or nil when it can: letters, digits and _, starting with a letter,
  /// not a cell address.
  func nameProblem(_ name: String) -> String? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = trimmed.first else { return String(localized: "Type a name.") }
    guard first.isLetter || first == "_",
      trimmed.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." })
    else { return String(localized: "Names use letters, numbers and _, and start with a letter.") }
    if A1Reference.parseAddress(trimmed) != nil {
      return String(localized: "\(trimmed) is a cell address.")
    }
    return nil
  }

  /// Names `range` on the sheet in front, replacing a name spelled the same. One Undo step.
  func defineName(_ name: String, range: CellRange, undoManager: UndoManager?) {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard nameProblem(trimmed) == nil else { return }
    var copy = workbook
    copy.setNamedRange(NamedRange(name: trimmed, sheetName: activeSheet.name, range: range))
    replaceRebuilding(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Define Name"))
  }

  func deleteName(_ name: String, undoManager: UndoManager?) {
    var copy = workbook
    copy.removeNamedRange(named: name)
    replaceRebuilding(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Delete Name"))
  }

  // MARK: - Links

  /// The Mac's link blue.
  static let linkTextColor = CodableColor(
    red: 5.0 / 255, green: 99.0 / 255, blue: 193.0 / 255, alpha: 1)

  /// Links `range` to a web address or a place in the workbook (`Sheet2!A1` or a name). Empty
  /// cells show the address. One Undo step.
  @discardableResult
  func setLink(
    web: String?, place: String?, text: String, range: CellRange, undoManager: UndoManager?
  ) -> Bool {
    guard refusal([range], permission: .insertHyperlinks) == nil else { return false }
    let link: CellHyperlink
    let shownDefault: String
    if let web, let target = Self.webAddress(from: web) {
      link = CellHyperlink(range: range, target: target)
      shownDefault = target.hasPrefix("mailto:") ? String(target.dropFirst(7)) : target
    } else if let place = place?.trimmingCharacters(in: .whitespaces), !place.isEmpty {
      link = CellHyperlink(range: range, location: place)
      shownDefault = place
    } else {
      return false
    }
    let n = range.normalized
    let anchor = CellAddress(row: n.minRow, col: n.minCol)
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.fileExtras.hyperlinks.removeAll {
      let l = $0.range.normalized
      return l.minRow >= n.minRow && l.maxRow <= n.maxRow && l.minCol >= n.minCol
        && l.maxCol <= n.maxCol
    }
    sheet.fileExtras.hyperlinks.append(link)
    var cell = sheet.cell(at: anchor)
    let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !FormulaSyntax.isFormula(cell.raw) {
      if !wanted.isEmpty { cell.raw = wanted } else if cell.raw.isEmpty { cell.raw = shownDefault }
    }
    var format = cell.format ?? CellFormat()
    format.textColor = Self.linkTextColor
    format.underline = true
    cell.format = format
    sheet.setCell(cell, at: anchor)
    copy.activeSheet = sheet
    replaceKeepingCells(with: copy, changed: [anchor], undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Insert Link"))
    return true
  }

  /// Takes links off the range; the text stays, without the link blue and underline.
  func removeLinks(in range: CellRange, undoManager: UndoManager?) {
    let n = range.normalized
    let touched = activeSheet.fileExtras.hyperlinks.filter {
      let l = $0.range.normalized
      return l.minRow <= n.maxRow && l.maxRow >= n.minRow && l.minCol <= n.maxCol
        && l.maxCol >= n.minCol
    }
    guard !touched.isEmpty, refusal([range], permission: .insertHyperlinks) == nil else { return }
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.fileExtras.hyperlinks.removeAll { touched.contains($0) }
    for link in touched {
      for address in link.range.allAddresses() {
        var cell = sheet.cell(at: address)
        guard var format = cell.format else { continue }
        if format.textColor == Self.linkTextColor { format.textColor = nil }
        format.underline = false
        cell.format = format
        sheet.setCell(cell, at: address)
      }
    }
    copy.activeSheet = sheet
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Remove Link"))
  }
}
