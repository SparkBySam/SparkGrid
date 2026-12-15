import SparkGridCore
import SwiftUI

/// Data › Edit PivotTable on iPad (Nov 25), as the Mac's PivotFieldsSheet: which source columns
/// become rows, columns, values and filters, how values are summarized, and how dates group.
struct PivotFieldsView: View {
  @ObservedObject var document: WorkbookDocument
  let pivot: SheetPivot
  var undoManager: UndoManager?
  /// A pivot from `WorkbookDocument.newPivot`, not yet in the workbook: Update adds it on a new
  /// sheet and calls `onAdded`; Cancel leaves the workbook as it was.
  var isNew = false
  var onAdded: () -> Void = {}

  @Environment(\.dismiss) private var dismiss
  @State private var definition: PivotDefinition
  private let fields: [String]
  private let dateFields: Set<Int>

  private enum Area: String, CaseIterable, Identifiable {
    case rows = "Rows"
    case columns = "Columns"
    case values = "Values"
    case filters = "Filters"
    var id: String { rawValue }
  }

  init(
    document: WorkbookDocument, pivot: SheetPivot, undoManager: UndoManager?,
    isNew: Bool = false, onAdded: @escaping () -> Void = {}
  ) {
    self.isNew = isNew
    self.onAdded = onAdded
    self.document = document
    self.pivot = pivot
    self.undoManager = undoManager
    let names = document.pivotFieldNames(pivot)
    fields = names
    dateFields = Set(names.indices.filter { document.pivotFieldIsDate(pivot, field: $0) })
    _definition = State(initialValue: pivot.definition)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          ForEach(fields.indices, id: \.self) { index in
            HStack {
              Text(fields[index]).foregroundStyle(isUsed(index) ? .secondary : .primary)
              Spacer()
              Menu {
                ForEach(Area.allCases) { area in
                  Button("Add to \(area.localizedName)") { add(index, to: area) }
                }
              } label: {
                Image(systemName: "plus.circle").imageScale(.large)
              }
              .accessibilityLabel("Add \(fields[index])")
            }
          }
        } header: {
          Text("Fields")
        } footer: {
          Text("From \(pivot.sourceSheet) \(pivot.sourceRange.a1Label).")
        }
        ForEach(Area.allCases) { area in
          Section(area.localizedName) {
            let entries = entries(area)
            if entries.isEmpty {
              Text("Add a field with +").foregroundStyle(.secondary)
            }
            ForEach(entries, id: \.self) { index in
              entryRow(area, index: index)
            }
            .onDelete { offsets in
              for index in offsets.sorted(by: >) { remove(area, index: index) }
            }
          }
        }
      }
      .navigationTitle("PivotTable Fields")
      .navigationBarTitleDisplayMode(.inline)
      .navigationBarBackButtonHidden()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Update") {
            if isNew {
              if document.addPivot(pivot, definition: definition, undoManager: undoManager) {
                onAdded()
              }
            } else {
              document.applyPivot(pivot.id, definition: definition, undoManager: undoManager)
            }
            dismiss()
          }
        }
      }
    }
  }

  private func isUsed(_ field: Int) -> Bool {
    definition.rows.contains(field) || definition.columns.contains(field)
      || definition.values.contains { $0.field == field }
      || definition.filters.contains { $0.field == field }
  }

  private func add(_ field: Int, to area: Area) {
    switch area {
    case .rows:
      definition.columns.removeAll { $0 == field }
      if !definition.rows.contains(field) { definition.rows.append(field) }
    case .columns:
      definition.rows.removeAll { $0 == field }
      if !definition.columns.contains(field) { definition.columns.append(field) }
    case .values:
      // Number columns are summed and text columns counted, as other apps choose.
      let numeric = document.pivotFieldIsNumeric(pivot, field: field)
      definition.values.append(.init(field: field, aggregate: numeric ? .sum : .count))
    case .filters:
      if !definition.filters.contains(where: { $0.field == field }) {
        definition.filters.append(.init(field: field))
      }
    }
  }

  private func entries(_ area: Area) -> [Int] {
    switch area {
    case .rows: Array(definition.rows.indices)
    case .columns: Array(definition.columns.indices)
    case .values: Array(definition.values.indices)
    case .filters: Array(definition.filters.indices)
    }
  }

  private func remove(_ area: Area, index: Int) {
    switch area {
    case .rows: definition.rows.remove(at: index)
    case .columns: definition.columns.remove(at: index)
    case .values: definition.values.remove(at: index)
    case .filters: definition.filters.remove(at: index)
    }
  }

  private func name(_ field: Int) -> String {
    fields.indices.contains(field) ? fields[field] : String(localized: "Column \(field + 1)")
  }

  @ViewBuilder
  private func entryRow(_ area: Area, index: Int) -> some View {
    switch area {
    case .rows:
      fieldWithDates(definition.rows[index])
    case .columns:
      fieldWithDates(definition.columns[index])
    case .values:
      Picker(name(definition.values[index].field), selection: $definition.values[index].aggregate) {
        ForEach(PivotDefinition.Aggregate.allCases, id: \.self) { Text($0.label).tag($0) }
      }
    case .filters:
      let field = definition.filters[index].field
      NavigationLink {
        filterChoices(index)
      } label: {
        LabeledContent(name(field)) {
          let hidden = definition.filters[index].hidden.count
          Text(hidden == 0 ? "All" : "\(hidden) hidden")
        }
      }
    }
  }

  /// A row or column field; a date field can be grouped by year, quarter, month or day.
  @ViewBuilder
  private func fieldWithDates(_ field: Int) -> some View {
    if dateFields.contains(field) {
      Picker(
        name(field),
        selection: Binding(
          get: { definition.dateGroups[field] }, set: { definition.dateGroups[field] = $0 })
      ) {
        Text("Each date").tag(PivotDefinition.DateGroup?.none)
        ForEach(PivotDefinition.DateGroup.allCases, id: \.self) { group in
          Text("By \(group.label.lowercased())").tag(PivotDefinition.DateGroup?.some(group))
        }
      }
    } else {
      Text(name(field))
    }
  }

  private func filterChoices(_ index: Int) -> some View {
    let field = definition.filters[index].field
    let items = document.pivotItems(pivot, field: field, group: definition.dateGroups[field])
    return List {
      Section {
        Button("Show All") { definition.filters[index].hidden = [] }
        Button("Hide All") { definition.filters[index].hidden = Set(items) }
      }
      Section {
        ForEach(items, id: \.self) { item in
          Toggle(
            item,
            isOn: Binding(
              get: { !definition.filters[index].hidden.contains(item) },
              set: { shown in
                if shown {
                  definition.filters[index].hidden.remove(item)
                } else {
                  definition.filters[index].hidden.insert(item)
                }
              }))
        }
      }
    }
    .navigationTitle(name(field))
  }
}
