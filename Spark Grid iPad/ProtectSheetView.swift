import SparkGridCore
import SwiftUI

/// Protect Sheet on iPad (Nov 24), as the Mac's dialog: an optional password typed twice, and
/// the kinds of change still allowed.
struct ProtectSheetView: View {
  var sheetName: String
  var onProtect: (_ password: String?, _ allowing: Set<SheetProtection.Permission>) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var password = ""
  @State private var confirm = ""
  @State private var allowed: Set<SheetProtection.Permission> = []

  private var mismatch: Bool { !password.isEmpty && password != confirm }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          SecureField("Password (optional)", text: $password).sheetPasswordField()
          SecureField("Confirm", text: $confirm).sheetPasswordField()
        } footer: {
          if mismatch {
            Text("The passwords don't match.").foregroundStyle(.red)
          } else {
            Text(
              "Locked cells, rows, columns and formatting on \(sheetName) can't be changed. "
                + "Protection guards against mistakes; it doesn't encrypt the file.")
          }
        }
        Section {
          ForEach(SheetProtection.Permission.allCases, id: \.self) { permission in
            Toggle(
              permission.title,
              isOn: Binding(
                get: { allowed.contains(permission) },
                set: { on in
                  if on { allowed.insert(permission) } else { allowed.remove(permission) }
                }))
          }
        } header: {
          Text("Still Allow")
        } footer: {
          Text(
            "To leave some cells open for typing, select them and choose Tools › Protection › "
              + "Unlock Selected Cells before protecting.")
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Protect Sheet")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Protect") {
            onProtect(password.isEmpty ? nil : password, allowed)
            dismiss()
          }
          .disabled(mismatch)
        }
      }
    }
  }
}

extension View {
  /// A sheet or range password: not an account password, so iPadOS mustn't offer to make a
  /// strong one or save it in Passwords (Nov 25: its prompt took over the dialog).
  func sheetPasswordField() -> some View {
    textContentType(.oneTimeCode)
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
  }
}
