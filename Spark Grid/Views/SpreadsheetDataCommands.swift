import AppKit
import SparkGridCore
import SwiftUI

struct SpreadsheetDataCommands: Commands {
  @FocusedValue(\.spreadsheetViewModel) private var focusedViewModel: SpreadsheetViewModel?
  @Bindable private var settings = AppSettings.shared

  private var viewModel: SpreadsheetViewModel? {
    focusedViewModel ?? SparkGridAppDelegate.current?.resolvedSpreadsheetViewModel()
  }

  var body: some Commands {
    CommandMenu("Data") {
      Button("Sort Range…") {
        guard let viewModel else { return }
        SortRangePresenter.present(from: viewModel)
      }
      .disabled(viewModel == nil)

      Divider()

      Button("Create a Filter") {
        viewModel?.createFilter()
      }
      .disabled(viewModel == nil)

      Button("Clear Filter") {
        viewModel?.clearFilter()
      }
      .disabled(viewModel?.filterState == nil)

      Divider()

      Button("Dropdown List…") {
        guard let viewModel else { return }
        CellNotePresenter.presentDropdown(from: viewModel)
      }
      .disabled(viewModel == nil)

      Button("Data Validation…") {
        guard let viewModel else { return }
        CellNotePresenter.presentValidation(from: viewModel)
      }
      .disabled(viewModel == nil)

      Button("Goal Seek…") {
        guard let viewModel else { return }
        GoalSeekPresenter.present(from: viewModel)
      }
      .disabled(viewModel == nil)

      Divider()

      // Insert › Table makes a table; its style and removal are here.
      Menu("Table Style") {
        ForEach(SpreadsheetViewModel.tableStyles) { style in
          Button(style.title) {
            if let index = viewModel?.selectedTableIndex {
              viewModel?.setTableStyle(style.name, at: index)
            }
          }
        }
      }
      .disabled(viewModel?.selectedTableIndex == nil)
      Button("Remove Table") {
        if let index = viewModel?.selectedTableIndex { viewModel?.removeTable(at: index) }
      }
      .disabled(viewModel?.selectedTableIndex == nil)

      Divider()

      Button("Text to Columns…") {
        guard let viewModel else { return }
        TextToColumnsPresenter.present(from: viewModel)
      }
      .disabled(viewModel == nil)
      Button("Flash Fill") { viewModel?.flashFill() }
        .hotkey(.flashFill, settings)
        .disabled(viewModel == nil)

      Divider()

      Button("PivotTable…") {
        guard let viewModel else { return }
        PivotPresenter.create(from: viewModel)
      }
      .disabled(viewModel?.newPivotSourceRange == nil)
      Button("Edit PivotTable…") {
        guard let viewModel else { return }
        PivotPresenter.editSelected(from: viewModel)
      }
      .disabled(viewModel?.hasPivots != true)
      Button("Refresh PivotTable") { viewModel?.refreshPivots() }
        .disabled(viewModel?.hasPivots != true)
      Button("PivotChart") { viewModel?.beginPivotChart() }
        .disabled(viewModel?.canMakePivotChart != true)

      Divider()

      // Find Duplicates and Remove Duplicates opened the same window (Dec 4).
      Menu("Duplicates") {
        Button("Find or Remove Duplicates…") { viewModel?.isDuplicatesSheetPresented = true }
        Divider()
        Button("Highlight Duplicates") { viewModel?.highlightRepeats(unique: false) }
        Button("Highlight Unique Values") { viewModel?.highlightRepeats(unique: true) }
        Button("Clear Duplicate Highlights") { viewModel?.clearDuplicateHighlight() }
          .disabled(viewModel?.duplicateHighlight == nil)
      }
      .disabled(viewModel == nil)

      Divider()

      // Group and outline, as in other apps' Data menu (moved from Sheet, Dec 4). The hotkeys
      // still work from inside the submenu.
      let outlineAxis = viewModel?.outlineAxisForSelection ?? .rows
      let outline = viewModel?.hasOutline ?? (rows: false, columns: false)
      let rowDepth = viewModel?.outlineDepth(.rows) ?? 0
      let columnDepth = viewModel?.outlineDepth(.columns) ?? 0
      Menu("Group") {
        Button {
          viewModel?.groupSelection(outlineAxis)
        } label: {
          Text(outlineAxis == .rows ? "Group Rows" : "Group Columns")
        }
        .hotkey(.groupRowsOrColumns, settings)
        .disabled(viewModel == nil)
        Button {
          viewModel?.ungroupSelection(outlineAxis)
        } label: {
          Text(outlineAxis == .rows ? "Ungroup Rows" : "Ungroup Columns")
        }
        .hotkey(.ungroupRowsOrColumns, settings)
        .disabled(outlineAxis == .rows ? !outline.rows : !outline.columns)
        Divider()
        Button("Collapse or Expand Group") {
          viewModel?.toggleOutlineGroupAtSelection(outlineAxis)
        }
        .disabled(outlineAxis == .rows ? !outline.rows : !outline.columns)
        Button("Collapse All Groups") {
          viewModel?.showOutlineLevel(0, .rows)
          viewModel?.showOutlineLevel(0, .columns)
        }
        .disabled(!outline.rows && !outline.columns)
        Button("Expand All Groups") {
          viewModel?.showOutlineLevel(nil, .rows)
          viewModel?.showOutlineLevel(nil, .columns)
        }
        .disabled(!outline.rows && !outline.columns)
        Menu("Show Row Levels") {
          ForEach(Array(1...max(rowDepth + 1, 1)), id: \.self) { level in
            Button("Level \(level)") { viewModel?.showOutlineLevelButton(level, .rows) }
          }
        }
        .disabled(rowDepth == 0)
        Menu("Show Column Levels") {
          ForEach(Array(1...max(columnDepth + 1, 1)), id: \.self) { level in
            Button("Level \(level)") { viewModel?.showOutlineLevelButton(level, .columns) }
          }
        }
        .disabled(columnDepth == 0)
      }
      .disabled(viewModel == nil)

      // Named ranges, as in Sheets' Data menu (moved from Sheet, Dec 4).
      Button("Name Manager…") {
        guard let viewModel else { return }
        NameManagerPresenter.present(from: viewModel)
      }
      .disabled(viewModel == nil)
      Button("Define Named Range…") {
        Self.promptDefineNamedRange(viewModel: viewModel)
      }
      .disabled(viewModel == nil)
    }
  }

  private static func promptDefineNamedRange(viewModel: SpreadsheetViewModel?) {
    guard let viewModel else { return }
    let alert = NSAlert()
    alert.messageText = String(localized: "Define Named Range")
    alert.informativeText =
      String(
        localized:
          "Name the current selection (\(viewModel.selectionRange.start.a1):\(viewModel.selectionRange.end.a1))."
      )
    alert.alertStyle = .informational
    alert.addButton(withTitle: String(localized: "Define"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
    field.placeholderString = String(localized: "Sales")
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    let response = alert.runModal()
    guard response == .alertFirstButtonReturn else { return }
    viewModel.defineNamedRange(name: field.stringValue)
  }
}
