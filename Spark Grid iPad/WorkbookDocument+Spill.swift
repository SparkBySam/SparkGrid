import Foundation
import SparkGridCore

/// FILTER, SORT, UNIQUE and other array formulas fill the cells below and beside them; this
/// writes each formula's results there, or marks it #SPILL! when something is in the way. A port
/// of the Mac's `SpreadsheetViewModel+Spill` (iPad, Nov 23); worked out from the formulas each
/// time, so it is not a step Undo goes through.
extension WorkbookDocument {
  func syncSpills() {
    guard !isSyncingSpills else { return }
    isSyncingSpills = true
    defer { isSyncingSpills = false }
    // Spilled values can feed other array formulas: again while anything changes, a few times.
    for _ in 0..<4 {
      var sheet = workbook.activeSheet
      let anchors = SpillLayout.anchors(in: sheet)
      guard
        !anchors.isEmpty || !sheet.fileExtras.spills.isEmpty
          || !sheet.fileExtras.blockedSpills.isEmpty
      else { return }
      var arrays: [CellAddress: ArrayResult] = [:]
      for anchor in anchors {
        arrays[anchor] = engine.spillArray(at: anchor, sheet: sheet, activeSheet: sheet)
      }
      let extrasBefore = sheet.fileExtras
      let outcome = SpillLayout.apply(arrays, to: &sheet)
      let changed = outcome.changedCells.union(outcome.changedAnchors)
        .union(SpillLayout.anchors(of: outcome.changedCells, in: sheet))
      guard !changed.isEmpty || sheet.fileExtras != extrasBefore else { return }
      // Formulas reading a spill (C1#, ANCHORARRAY(C1)) read it again once it is laid out.
      let readers = Self.spillReferenceReaders(in: sheet).subtracting(changed)
        .subtracting(anchors)
      replaceForSpill(sheet, changed: Array(changed))
      if !readers.isEmpty {
        replaceForSpill(workbook.activeSheet, changed: Array(readers))
      }
    }
  }

  /// Formulas on `sheet` with a spill reference: `C1#`, or `ANCHORARRAY(C1)` as files save it.
  static func spillReferenceReaders(in sheet: Sheet) -> Set<CellAddress> {
    var readers: Set<CellAddress> = []
    for entries in sheet.formulaIngestByColumn.values {
      for (address, raw) in entries
      where raw.contains("#") || raw.uppercased().contains("ANCHORARRAY(") {
        if raw.range(of: #"[A-Za-z]+\$?[0-9]+#"#, options: .regularExpression) != nil
          || raw.uppercased().contains("ANCHORARRAY(")
        {
          readers.insert(address)
        }
      }
    }
    return readers
  }
}
