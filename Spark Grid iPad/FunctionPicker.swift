import SparkGridCore
import SwiftUI

/// Insert Function on iPad, as the Mac's picker: the functions Spark Grid calculates, by kind,
/// with a search. Choosing one puts `=NAME()` in the formula bar (Nov 23).
struct FunctionPicker: View {
  var onPick: (String) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  @FocusState private var searching: Bool

  /// The catalog's groups, with the name typed and names starting with it first in each.
  private var groups: [FormulaFunctionGroup] {
    let needle = query.trimmingCharacters(in: .whitespaces).uppercased()
    let groups = FormulaFunctionCatalog.groups(matching: query)
    guard !needle.isEmpty else { return groups }
    func rank(_ entry: FormulaFunctionEntry) -> Int {
      entry.name == needle ? 0 : entry.name.hasPrefix(needle) ? 1 : 2
    }
    // The group holding the best match comes first; otherwise the catalog's order stays.
    return
      groups
      .map { group in
        var group = group
        group.entries.sort { (rank($0), $0.name) < (rank($1), $1.name) }
        return group
      }
      .enumerated()
      .sorted { (rank($0.element.entries[0]), $0.offset) < (rank($1.element.entries[0]), $1.offset) }
      .map(\.element)
  }

  var body: some View {
    NavigationStack {
      List {
        ForEach(groups, id: \.kind) { group in
          Section(group.kind.title) {
            ForEach(group.entries) { entry in
              Button {
                onPick(entry.name)
                dismiss()
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text(entry.name).font(.body.weight(.medium))
                  Text(entry.signatureLine)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.secondary)
                }
              }
              .foregroundStyle(.primary)
            }
          }
        }
      }
      .overlay {
        if groups.isEmpty {
          ContentUnavailableView.search(text: query)
        }
      }
      .searchable(
        text: $query, placement: .navigationBarDrawer(displayMode: .always),
        prompt: "Search functions")
      .searchFocused($searching)
      .textInputAutocapitalization(.never)
      .onAppear { searching = true }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Insert Function")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
  }

  /// The arguments of the innermost function still open in a formula being typed, such as
  /// `VLOOKUP(lookup_value, table_array, col_index_num, [range_lookup])`; nil when none is.
  static func hint(for text: String) -> String? {
    guard text.hasPrefix("=") else { return nil }
    var open: [String] = []
    var name = ""
    var inString = false
    for character in text.dropFirst() {
      if character == "\"" {
        inString.toggle()
        name = ""
        continue
      }
      if inString { continue }
      if character.isLetter || character.isNumber || character == "." || character == "_" {
        name.append(character)
        continue
      }
      if character == "(" {
        open.append(name.uppercased())
      } else if character == ")" {
        _ = open.popLast()
      }
      name = ""
    }
    for candidate in open.reversed() {
      if let entry = FormulaFunctionCatalog.entry(named: candidate) { return entry.signatureLine }
    }
    return nil
  }
}
