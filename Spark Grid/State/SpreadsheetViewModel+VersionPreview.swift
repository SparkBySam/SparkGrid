import AppKit
import Foundation
import SparkGridCore

/// An earlier version shown in its own window, with the cells that differ from the workbook as
/// it is now shaded (Sam, Dec 4: "render what that version looked like/what changed like how
/// Sheets does"). The window holds a copy, so nothing done in it touches the workbook.
@MainActor
final class VersionPreview {
  /// When the version was kept, as Versions lists it ("Today at 4:12 PM").
  let title: String
  /// The workbook the version belongs to, for Restore.
  weak var source: SpreadsheetDocumentStore?
  /// The version, copied out of the Mac's version store.
  let versionURL: URL
  /// Every sheet's changes, from this version to the workbook as it is now.
  let sheets: [WorkbookComparison.SheetChanges]
  /// Changes by the sheet's name in this version, which is the name the window shows.
  private let byEarlierName: [String: WorkbookComparison.SheetChanges]
  private var cellsCache: [String: Set<CellAddress>] = [:]

  init(
    title: String, source: SpreadsheetDocumentStore?, versionURL: URL,
    sheets: [WorkbookComparison.SheetChanges]
  ) {
    self.title = title
    self.source = source
    self.versionURL = versionURL
    self.sheets = sheets
    var byName: [String: WorkbookComparison.SheetChanges] = [:]
    for sheet in sheets {
      if let earlier = sheet.earlierName { byName[earlier] = sheet }
    }
    byEarlierName = byName
  }

  func changes(onSheetNamed name: String) -> WorkbookComparison.SheetChanges? {
    byEarlierName[name]
  }

  func changedCells(onSheetNamed name: String) -> Set<CellAddress> {
    if let cached = cellsCache[name] { return cached }
    let cells = Set(changes(onSheetNamed: name)?.cells.map(\.address) ?? [])
    cellsCache[name] = cells
    return cells
  }

  /// Sheets made after this version, which the window can't show.
  var sheetsAddedSince: [String] {
    sheets.filter { $0.status == .added }.map(\.name)
  }
}

extension SpreadsheetViewModel {
  /// Cells shaded on the active sheet: those that differ from the workbook as it is now.
  var versionPreviewCells: Set<CellAddress> {
    versionPreview?.changedCells(onSheetNamed: activeSheet.name) ?? []
  }

  /// `Version of Today at 4:12 PM: 12 cells differ from now`, for the bottom bar.
  var versionPreviewSummary: String? {
    guard let preview = versionPreview else { return nil }
    let changes = preview.changes(onSheetNamed: activeSheet.name)
    var text = String(localized: "Version of \(preview.title): ")
    switch changes?.status {
    case .removed?:
      text += String(localized: "this sheet has since been deleted")
    case .renamed?:
      text += String(localized: "this sheet is now \u{201C}\(changes?.name ?? "")\u{201D}, ")
      text += cellsText(changes?.changedCellCount ?? 0)
    default:
      text += cellsText(changes?.changedCellCount ?? 0)
    }
    let added = preview.sheetsAddedSince
    if !added.isEmpty {
      text +=
        added.count == 1
        ? String(localized: "; 1 sheet added since")
        : String(localized: "; \(added.count) sheets added since")
    }
    return text
  }

  private func cellsText(_ count: Int) -> String {
    switch count {
    case 0: return String(localized: "no cells differ from now")
    case 1: return String(localized: "1 cell differs from now")
    default: return String(localized: "\(count) cells differ from now")
    }
  }

  /// What the active cell holds now, when it differs: `Now: 950`, `Now: empty`.
  var versionPreviewNowText: String? {
    guard let preview = versionPreview,
      let change = preview.changes(onSheetNamed: activeSheet.name)?.cells.first(where: {
        $0.address == selectionAnchor
      })
    else { return nil }
    switch change.kind {
    case .formatted: return String(localized: "\(change.address.a1): formatting changed since")
    case .removed: return String(localized: "\(change.address.a1) now: empty")
    case .added, .edited: return String(localized: "\(change.address.a1) now: \(change.after)")
    }
  }

  /// Moves to the next (or previous) shaded cell, wrapping around the sheet.
  func stepVersionChange(forward: Bool) {
    guard let cells = versionPreview?.changes(onSheetNamed: activeSheet.name)?.cells,
      !cells.isEmpty
    else { return }
    let anchor = selectionAnchor
    let next: CellAddress
    if forward {
      next = cells.first(where: { $0.address > anchor })?.address ?? cells[0].address
    } else {
      next = cells.last(where: { $0.address < anchor })?.address ?? cells[cells.count - 1].address
    }
    select(next)
    requestScrollSelectionIntoView()
  }

  func showVersionPreview(_ preview: VersionPreview) {
    versionPreview = preview
    notifyGridRefresh()
  }

  func closeVersionPreview() {
    guard versionPreview != nil else { return }
    versionPreview = nil
    notifyGridRefresh()
  }

  /// Puts this version back in place of the workbook it came from, with one Undo there, and
  /// brings that window forward.
  @discardableResult
  func restoreVersionPreview() -> Bool {
    guard let preview = versionPreview,
      let source = preview.source,
      let target = source.activeViewModel,
      let workbook = try? SpreadsheetDocumentStore.readDocument(at: preview.versionURL).workbook
    else { return false }
    let before = target.workbook
    target.workbook = workbook
    target.registerWorkbookStructureUndo(before: before, action: "Restore Version")
    target.notifyGridRefresh()
    WorkbookWindows.shared.window(of: source)?.makeKeyAndOrderFront(nil)
    return true
  }
}
