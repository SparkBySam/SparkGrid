import SparkGridCore
import UIKit

/// Range locks and edit ranges on iPad (Nov 25), with the Mac's rules. A range lock keeps its
/// cells from any change, protected sheet or not; an edit range stays open to typing on a
/// protected sheet, with or without a password. Both are saved with the sheet.
extension WorkbookDocument {
  /// Range locks `range` touches.
  func rangeLocks(touching range: CellRange) -> [RangeLock] {
    activeSheet.fileExtras.rangeLocks.filter { $0.intersects(range) }
  }

  /// Locks `range` on its own, with an optional password. Undo is emptied afterwards, as the
  /// Mac does, so Undo can't take a lock off without its password.
  func lockRange(_ range: CellRange, name: String, password: String?, undoManager: UndoManager?) {
    let n = range.normalized
    let cells = CellRange(
      start: CellAddress(row: n.minRow, col: n.minCol),
      end: CellAddress(row: n.maxRow, col: n.maxCol))
    let label = name.trimmingCharacters(in: .whitespaces)
    let lock = RangeLock(
      name: label.isEmpty ? cells.a1Label : label, ranges: [cells],
      passwordHash: password.flatMap { $0.isEmpty ? nil : SheetProtection.legacyHash($0) })
    changeClearingUndo("Lock Range", undoManager) { $0.rangeLocks.append(lock) }
  }

  /// False when the password doesn't fit.
  @discardableResult
  func removeRangeLock(_ id: UUID, password: String, undoManager: UndoManager?) -> Bool {
    guard let lock = activeSheet.fileExtras.rangeLocks.first(where: { $0.id == id }) else {
      return false
    }
    if let hash = lock.passwordHash, SheetProtection.legacyHash(password) != hash { return false }
    changeClearingUndo("Remove Range Lock", undoManager) {
      $0.rangeLocks.removeAll { $0.id == id }
    }
    return true
  }

  // MARK: Edit ranges

  private func editKey(_ range: EditableRange) -> String {
    "\(activeSheet.id.uuidString)|\(range.name.lowercased())"
  }

  /// Open for typing on a protected sheet: no password, or its password given since opening.
  func isOpen(_ range: EditableRange) -> Bool {
    !range.hasPassword || unlockedEditRanges.contains(editKey(range))
  }

  /// Edit ranges `range` touches.
  func editRanges(touching range: CellRange) -> [EditableRange] {
    activeSheet.fileExtras.editableRanges.filter { editable in
      editable.ranges.contains { RangeLock(name: "", ranges: [$0]).intersects(range) }
    }
  }

  /// Adds `range` as an edit range, as other apps' Allow Edit Ranges. Only on an unprotected
  /// sheet, as in other apps; one Undo step.
  func addEditRange(_ range: CellRange, name: String, password: String?, undoManager: UndoManager?)
  {
    guard !isSheetProtected else { return }
    let n = range.normalized
    let cells = CellRange(
      start: CellAddress(row: n.minRow, col: n.minCol),
      end: CellAddress(row: n.maxRow, col: n.maxCol))
    var label = name.trimmingCharacters(in: .whitespaces)
    let existing = Set(activeSheet.fileExtras.editableRanges.map { $0.name.lowercased() })
    if label.isEmpty || existing.contains(label.lowercased()) {
      var number = activeSheet.fileExtras.editableRanges.count + 1
      while existing.contains("range\(number)") { number += 1 }
      label = label.isEmpty ? "Range\(number)" : "\(label) \(number)"
    }
    let attributes =
      password.flatMap { $0.isEmpty ? nil : #"password="\#(SheetProtection.legacyHash($0))""# }
      ?? ""
    let editable = EditableRange(name: label, ranges: [cells], passwordAttributes: attributes)
    var copy = workbook
    copy.activeSheet.fileExtras.editableRanges.append(editable)
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Allow Edit Range"))
  }

  func removeEditRange(named name: String, undoManager: UndoManager?) {
    guard !isSheetProtected else { return }
    var copy = workbook
    copy.activeSheet.fileExtras.editableRanges.removeAll {
      $0.name.caseInsensitiveCompare(name) == .orderedSame
    }
    guard copy.activeSheet.fileExtras != activeSheet.fileExtras else { return }
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Remove Edit Range"))
  }

  /// Opens an edit range for typing until the file is closed. False when the password is wrong.
  @discardableResult
  func unlockEditRange(named name: String, password: String) -> Bool {
    guard
      let range = activeSheet.fileExtras.editableRanges.first(where: {
        $0.name.caseInsensitiveCompare(name) == .orderedSame
      }), SheetProtection.verify(password, against: range.xml)
    else { return false }
    unlockedEditRanges.insert(editKey(range))
    notice = nil
    return true
  }

  /// A change that Undo mustn't reverse: recorded so the file saves, then Undo is emptied once
  /// the tap's undo group has closed.
  private func changeClearingUndo(
    _ actionName: String, _ undoManager: UndoManager?, _ change: (inout SheetFileExtras) -> Void
  ) {
    var copy = workbook
    change(&copy.activeSheet.fileExtras)
    guard copy.activeSheet.fileExtras != activeSheet.fileExtras else { return }
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(actionName)
    DispatchQueue.main.async { undoManager?.removeAllActions() }
  }
}
