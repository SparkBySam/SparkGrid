import AppKit
import SparkGridCore

/// Edit › Select Blank Cells: the empty cells in the selection, or in the part of the sheet that
/// holds data when one cell is selected (asked for on Reddit, Nov 19). Typing then fills the
/// first; Delete Rows removes their rows. The search is the engine's `BlankCells`, shared with
/// iPad.
extension SpreadsheetViewModel {
  func selectBlankCells() {
    let result = BlankCells.find(in: selectionRanges, of: activeSheet)
    guard case .ranges(let ranges) = result else {
      tellNoBlankCells(result.message ?? "")
      return
    }
    replaceSelection(withRanges: ranges)
  }

  private func tellNoBlankCells(_ message: String) {
    let alert = NSAlert()
    alert.messageText = String(localized: "No blank cells selected")
    alert.informativeText = message
    alert.alertStyle = .informational
    alert.addButton(withTitle: String(localized: "OK"))
    if let window = NSApp.keyWindow {
      alert.beginSheetModal(for: window)
    } else {
      alert.runModal()
    }
  }
}
