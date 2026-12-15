import SparkGridCore
import SwiftUI

struct SpreadsheetPrintSetupView: View {
  @Bindable var viewModel: SpreadsheetViewModel
  @State private var options: SpreadsheetPrintOptions
  /// Export as PDF opens this window with Save PDF as its main button.
  let exportsPDF: Bool
  let onCancel: () -> Void
  let onPrint: (SpreadsheetPrintOptions) -> Void
  let onSavePDF: (SpreadsheetPrintOptions) -> Void

  init(
    viewModel: SpreadsheetViewModel,
    options: SpreadsheetPrintOptions,
    exportsPDF: Bool = false,
    onCancel: @escaping () -> Void,
    onPrint: @escaping (SpreadsheetPrintOptions) -> Void,
    onSavePDF: @escaping (SpreadsheetPrintOptions) -> Void
  ) {
    self._viewModel = Bindable(wrappedValue: viewModel)
    _options = State(initialValue: options)
    self.exportsPDF = exportsPDF
    self.onCancel = onCancel
    self.onPrint = onPrint
    self.onSavePDF = onSavePDF
  }

  private var pages: [SpreadsheetPrintPage] {
    viewModel.commitEditIfNeeded()
    return options.pages(for: viewModel)
  }

  private var previewContent: SpreadsheetPrintPreviewContent {
    SpreadsheetPrintPreviewContent(
      contentRevision: viewModel.contentRevision,
      options: options,
      pages: pages,
      workbook: viewModel.workbook
    )
  }

  private var rangeSummary: String {
    guard let page = pages.first else { return String(localized: "No content") }
    let range = page.range.normalized
    let start = CellAddress(row: range.minRow, col: range.minCol).a1
    let end = CellAddress(row: range.maxRow, col: range.maxCol).a1
    if start == end { return start }
    return "\(start):\(end)"
  }

  private var hasFrozenRows: Bool { viewModel.activeSheet.frozenRows > 0 }
  /// Rows to repeat set for the sheet (File > Print Area), which print in place of frozen rows.
  private var hasTitleRows: Bool { viewModel.activeSheet.fileExtras.printTitleRows != nil }
  private var hasFrozenColumns: Bool { viewModel.activeSheet.frozenColumns > 0 }

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 2) {
        Text(exportsPDF ? "Export as PDF" : "Print")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(SparkStyle.label)
        Text("\(viewModel.activeSheet.name) · \(scopeLabel)")
          .font(.system(size: 12))
          .foregroundStyle(SparkStyle.secondaryLabel)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 20)
      .padding(.top, 16)
      .padding(.bottom, 12)

      HStack(alignment: .top, spacing: 16) {
        previewPane
        ScrollView {
          settings
        }
        .frame(width: 330)
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 16)
      .frame(maxHeight: .infinity)

      Divider()

      HStack(spacing: 8) {
        Text(pageCountLabel)
          .font(.system(size: 12))
          .foregroundStyle(SparkStyle.secondaryLabel)
        Spacer()
        Button("Cancel", action: onCancel)
          .keyboardShortcut(.cancelAction)
        Button(exportsPDF ? "Print…" : "Save as PDF…") {
          if exportsPDF { onPrint(options) } else { onSavePDF(options) }
        }
        .disabled(pages.isEmpty)
        Button(exportsPDF ? "Save PDF…" : "Print…") {
          if exportsPDF { onSavePDF(options) } else { onPrint(options) }
        }
        .keyboardShortcut(.defaultAction)
        .buttonStyle(.borderedProminent)
        .tint(SparkStyle.accent)
        .disabled(pages.isEmpty)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(SparkStyle.window)
  }

  private var pageCountLabel: String {
    if pages.isEmpty { return "Nothing to print" }
    if options.scope == .workbook {
      return pages.count == 1
        ? String(localized: "1 sheet") : String(localized: "\(pages.count) sheets")
    }
    return String(localized: "Range \(rangeSummary)")
  }

  private var previewPane: some View {
    Group {
      if pages.isEmpty {
        ContentUnavailableView(
          "Nothing to print",
          systemImage: "printer",
          description: Text("Choose a different print range.")
        )
      } else {
        SpreadsheetPrintPagePreview(content: previewContent)
          .id(previewContent.renderToken)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 8).fill(SparkStyle.chrome))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(SparkStyle.separator, lineWidth: 1))
  }

  private var scopeLabel: String {
    switch options.scope {
    case .printArea:
      return String(localized: "Printing the print area")
    case .selectedCells:
      return String(localized: "Printing \(rangeSummary)")
    case .populatedCells:
      return String(localized: "Printing the cells in use")
    case .wholeSheet:
      return String(localized: "Printing the whole sheet")
    case .workbook:
      return String(localized: "Printing every sheet")
    }
  }

  private func menuPicker<Value: Hashable, Items: View>(
    _ label: String, selection: Binding<Value>, @ViewBuilder items: () -> Items
  ) -> some View {
    let content = items()
    return SparkDialogRow(label: "\(label)") {
      Picker(label, selection: selection) { content }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
  }

  private func switchRow(_ label: String, isOn: Binding<Bool>, disabled: Bool = false) -> some View
  {
    SparkDialogRow(label: "\(label)") {
      Toggle("", isOn: isOn)
        .toggleStyle(.switch)
        .controlSize(.small)
        .labelsHidden()
        .tint(SparkStyle.accent)
        .disabled(disabled)
    }
    .opacity(disabled ? 0.5 : 1)
  }

  private var settings: some View {
    VStack(alignment: .leading, spacing: 12) {
      SparkDialogSection(title: "What to print")
      SparkDialogGroup {
        menuPicker("Print", selection: $options.scope) {
          ForEach(SpreadsheetPrintScope.allCases) { scope in
            if options.canUseScope(scope, viewModel: viewModel) {
              Text(scope.localizedName).tag(scope)
            }
          }
        }
        SparkDialogDivider()
        switchRow("Gridlines", isOn: $options.showGridlines)
        SparkDialogDivider()
        switchRow(String(localized: "Row and column headings"), isOn: $options.showHeadings)
        SparkDialogDivider()
        switchRow(
          hasTitleRows
            ? String(localized: "Repeat title rows") : String(localized: "Repeat frozen rows"),
          isOn: $options.repeatFrozenRows,
          disabled: !hasFrozenRows && !hasTitleRows)
        SparkDialogDivider()
        switchRow(
          String(localized: "Repeat frozen columns"), isOn: $options.repeatFrozenColumns,
          disabled: !hasFrozenColumns)
      }
      if !hasFrozenRows && !hasFrozenColumns && !hasTitleRows {
        Text(
          "Freeze rows or columns (View ▸ Freeze), or choose File ▸ Print Area ▸ Repeat Rows on Each Page, to repeat them on every page."
        )
        .font(.system(size: 11))
        .foregroundStyle(SparkStyle.secondaryLabel)
        .fixedSize(horizontal: false, vertical: true)
      }

      SparkDialogSection(title: "Page")
      SparkDialogGroup {
        SparkDialogRow(label: "Orientation") {
          SparkSegmentedPicker(
            selection: $options.isLandscape,
            options: [
              (false, String(localized: "Portrait")), (true, String(localized: "Landscape")),
            ],
            equalWidths: true)
        }
        SparkDialogDivider()
        menuPicker(String(localized: "Paper"), selection: $options.paper) {
          ForEach(SpreadsheetPrintPaper.allCases) { Text($0.localizedName).tag($0) }
        }
        SparkDialogDivider()
        menuPicker(String(localized: "Fit"), selection: $options.scale) {
          ForEach(SpreadsheetPrintScale.allCases) { Text($0.localizedName).tag($0) }
        }
        SparkDialogDivider()
        menuPicker(String(localized: "Margins"), selection: $options.margins) {
          ForEach(SpreadsheetPrintMarginPreset.allCases) { Text($0.localizedName).tag($0) }
        }
        SparkDialogDivider()
        menuPicker(String(localized: "Page order"), selection: $options.pageOrder) {
          ForEach(SpreadsheetPrintPageOrder.allCases) { Text($0.localizedName).tag($0) }
        }
        SparkDialogDivider()
        menuPicker(String(localized: "Across the page"), selection: $options.horizontalAlign) {
          ForEach(SpreadsheetPrintHorizontalAlign.allCases) { Text($0.localizedName).tag($0) }
        }
        SparkDialogDivider()
        menuPicker(String(localized: "Down the page"), selection: $options.verticalAlign) {
          ForEach(SpreadsheetPrintVerticalAlign.allCases) { Text($0.localizedName).tag($0) }
        }
      }

      SparkDialogSection(title: "Header & footer")
      SparkDialogGroup {
        switchRow(String(localized: "Page numbers"), isOn: $options.headersFooters.pageNumbers)
        SparkDialogDivider()
        switchRow(String(localized: "Workbook title"), isOn: $options.headersFooters.workbookTitle)
        SparkDialogDivider()
        switchRow("Sheet name", isOn: $options.headersFooters.sheetName)
        SparkDialogDivider()
        switchRow("Date", isOn: $options.headersFooters.currentDate)
        SparkDialogDivider()
        switchRow("Time", isOn: $options.headersFooters.currentTime)
      }
    }
  }
}
