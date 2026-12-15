import SparkGridCore
import SwiftUI

/// Data › Text to Columns… on iPad (Nov 24), as the Mac's: split one column's text into the
/// columns to its right, by commas, tabs, spaces, semicolons or another character, with a
/// preview of the first rows.
struct TextToColumnsView: View {
  let document: WorkbookDocument
  var source: CellRange
  var onSplit: (TextSplitter.Options) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var comma = true
  @State private var tab = false
  @State private var space = false
  @State private var semicolon = false
  @State private var other = ""
  @State private var mergeRepeats = false

  private var options: TextSplitter.Options {
    var set = Set<Character>()
    if comma { set.insert(",") }
    if tab { set.insert("\t") }
    if space { set.insert(" ") }
    if semicolon { set.insert(";") }
    if let extra = other.first { set.insert(extra) }
    return TextSplitter.Options(delimiters: set, mergeRepeats: mergeRepeats)
  }

  private var preview: [[String]] { document.textToColumnsGrid(source, options: options, limit: 6) }
  private var width: Int {
    document.textToColumnsGrid(source, options: options).map(\.count).max() ?? 1
  }

  var body: some View {
    NavigationStack {
      Form {
        let overwrites = document.textToColumnsOverwrites(source, width: width)
        if overwrites > 0 {
          Section {
            Label(
              overwrites == 1
                ? String(localized: "1 filled cell to the right will be replaced.")
                : String(localized: "\(overwrites) filled cells to the right will be replaced."),
              systemImage: "exclamationmark.triangle"
            )
            .foregroundStyle(.orange)
          }
        }
        Section {
          Toggle("Comma", isOn: $comma)
          Toggle("Tab", isOn: $tab)
          Toggle("Space", isOn: $space)
          Toggle("Semicolon", isOn: $semicolon)
          TextField("Other character", text: $other)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          Toggle("Treat Repeats as One", isOn: $mergeRepeats)
        } header: {
          Text("Split At")
        } footer: {
          Text(
            width == 1
              ? String(
                localized: "Splits \(source.a1Label) into 1 column. Text in quotes stays together.")
              : String(
                localized:
                  "Splits \(source.a1Label) into \(width) columns. Text in quotes stays together."))
        }
        Section("Preview") {
          ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
              ForEach(Array(preview.enumerated()), id: \.offset) { _, row in
                GridRow {
                  ForEach(Array(row.enumerated()), id: \.offset) { _, field in
                    Text(field.isEmpty ? " " : field)
                      .font(.system(.footnote, design: .monospaced))
                      .padding(.horizontal, 6)
                      .padding(.vertical, 3)
                      .background(
                        Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
                  }
                }
              }
            }
          }
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Text to Columns")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Split") {
            onSplit(options)
            dismiss()
          }
          .disabled(!options.splits || width < 2)
        }
      }
    }
  }
}
