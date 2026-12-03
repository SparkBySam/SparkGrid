import SparkGridCore
import SwiftUI

/// Data › Sort… on iPad (Nov 24), as the Mac's Sort Range: a column and a direction, then more
/// levels to break ties, and whether the first row is headers.
struct SortView: View {
  var block: CellRange
  /// Each column's name: its header when the first row is headers, else its letter.
  var columnName: (_ column: Int, _ header: Bool) -> String
  var onSort: ([WorkbookDocument.SortLevel], Bool) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var header: Bool
  @State private var levels: [WorkbookDocument.SortLevel]

  init(
    block: CellRange, startColumn: Int, header: Bool,
    columnName: @escaping (Int, Bool) -> String,
    onSort: @escaping ([WorkbookDocument.SortLevel], Bool) -> Void
  ) {
    self.block = block
    self.columnName = columnName
    self.onSort = onSort
    _header = State(initialValue: header)
    let n = block.normalized
    _levels = State(initialValue: [
      .init(column: min(max(startColumn, n.minCol), n.maxCol), ascending: true)
    ])
  }

  private var columns: [Int] { Array(block.normalized.minCol...block.normalized.maxCol) }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle("First Row Is Headers", isOn: $header)
        } footer: {
          Text("Sorts \(block.a1Label). Headers stay at the top.")
        }
        ForEach($levels) { $level in
          let index = levels.firstIndex(where: { $0.id == level.id }) ?? 0
          Section(index == 0 ? "Sort By" : "Then By") {
            Picker("Column", selection: $level.column) {
              ForEach(columns, id: \.self) { col in
                Text(columnName(col, header)).tag(col)
              }
            }
            Picker("Order", selection: $level.ascending) {
              Text("A to Z, smallest first").tag(true)
              Text("Z to A, largest first").tag(false)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if index > 0 {
              Button("Remove Level", role: .destructive) {
                levels.removeAll { $0.id == level.id }
              }
            }
          }
        }
        if levels.count < min(columns.count, 6) {
          Section {
            Button("Add Level", systemImage: "plus") {
              let used = Set(levels.map(\.column))
              let next = columns.first { !used.contains($0) } ?? columns[0]
              levels.append(.init(column: next, ascending: true))
            }
          }
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Sort")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Sort") {
            onSort(levels, header)
            dismiss()
          }
        }
      }
    }
  }
}

/// So a range can drive a sheet (`sheet(item:)`).
extension CellRange: @retroactive Identifiable {
  public var id: String { a1Label }
}
