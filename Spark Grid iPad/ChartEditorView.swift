import SparkGridCore
import SwiftUI

/// Insert › Chart… and a chart's Edit… on iPad (Nov 24), as the Mac's chart sheet: the type,
/// the cells, which columns are labels and values, the title, legend and gridlines.
struct ChartEditorView: View {
  let document: WorkbookDocument
  /// The chart being changed, or nil for a new one over `range`.
  var existing: SheetChart?
  var range: CellRange
  var onSave: (SheetChart) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var kind: SheetChart.Kind
  @State private var title: String
  @State private var header: Bool
  @State private var category: Int
  @State private var values: Set<Int>
  @State private var legend: Bool
  @State private var gridlines: Bool
  private let columns: [ChartPreviewSeries.ColumnOption]

  init(
    document: WorkbookDocument, existing: SheetChart?, range: CellRange,
    onSave: @escaping (SheetChart) -> Void
  ) {
    self.document = document
    self.existing = existing
    self.range = existing?.dataRange ?? range
    self.onSave = onSave
    let block = existing?.dataRange ?? range
    columns = document.chartColumns(in: block)
    let suggestion = document.chartSuggestion(in: block)
    _kind = State(initialValue: existing?.kind ?? .bar)
    // A title that is just the type's own ("Bar Chart") follows the type when it changes.
    let automatic = existing.map { $0.title == "\($0.kind.title) Chart" } ?? true
    _title = State(initialValue: automatic ? "" : existing?.title ?? "")
    _header = State(initialValue: existing?.hasHeaderRow ?? suggestion.hasHeaderRow)
    _category = State(initialValue: existing?.categoryColumn ?? suggestion.categoryColumn)
    let first = existing?.valueColumn ?? suggestion.valueColumn
    _values = State(initialValue: Set([first] + (existing?.extraValueColumns ?? [])))
    _legend = State(initialValue: existing?.showsLegend ?? false)
    _gridlines = State(initialValue: existing?.showsGridlines ?? true)
  }

  private var valueColumns: [Int] {
    let chosen = columns.map(\.column).filter { values.contains($0) && $0 != category }
    return kind.allowsMoreSeries ? chosen : Array(chosen.prefix(1))
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Type") {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
            ForEach(SheetChart.Kind.allCases) { option in
              Button {
                kind = option
              } label: {
                VStack(spacing: 6) {
                  Image(systemName: Self.symbol(option)).font(.title2)
                  Text(option.title).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(
                  kind == option ? SparkColors.amber.opacity(0.2) : Color.clear,
                  in: RoundedRectangle(cornerRadius: 8)
                )
                .overlay(
                  RoundedRectangle(cornerRadius: 8).stroke(
                    kind == option ? SparkColors.amber : Color.secondary.opacity(0.3)))
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.vertical, 4)
        }
        Section {
          TextField("\(kind.title) Chart", text: $title)
          Toggle("First Row Is Headers", isOn: $header)
        } header: {
          Text("Title")
        } footer: {
          Text("Plots \(range.a1Label).")
        }
        Section("Labels") {
          Picker("Labels From", selection: $category) {
            ForEach(columns) { Text($0.displayName).tag($0.column) }
          }
        }
        Section(kind.allowsMoreSeries ? "Values (one series each)" : "Values") {
          ForEach(columns.filter { $0.column != category }) { option in
            Button {
              if kind.allowsMoreSeries {
                if values.contains(option.column) {
                  if valueColumns.count > 1 { values.remove(option.column) }
                } else {
                  values.insert(option.column)
                }
              } else {
                values = [option.column]
              }
            } label: {
              HStack {
                Text(option.displayName).foregroundStyle(.primary)
                Spacer()
                if valueColumns.contains(option.column) {
                  Image(systemName: "checkmark").foregroundStyle(SparkColors.amberOnLight)
                }
              }
            }
          }
        }
        Section {
          Toggle("Legend", isOn: $legend)
          Toggle("Gridlines", isOn: $gridlines)
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle(existing == nil ? "Insert Chart" : "Edit Chart")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(existing == nil ? "Insert" : "Done") {
            save()
            dismiss()
          }
          .disabled(valueColumns.isEmpty)
        }
      }
    }
  }

  private func save() {
    var chart =
      existing
      ?? SheetChart(
        kind: kind, dataRange: range, anchorRow: range.normalized.maxRow + 2,
        anchorCol: range.normalized.minCol)
    chart.kind = kind
    chart.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? "" : title
    chart.hasHeaderRow = header
    chart.categoryColumn = category
    chart.valueColumn = valueColumns.first
    chart.extraValueColumns = Array(valueColumns.dropFirst())
    chart.showsLegend = legend
    chart.showsGridlines = gridlines
    if chart.title.isEmpty { chart.title = String(localized: "\(kind.title) Chart") }
    onSave(chart)
  }

  static func symbol(_ kind: SheetChart.Kind) -> String {
    switch kind {
    case .bar, .stackedBar: "chart.bar.fill"
    case .horizontalBar, .stackedHorizontalBar: "chart.bar.xaxis"
    case .line: "chart.xyaxis.line"
    case .area, .stackedArea: "chart.line.uptrend.xyaxis"
    case .pie: "chart.pie.fill"
    case .doughnut: "circle.dashed"
    case .scatter: "chart.dots.scatter"
    default: "chart.bar"
    }
  }
}
