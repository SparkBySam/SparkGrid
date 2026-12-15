import AppKit
import SparkGridCore
import SwiftUI
import UniformTypeIdentifiers

struct SpreadsheetStructureCommands: Commands {
  @FocusedValue(\.spreadsheetViewModel) private var focusedViewModel: SpreadsheetViewModel?
  @Bindable private var settings = AppSettings.shared

  private var viewModel: SpreadsheetViewModel? {
    focusedViewModel ?? SparkGridAppDelegate.current?.resolvedSpreadsheetViewModel()
  }

  var body: some Commands {
    CommandMenu("Sheet") {
      Button("New Sheet") { viewModel?.addSheet() }
        .disabled(viewModel == nil)
      Button("Duplicate Sheet") {
        guard let viewModel else { return }
        viewModel.duplicateSheet(at: viewModel.workbook.activeSheetIndex)
      }
      .disabled(viewModel == nil)
      Button("Rename Sheet…") {
        Self.promptRenameSheet(viewModel: viewModel)
      }
      .disabled(viewModel == nil)
      Button("Delete Sheet…") {
        Self.confirmDeleteSheet(viewModel: viewModel)
      }
      .disabled(viewModel?.canHideActiveSheet != true)
      Button("Hide Sheet") {
        guard let viewModel else { return }
        viewModel.setSheetHidden(true, at: viewModel.workbook.activeSheetIndex)
      }
      .disabled(viewModel?.canHideActiveSheet != true)
      // Right-clicking a tab was the only way back to a hidden sheet.
      let hiddenSheets = viewModel?.unhideableSheets ?? []
      Menu("Unhide Sheet") {
        ForEach(hiddenSheets, id: \.index) { hidden in
          Button(hidden.name) { viewModel?.setSheetHidden(false, at: hidden.index) }
        }
      }
      .disabled(hiddenSheets.isEmpty)

      Divider()

      let axis = viewModel?.selectionAxis ?? .cells

      Button {
        viewModel?.insertRowsAbove()
      } label: {
        Text(viewModel?.insertRowAboveTitle ?? "Insert Row Above")
      }
      .disabled(viewModel == nil || axis == .column)
      Button {
        viewModel?.insertRowsBelow()
      } label: {
        Text(viewModel?.insertRowBelowTitle ?? "Insert Row Below")
      }
      .disabled(viewModel == nil || axis == .column)
      Button("Delete Cells…") { viewModel?.confirmDeleteSelectedCells() }
        .disabled(viewModel == nil || axis != .cells)
      Button("Delete Row(s)") { viewModel?.deleteSelectedRows() }
        .disabled(viewModel == nil || axis == .column)
      Button("Hide Rows") { viewModel?.hideSelected(.rows) }
        .disabled(viewModel == nil || axis != .row)
      Button("Unhide Rows") { viewModel?.unhideSelected(.rows) }
        .disabled(viewModel?.canUnhideInSelection.rows != true)

      Divider()

      Button {
        viewModel?.insertColumnsLeft()
      } label: {
        Text(viewModel?.insertColumnLeftTitle ?? "Insert Column Left")
      }
      .disabled(viewModel == nil || axis == .row)
      Button {
        viewModel?.insertColumnsRight()
      } label: {
        Text(viewModel?.insertColumnRightTitle ?? "Insert Column Right")
      }
      .disabled(viewModel == nil || axis == .row)
      Button("Delete Column(s)") { viewModel?.deleteSelectedColumns() }
        .disabled(viewModel == nil || axis == .row)
      Button("Hide Columns") { viewModel?.hideSelected(.columns) }
        .disabled(viewModel == nil || axis != .column)
      Button("Unhide Columns") { viewModel?.unhideSelected(.columns) }
        .disabled(viewModel?.canUnhideInSelection.columns != true)

      Divider()

      // Protect Sheet, the range locks and the cell Locked setting together (Sam, Dec 4).
      Menu("Protection") {
        Button(viewModel?.isSheetProtected == true ? "Unprotect Sheet…" : "Protect Sheet…") {
          guard let viewModel else { return }
          SheetProtectionPresenter.toggle(from: viewModel)
        }
        .disabled(viewModel == nil)
        Button("Allow Edit Ranges…") {
          guard let viewModel else { return }
          RangeProtectionPresenter.editableRanges(from: viewModel)
        }
        .disabled(viewModel == nil)
        Button("Unlock Edit Range…") {
          guard let viewModel else { return }
          RangeProtectionPresenter.unlockEditRange(from: viewModel)
        }
        .disabled(viewModel?.closedEditableRangesAtSelection.isEmpty != false)
        Button("Lock Range…") {
          guard let viewModel else { return }
          RangeProtectionPresenter.lockRange(from: viewModel)
        }
        .disabled(viewModel?.canLockRange != true)
        Button("Remove Range Lock…") {
          guard let viewModel else { return }
          RangeProtectionPresenter.removeRangeLock(from: viewModel)
        }
        .disabled(viewModel?.selectedRangeLocks.isEmpty != false)

        Divider()

        Toggle(
          "Locked",
          isOn: Binding(
            get: { viewModel?.selectionLocked ?? true },
            set: { viewModel?.setSelectionLocked($0) })
        )
        .disabled(viewModel == nil || viewModel?.isSheetProtected == true)
      }
      .disabled(viewModel == nil)
    }

    CommandMenu("Insert") {
      Button("AutoSum") { viewModel?.autoSum() }
        .keyboardShortcut(
          settings.keyEquivalent(for: .autoSum), modifiers: settings.eventModifiers(for: .autoSum)
        )
        .disabled(viewModel == nil)

      Button("Table") { viewModel?.createTable() }
        .disabled(viewModel?.canCreateTable != true)

      // Off in Settings › AI: no Formula Help in the menu.
      if settings.usesAppleIntelligence {
        Button("Formula Help…") {
          guard let viewModel else { return }
          FormulaHelpPresenter.present(from: viewModel)
        }
        .hotkey(.formulaHelp, settings)
        .disabled(viewModel == nil)
      }

      Button("Picture…") {
        Self.insertPicture(viewModel: viewModel)
      }
      .disabled(viewModel == nil)

      Button(viewModel?.selectedComment == nil ? "Comment…" : "Edit Comment…") {
        guard let viewModel else { return }
        CellNotePresenter.presentComment(from: viewModel)
      }
      .disabled(viewModel == nil)

      Button(viewModel?.selectedHyperlink == nil ? "Link…" : "Edit Link…") {
        guard let viewModel else { return }
        LinkPresenter.present(from: viewModel)
      }
      .hotkey(.insertLink, settings)
      .disabled(viewModel == nil)

      if viewModel?.selectedHyperlink != nil {
        Button("Remove Link") { viewModel?.removeLink() }
      }

      Divider()

      Menu("Chart") {
        Button("Chart…") { viewModel?.beginInsertChart() }
        Divider()
        Button("Bar Chart…") { viewModel?.beginInsertChart(preferredKind: .bar) }
        Button("Line Chart…") { viewModel?.beginInsertChart(preferredKind: .line) }
        Button("Area Chart…") { viewModel?.beginInsertChart(preferredKind: .area) }
      }
      .disabled(viewModel == nil)

      Menu("Sparklines") {
        Button("Sparklines…") {
          guard let viewModel else { return }
          SparklinesPresenter.present(from: viewModel)
        }
        Button("Clear Sparklines") {
          guard let viewModel else { return }
          viewModel.clearSparklines(in: viewModel.selectionRange)
        }
        .disabled(viewModel.map { !$0.hasSparklines(in: $0.selectionRange) } ?? true)
      }
      .disabled(viewModel == nil)
    }

    CommandGroup(replacing: .printItem) {
      Button("Print…") {
        SparkGridAppDelegate.current?.printDocument(nil)
      }
      .hotkey(.print, settings)

      Button("Export as PDF…") {
        SparkGridAppDelegate.current?.exportPDF(nil)
      }

      Menu("Print Area") {
        Button("Set Print Area") { viewModel?.setPrintArea() }
          .disabled(viewModel == nil)
        Button("Clear Print Area") { viewModel?.clearPrintArea() }
          .disabled(viewModel?.printArea == nil)
        Divider()
        Button {
          viewModel?.setRowsToRepeat()
        } label: {
          Text(viewModel?.rowsToRepeatTitle ?? String(localized: "Repeat Rows on Each Page"))
        }
        .disabled(viewModel == nil)
        Button("Clear Rows to Repeat") { viewModel?.clearRowsToRepeat() }
          .disabled(viewModel?.printTitleRows == nil)
      }

      // Beside Print Area, where the printed pages are set up (moved from Sheet, Dec 4).
      Menu("Page Breaks") {
        Button("Insert Page Break") { viewModel?.insertPageBreak() }
          .disabled(viewModel?.canInsertPageBreak != true)
        Button("Remove Page Break") { viewModel?.removePageBreak() }
          .disabled(viewModel?.canRemovePageBreak != true)
        Button("Reset All Page Breaks") { viewModel?.resetAllPageBreaks() }
          .disabled(viewModel?.hasPageBreaks != true)
      }
      .disabled(viewModel == nil)
    }
  }

  private static func insertPicture(viewModel: SpreadsheetViewModel?) {
    guard let viewModel else { return }
    let panel = NSOpenPanel()
    panel.title = String(localized: "Insert Picture")
    panel.allowedContentTypes = [.png, .jpeg, .gif, .tiff]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    viewModel.insertImageFromFile(url: url)
  }

  /// Sheet › Rename Sheet…, the same as a tab's Rename.
  private static func promptRenameSheet(viewModel: SpreadsheetViewModel?) {
    guard let viewModel else { return }
    let index = viewModel.workbook.activeSheetIndex
    guard viewModel.workbook.sheets.indices.contains(index) else { return }
    let alert = NSAlert()
    alert.messageText = String(localized: "Rename Sheet")
    alert.alertStyle = .informational
    alert.addButton(withTitle: String(localized: "Rename"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
    field.stringValue = viewModel.workbook.sheets[index].name
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    viewModel.renameSheet(at: index, to: field.stringValue)
  }

  /// Sheet › Delete Sheet…. Deleting a sheet cannot be undone, so it asks first.
  private static func confirmDeleteSheet(viewModel: SpreadsheetViewModel?) {
    guard let viewModel else { return }
    let index = viewModel.workbook.activeSheetIndex
    guard viewModel.workbook.sheets.indices.contains(index) else { return }
    let alert = NSAlert()
    alert.messageText = String(localized: "Delete “\(viewModel.workbook.sheets[index].name)”?")
    alert.informativeText = String(
      localized: "The sheet and everything on it are removed. This can’t be undone.")
    alert.alertStyle = .warning
    alert.addButton(withTitle: String(localized: "Delete"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.buttons.first?.hasDestructiveAction = true
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    viewModel.deleteSheet(at: index)
  }
}
