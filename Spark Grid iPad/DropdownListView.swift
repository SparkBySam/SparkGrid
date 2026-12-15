import SparkGridCore
import SwiftUI

/// Dropdown List… on iPad (Nov 24), as the Mac's Data › Dropdown List: the choices for the
/// selected cells, typed in or taken from cells. The engine's `DropdownLists` writes the rule.
struct DropdownListView: View {
  var rangeLabel: String
  var onApply: (DropdownLists.Source?) -> Void

  private enum Mode: String, CaseIterable, Identifiable {
    case items = "Type the Choices"
    case cells = "Use Cells"
    var id: String { rawValue }
  }

  @Environment(\.dismiss) private var dismiss
  @State private var mode: Mode
  @State private var itemsText: String
  @State private var cellsText: String
  @FocusState private var itemsFocused: Bool
  private let hasList: Bool

  init(
    rangeLabel: String, current: DropdownLists.Source?,
    onApply: @escaping (DropdownLists.Source?) -> Void
  ) {
    self.rangeLabel = rangeLabel
    self.onApply = onApply
    switch current {
    case .items(let items):
      _mode = State(initialValue: .items)
      _itemsText = State(initialValue: items.joined(separator: "\n"))
      _cellsText = State(initialValue: "")
    case .cells(let reference):
      _mode = State(initialValue: .cells)
      _itemsText = State(initialValue: "")
      _cellsText = State(initialValue: reference)
    case nil:
      _mode = State(initialValue: .items)
      _itemsText = State(initialValue: "")
      _cellsText = State(initialValue: "")
    }
    hasList = current != nil
  }

  private var items: [String] { DropdownLists.items(fromLines: itemsText) }

  private var canApply: Bool {
    switch mode {
    case .items: !items.isEmpty && !DropdownLists.isTooLong(items)
    case .cells: !cellsText.trimmingCharacters(in: .whitespaces).isEmpty
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Choices", selection: $mode) {
            ForEach(Mode.allCases) { Text($0.localizedName).tag($0) }
          }
          .pickerStyle(.segmented)
        } footer: {
          Text("Applies to \(rangeLabel). A tap on one of these cells shows the choices.")
        }
        switch mode {
        case .items:
          Section {
            TextEditor(text: $itemsText)
              .frame(minHeight: 180)
              .textInputAutocapitalization(.sentences)
              .focused($itemsFocused)
          } header: {
            Text("Choices")
          } footer: {
            if DropdownLists.isTooLong(items) {
              Text(
                "That list is too long to save in the file. Put the choices in cells and use those."
              )
              .foregroundStyle(.red)
            } else {
              Text("One choice per line. Commas inside a choice become spaces.")
            }
          }
        case .cells:
          Section {
            TextField("$F$2:$F$9 or Lists!$A$1:$A$20", text: $cellsText)
              .font(.system(.body, design: .monospaced))
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
          } header: {
            Text("Cells")
          } footer: {
            Text("The list shows the values in these cells. A defined name works too.")
          }
        }
        if hasList {
          Section {
            Button("Remove List", role: .destructive) {
              onApply(nil)
              dismiss()
            }
          }
        }
      }
      .onAppear { if mode == .items { itemsFocused = true } }
      .navigationBarBackButtonHidden(true)
      .navigationTitle(hasList ? "Edit Dropdown List" : "Dropdown List")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Apply") {
            onApply(mode == .items ? .items(items) : .cells(cellsText))
            dismiss()
          }
          .disabled(!canApply)
        }
      }
    }
  }
}
