import AppKit
import SparkGridCore
import SwiftUI

struct SpreadsheetViewCommands: Commands {
  @FocusedValue(\.spreadsheetViewModel) private var focusedViewModel: SpreadsheetViewModel?
  @Bindable private var settings = AppSettings.shared

  private var viewModel: SpreadsheetViewModel? {
    focusedViewModel ?? SparkGridAppDelegate.current?.resolvedSpreadsheetViewModel()
  }

  var body: some Commands {
    // CommandMenu("View") is a second top-level menu. Zoom belongs in the
    // system View menu, which already holds fullscreen and other view commands.
    CommandGroup(before: .toolbar) {
      // Freeze is about what stays in view, as in other apps' View menu (moved from Sheet, Dec 4).
      Button("Freeze Top Row") { viewModel?.freezeTopRow() }
        .disabled(viewModel == nil)
      Button("Freeze First Column") { viewModel?.freezeFirstColumn() }
        .disabled(viewModel == nil)
      Button("Freeze Panes") { viewModel?.freezePanesOrExplain(.both) }
        .disabled(viewModel == nil)
      Button {
        viewModel?.freezePanesOrExplain(.rows)
      } label: {
        Text(viewModel?.freezeRowsTitle ?? String(localized: "Freeze up to row 1"))
      }
      .disabled(viewModel == nil)
      Button {
        viewModel?.freezePanesOrExplain(.columns)
      } label: {
        Text(viewModel?.freezeColumnsTitle ?? String(localized: "Freeze up to column A"))
      }
      .disabled(viewModel == nil)
      Button("Unfreeze Panes") { viewModel?.unfreezePanes() }
        .disabled(viewModel?.hasFrozenPanes != true)
      Divider()
      // Ticked while the sheet shows its gridlines; saved with the sheet (X2).
      Toggle(
        "Gridlines",
        isOn: Binding(
          get: { viewModel?.showsGridlines ?? true },
          set: { _ in viewModel?.toggleGridlines() })
      )
      .disabled(viewModel == nil)
      Divider()
      Button("Zoom In") { viewModel?.zoomIn() }
        .hotkey(.zoomIn, settings)
        .disabled(viewModel == nil)
      Button("Zoom Out") { viewModel?.zoomOut() }
        .hotkey(.zoomOut, settings)
        .disabled(viewModel == nil)
      Button("Actual Size") { viewModel?.zoomActualSize() }
        .hotkey(.actualSize, settings)
        .disabled(viewModel == nil)
      Divider()
    }
  }
}

extension SpreadsheetViewModel {
  /// Freezes at the selection, or says how to pick a place when the selection gives none.
  /// Shared by View › Freeze and the toolbar's Freeze button.
  func freezePanesOrExplain(_ axis: SpreadsheetGridNSView.FreezeAlertAxis) {
    let frozen: Bool
    switch axis {
    case .both: frozen = freezePanesAtSelection()
    case .rows: frozen = freezeRowsAtSelection()
    case .columns: frozen = freezeColumnsAtSelection()
    }
    if !frozen {
      SpreadsheetGridNSView.presentFreezeRequiresOffsetAlert(axis: axis)
    }
  }
}
