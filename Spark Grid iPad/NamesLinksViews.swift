import SparkGridCore
import SwiftUI

/// Names on iPad (Nov 24), as the Mac's Name Manager: the workbook's names, Define Name for the
/// selection, and Delete.
struct NameManagerView: View {
  @ObservedObject var document: WorkbookDocument
  var selection: CellRange
  var undoManager: UndoManager?
  var onGo: (NamedRange) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var newName = ""

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Name for \(selection.a1Label)", text: $newName)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          Button("Define Name") {
            document.defineName(newName, range: selection, undoManager: undoManager)
            newName = ""
          }
          .disabled(document.nameProblem(newName) != nil)
        } header: {
          Text("New Name")
        } footer: {
          if !newName.isEmpty, let problem = document.nameProblem(newName) {
            Text(problem).foregroundStyle(.red)
          } else {
            Text("Formulas can use the name in place of the cells, as =SUM(Sales).")
          }
        }
        Section("Names in This Workbook") {
          if document.definedNames.isEmpty {
            Text("No names yet.").foregroundStyle(.secondary)
          }
          ForEach(document.definedNames, id: \.name) { name in
            Button {
              onGo(name)
              dismiss()
            } label: {
              LabeledContent(name.name, value: name.referenceText)
            }
            .foregroundStyle(.primary)
            .swipeActions {
              Button("Delete", role: .destructive) {
                document.deleteName(name.name, undoManager: undoManager)
              }
            }
          }
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Names")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
  }
}

/// Insert › Link… on iPad: a web or mail address, or a place in the workbook, and the text.
struct LinkEditorView: View {
  var range: CellRange
  var currentText: String
  var onSave: (_ web: String?, _ place: String?, _ text: String) -> Void
  var onRemove: (() -> Void)?

  @Environment(\.dismiss) private var dismiss
  @State private var toPlace = false
  @State private var address = ""
  @State private var text: String

  init(
    range: CellRange, currentText: String, existing: CellHyperlink?,
    onSave: @escaping (String?, String?, String) -> Void, onRemove: (() -> Void)?
  ) {
    self.range = range
    self.currentText = currentText
    self.onSave = onSave
    self.onRemove = onRemove
    _text = State(initialValue: currentText)
    if let place = existing?.place {
      _toPlace = State(initialValue: true)
      _address = State(initialValue: place)
    } else {
      _address = State(initialValue: existing?.outsideTarget ?? "")
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Link To", selection: $toPlace) {
            Text("Web or Email").tag(false)
            Text("Place in Workbook").tag(true)
          }
          .pickerStyle(.segmented)
          TextField(toPlace ? "Sheet2!A1 or a name" : "example.com or name@example.com", text: $address)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(toPlace ? .default : .URL)
          TextField("Text to show", text: $text)
        } footer: {
          Text("Links \(range.a1Label). A tap on the cell, then Open, follows it.")
        }
        if let onRemove {
          Section {
            Button("Remove Link", role: .destructive) {
              onRemove()
              dismiss()
            }
          }
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle(onRemove == nil ? "Insert Link" : "Edit Link")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            onSave(toPlace ? nil : address, toPlace ? address : nil, text)
            dismiss()
          }
          .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
    }
  }
}
