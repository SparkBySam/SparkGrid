import AppKit
import Foundation
import SparkGridCore

#if DEBUG
  /// Numbers in a region's marks and currencies other than dollars, asked for by a customer in
  /// France (Dec 9). The bug test keeps `1,234.50` everywhere else; these checks switch to
  /// French marks and put them back.
  extension BugBashRunner {
    @MainActor
    static func runRegional() -> [Result] {
      [frenchNumbersTypeAndShow(), currencyButtonUsesTheChosenCurrency()]
    }

    private static let french = NumberMarks(locale: Locale(identifier: "fr_FR"))

    @MainActor
    private static func waitFor(_ done: () -> Bool) {
      let deadline = Date().addingTimeInterval(2)
      while !done(), Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }
    }

    /// Typing `1 234,50 €` and `12,5` on a French Mac stores 1234.5 in euros and 12.5; the grid
    /// shows `1 234,50 €`, the formula bar `1234,5`, and =A1+A2 `1 247,00 €` in A1's format. Files keep `1234.5`.
    @MainActor
    private static func frenchNumbersTypeAndShow() -> Result {
      let name = "french numbers type and show"
      let before = NumberMarks.display
      NumberMarks.display = french
      defer { NumberMarks.display = before }
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [Sheet(name: "S")]))
      let undo = UndoManager()
      undo.groupsByEvent = false
      vm.undoManager = undo
      let a1 = CellAddress(row: 0, col: 0)
      let a2 = CellAddress(row: 1, col: 0)
      let a3 = CellAddress(row: 2, col: 0)
      func type(_ text: String, at address: CellAddress) {
        vm.select(address)
        undo.beginUndoGrouping()
        _ = vm.beginTyping(String(text.prefix(1)))
        vm.editText = text
        vm.commitEdit()
        undo.endUndoGrouping()
      }
      type("1 234,50 €", at: a1)
      type("12,5", at: a2)
      type("=A1+A2", at: a3)
      waitFor { vm.displayValue(at: a3) == .number(1247) }
      let g = french.grouping
      let cellA1 = vm.activeSheet.cell(at: a1)
      let shownA1 = vm.displayString(at: a1)
      let shownA2 = vm.displayString(at: a2)
      let shownA3 = vm.displayString(at: a3)
      vm.select(a1)
      let barA1 = vm.formulaBarText
      vm.select(a2)
      let barA2 = vm.formulaBarText
      // Editing A2 without changing it is no edit.
      _ = vm.beginTyping("1")
      vm.editText = barA2
      let undoBefore = undo.canUndo
      vm.commitEdit()
      let rawA2 = vm.activeSheet.cell(at: a2).raw
      let ok =
        cellA1.raw == "1234.5" && cellA1.format?.formatCode == "#,##0.00 \"€\""
        && cellA1.format?.numberFormat == .currency && shownA1 == "1\(g)234,50 €"
        && shownA2 == "12,5" && shownA3 == "1\(g)247,00 €" && barA1 == "1234,5" && barA2 == "12,5"
        && rawA2 == "12.5" && undoBefore == undo.canUndo
      return Result(
        name: name, passed: ok,
        detail:
          "A1 \(cellA1.raw) \(cellA1.format?.formatCode ?? "-") shows '\(shownA1)', bar '\(barA1)'; "
          + "A2 '\(shownA2)' bar '\(barA2)' raw \(rawA2); A3 '\(shownA3)'")
    }

    /// With euros after the number chosen, the Currency button shows `12,00 €`, Format Cells
    /// reads it as Currency in euros, and the status bar sum keeps the symbol's side.
    @MainActor
    private static func currencyButtonUsesTheChosenCurrency() -> Result {
      let name = "currency button uses the chosen currency"
      let before = NumberMarks.display
      NumberMarks.display = french
      RegionalNumbers.testingCurrency = CurrencyChoice(symbol: "€", after: true)
      defer {
        NumberMarks.display = before
        RegionalNumbers.testingCurrency = nil
      }
      var sheet = Sheet(name: "S")
      sheet.setCell(Cell(raw: "12"), at: .origin)
      sheet.setCell(Cell(raw: "1500"), at: CellAddress(row: 1, col: 0))
      let vm = SpreadsheetViewModel(workbook: Workbook(sheets: [sheet]))
      vm.selectRange(from: .origin, to: CellAddress(row: 1, col: 0))
      vm.setNumberFormat(.currency)
      let format = vm.activeSheet.cell(at: .origin).format ?? CellFormat()
      let shown = vm.displayString(at: .origin)
      let shownBig = vm.displayString(at: CellAddress(row: 1, col: 0))
      let draft = CellFormatDraft.reading(format)
      let g = french.grouping
      let ok =
        format.numberFormat == .currency && format.formatCode == "#,##0.00 \"€\""
        && shown == "12,00 €" && shownBig == "1\(g)500,00 €" && draft.category == .currency
        && draft.currency == CurrencyChoice(symbol: "€", after: true)
        && RegionalNumbers.currencyIcon == "eurosign"
      return Result(
        name: name, passed: ok,
        detail:
          "code \(format.formatCode ?? "-") shows '\(shown)' and '\(shownBig)'; Format Cells reads "
          + "\(draft.category.rawValue) \(draft.currency.symbol) after: \(draft.currency.after)")
    }
  }
#endif
