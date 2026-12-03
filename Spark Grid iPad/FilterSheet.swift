import SparkGridCore
import SwiftUI

/// One column's filter, as the Mac's filter pop-up: sort the list, search the values, and tick
/// the ones to show (iPad version, Nov 23).
struct FilterSheet: View {
  var columnName: String
  /// Every value the column shows under the other columns' filters.
  var values: [String]
  /// The values shown now; nil when the column isn't filtering.
  var selected: Set<String>?
  var onApply: (Set<String>?) -> Void
  var onSort: (Bool) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var ticked: Set<String> = []
  @State private var search = ""

  var body: some View {
    NavigationStack {
      List {
        Section {
          Button("Sort A to Z", systemImage: "arrow.up") {
            onSort(true)
            dismiss()
          }
          Button("Sort Z to A", systemImage: "arrow.down") {
            onSort(false)
            dismiss()
          }
        }
        Section {
          Button(allTicked ? "Untick All" : "Tick All") {
            ticked = allTicked ? [] : Set(shownValues).union(ticked)
          }
          ForEach(shownValues, id: \.self) { value in
            Button {
              if ticked.contains(value) { ticked.remove(value) } else { ticked.insert(value) }
            } label: {
              HStack {
                Image(systemName: ticked.contains(value) ? "checkmark.square.fill" : "square")
                  .foregroundStyle(ticked.contains(value) ? SparkColors.amber : .secondary)
                Text(value.isEmpty ? "(Blank)" : value)
                  .foregroundStyle(value.isEmpty ? .secondary : .primary)
                Spacer()
              }
            }
            .buttonStyle(.plain)
          }
        } header: {
          Text("Show rows where \(columnName) is")
        }
      }
      .searchable(text: $search, prompt: "Search values")
      .navigationBarBackButtonHidden(true)
      .navigationTitle(columnName)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Clear Filter") {
            onApply(nil)
            dismiss()
          }
          .disabled(selected == nil)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            // Every value ticked is no filter at all.
            onApply(ticked.isSuperset(of: values) ? nil : ticked)
            dismiss()
          }
          .disabled(ticked.isEmpty)
        }
      }
    }
    .onAppear { ticked = selected.map { $0.intersection(values) } ?? Set(values) }
  }

  private var shownValues: [String] {
    let query = search.trimmingCharacters(in: .whitespaces)
    guard !query.isEmpty else { return values }
    return values.filter { $0.localizedCaseInsensitiveContains(query) }
  }

  private var allTicked: Bool { Set(shownValues).isSubset(of: ticked) }
}
