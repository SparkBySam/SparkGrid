import AppKit
import Foundation
import SparkGridCore

#if DEBUG
  /// Checks for the bugs Sam found on Dec 3: ⌘-drag across headers, deleting several ⌘-picked
  /// columns, and What's New coming back at every launch.
  extension BugBashRunner {
    @MainActor
    static func dec3Checks() -> [Result] {
      [
        commandDragHeadersAddAndDelete(.columns),
        commandDragHeadersAddAndDelete(.rows),
        whatsNewOnlyForANewerVersion(),
      ]
    }

    enum HeaderAxis { case columns, rows }

    /// Column B (or row 2), then ⌘-click D and ⌘-drag to E: B, D and E are selected, and Delete
    /// Columns (or Rows) removes all three in one undo.
    @MainActor
    private static func commandDragHeadersAddAndDelete(_ axis: HeaderAxis) -> Result {
      let name = "⌘-drag headers add, delete removes all (\(axis))"
      var sheet = Sheet(name: "H")
      let labels = ["a", "b", "c", "d", "e", "f"]
      func at(_ i: Int) -> CellAddress {
        axis == .columns ? CellAddress(row: 0, col: i) : CellAddress(row: i, col: 0)
      }
      for (i, label) in labels.enumerated() { sheet.setCell(Cell(raw: label), at: at(i)) }
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      let undo = UndoManager()
      undo.groupsByEvent = false
      vm.undoManager = undo

      let added: Bool
      switch axis {
      case .columns:
        vm.selectColumn(1)
        added = vm.commandClickColumn(3)
        vm.extendAddedColumns(from: 3, to: 4)
      case .rows:
        vm.selectRow(1)
        added = vm.commandClickRow(3)
        vm.extendAddedRows(from: 3, to: 4)
      }
      let picked = (0..<labels.count).filter {
        axis == .columns ? vm.isColumnInSelection($0) : vm.isRowInSelection($0)
      }
      guard added, picked == [1, 3, 4] else {
        return Result(name: name, passed: false, detail: "selected \(picked)")
      }

      undo.beginUndoGrouping()
      switch axis {
      case .columns: vm.deleteSelectedColumns()
      case .rows: vm.deleteSelectedRows()
      }
      undo.endUndoGrouping()
      let left = (0..<3).map { vm.activeSheet.cell(at: at($0)).raw }
      guard left == ["a", "c", "f"] else {
        return Result(name: name, passed: false, detail: "left \(left)")
      }
      undo.undo()
      let back = (0..<labels.count).map { vm.activeSheet.cell(at: at($0)).raw }
      guard back == labels else {
        return Result(name: name, passed: false, detail: "after undo \(back)")
      }
      return Result(name: name, passed: true, detail: "kept a, c, f; one undo brings all back")
    }

    /// What's New shows once for a newer version, never for an older copy opened after a newer
    /// one, and 1.10 counts as after 1.9.
    @MainActor
    private static func whatsNewOnlyForANewerVersion() -> Result {
      let name = "What's New only for a newer version"
      let never: () -> Bool = { false }
      var wrong: [String] = []
      if LaunchIntro.screen(current: "1.8", lastSeen: "1.7", usedBefore: never) != .whatsNew {
        wrong.append("1.8 after 1.7")
      }
      if LaunchIntro.screen(current: "1.8", lastSeen: "1.8", usedBefore: never) != nil {
        wrong.append("1.8 again")
      }
      if LaunchIntro.screen(current: "1.7", lastSeen: "1.8", usedBefore: never) != nil {
        wrong.append("1.7 after 1.8")
      }
      if LaunchIntro.screen(current: "1.8", lastSeen: nil, usedBefore: never) != .welcome {
        wrong.append("first launch")
      }
      if !LaunchIntro.isNewer("1.10", than: "1.9") || LaunchIntro.isNewer("1.8", than: "1.8.1") {
        wrong.append("version order")
      }
      return Result(
        name: name, passed: wrong.isEmpty,
        detail: wrong.isEmpty ? "newer only, once" : "wrong: \(wrong.joined(separator: ", "))")
    }
  }
#endif
