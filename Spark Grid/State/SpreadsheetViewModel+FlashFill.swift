import AppKit
import SparkGridCore

/// Data › Flash Fill (⌘E, 1.9): fills the active cell's column from the pattern of the results
/// already typed in it, read off the other columns of the block (`FlashFill` in the engine).
extension SpreadsheetViewModel {
  /// What Flash Fill did, for the window's note and the bug test.
  enum FlashFillOutcome: Equatable {
    case filled(Int)
    case failed(FlashFill.Failure)
  }

  @discardableResult
  func flashFill() -> FlashFillOutcome {
    commitEditIfNeeded()
    let target = selectionAnchor.col
    guard let region = contiguousRegion(around: selectionAnchor)?.normalized,
      region.minCol <= target, target <= region.maxCol, region.maxCol > region.minCol
    else {
      return report(.failed(.noExamples))
    }
    let sourceColumns = (region.minCol...region.maxCol).filter { $0 != target }
    let rows = Array(region.minRow...region.maxRow)
    let sources = rows.map { row in
      sourceColumns.map { displayString(at: CellAddress(row: row, col: $0)) }
    }
    let targets: [String?] = rows.map { row in
      let address = CellAddress(row: row, col: target)
      return activeSheet.cell(at: address).raw.isEmpty ? nil : displayString(at: address)
    }
    var outcome = FlashFill.fill(sources: sources, targets: targets)
    // The block's first row is often its headers ("Name" over "Initials"): try again without it.
    if case .failure(let failure) = outcome, failure != .nothingToFill, rows.count > 2,
      targets[0] != nil
    {
      let retry = FlashFill.fill(
        sources: Array(sources.dropFirst()), targets: Array(targets.dropFirst()))
      switch retry {
      case .success(let fill):
        outcome = .success(
          FlashFill.Fill(
            values: Dictionary(uniqueKeysWithValues: fill.values.map { ($0 + 1, $1) })))
      case .failure(let again) where again != .noExamples:
        // Without the headers it says why: often two patterns that fit.
        outcome = .failure(again)
      case .failure:
        break
      }
    }
    switch outcome {
    case .failure(let failure):
      return report(.failed(failure))
    case .success(let fill):
      let grid = rows.indices.map { index -> [String] in
        [fill.values[index] ?? activeSheet.cell(at: CellAddress(row: rows[index], col: target)).raw]
      }
      pasteGrid(
        grid, at: CellAddress(row: region.minRow, col: target), adjustFormulas: false,
        actionName: "Flash Fill")
      selectRange(
        from: CellAddress(row: region.minRow, col: target),
        to: CellAddress(row: region.maxRow, col: target))
      return report(.filled(fill.values.count))
    }
  }

  private func report(_ outcome: FlashFillOutcome) -> FlashFillOutcome {
    switch outcome {
    case .filled(let count):
      flashFillNotice = String(
        localized:
          "Flash Fill filled \(count) \(count == 1 ? String(localized: "cell") : String(localized: "cells"))."
      )
    case .failed(let failure):
      NSSound.beep()
      switch failure {
      case .noExamples:
        flashFillNotice =
          String(
            localized:
              "Type one or two results next to your data, then choose Flash Fill in that column.")
      case .nothingToFill:
        flashFillNotice = String(localized: "There are no empty cells next to the data to fill.")
      case .noPattern:
        flashFillNotice = String(
          localized: "Flash Fill couldn't find how your results were made from the data.")
      case .ambiguous:
        flashFillNotice =
          String(
            localized:
              "More than one pattern fits. Type another example where they differ, then try again.")
      }
    }
    return outcome
  }
}
