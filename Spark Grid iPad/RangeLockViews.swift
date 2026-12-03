import SparkGridCore
import SwiftUI

/// What Sheet › Protection is asking for about ranges (Nov 25).
enum RangeLockRequest: Identifiable {
  /// Lock Range… or Allow Edit Range… on the selection.
  case lock(CellRange)
  case editRange(CellRange)
  /// A password to take a lock off, or to open an edit range.
  case removeLock(RangeLock)
  case unlockEditRange(EditableRange)

  var id: String {
    switch self {
    case .lock(let range): "lock \(range.a1Label)"
    case .editRange(let range): "edit \(range.a1Label)"
    case .removeLock(let lock): "remove \(lock.id)"
    case .unlockEditRange(let range): "unlock \(range.name)"
    }
  }
}

/// Lock Range and Allow Edit Range, as the Mac's dialogs: a name and an optional password
/// typed twice.
struct RangeLockView: View {
  var request: RangeLockRequest
  var onSave: (_ name: String, _ password: String?) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var password = ""
  @State private var confirm = ""

  private var isLock: Bool {
    if case .lock = request { return true }
    return false
  }

  private var range: CellRange? {
    switch request {
    case .lock(let range), .editRange(let range): range
    default: nil
    }
  }

  private var mismatch: Bool { !password.isEmpty && password != confirm }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(range?.a1Label ?? "Name", text: $name)
        } header: {
          Text("Name")
        }
        Section {
          SecureField("Password (optional)", text: $password).sheetPasswordField()
          SecureField("Confirm", text: $confirm).sheetPasswordField()
        } footer: {
          if mismatch {
            Text("The passwords don't match.").foregroundStyle(.red)
          } else if isLock {
            Text(
              "Nothing in \(range?.a1Label ?? "the range") can be typed over, formatted, cleared "
                + "or moved until the lock is removed, whether the sheet is protected or not.")
          } else {
            Text(
              "\(range?.a1Label ?? "The range") stays open to typing when the sheet is "
                + "protected. With a password, it opens once the password is given.")
          }
        }
      }
      .navigationTitle(isLock ? "Lock Range" : "Allow Edit Range")
      .navigationBarTitleDisplayMode(.inline)
      .navigationBarBackButtonHidden()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(isLock ? "Lock" : "Allow") {
            onSave(name, password.isEmpty ? nil : password)
            dismiss()
          }
          .disabled(mismatch)
        }
      }
    }
  }
}

/// The range sheets and password prompts, kept out of `WorkbookScreen`'s body so it still
/// type-checks in time.
struct RangeLockSheets: ViewModifier {
  @ObservedObject var document: WorkbookDocument
  @Binding var request: RangeLockRequest?
  var undoManager: UndoManager?

  @State private var asking: RangeLockRequest?
  @State private var password = ""
  @State private var wrong = false

  func body(content: Content) -> some View {
    content
      .sheet(
        item: Binding(
          get: {
            switch request {
            case .lock, .editRange: request
            default: nil
            }
          }, set: { if $0 == nil { request = nil } })
      ) { current in
        RangeLockView(request: current) { name, password in
          switch current {
          case .lock(let range):
            document.lockRange(range, name: name, password: password, undoManager: undoManager)
          case .editRange(let range):
            document.addEditRange(range, name: name, password: password, undoManager: undoManager)
          default: break
          }
        }
      }
      .onChange(of: request?.id) {
        switch request {
        case .removeLock(let lock) where lock.passwordHash == nil:
          document.removeRangeLock(lock.id, password: "", undoManager: undoManager)
          request = nil
        case .removeLock, .unlockEditRange:
          password = ""
          asking = request
          request = nil
        default: break
        }
      }
      .alert(
        title, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
        presenting: asking
      ) { current in
        SecureField("Password", text: $password).sheetPasswordField()
        Button("Cancel", role: .cancel) {}
        Button(isRemove(current) ? "Remove" : "Unlock") {
          var ok = false
          switch current {
          case .removeLock(let lock):
            ok = document.removeRangeLock(lock.id, password: password, undoManager: undoManager)
          case .unlockEditRange(let range):
            ok = document.unlockEditRange(named: range.name, password: password)
          default: break
          }
          if !ok { wrong = true }
        }
      } message: { current in
        switch current {
        case .removeLock(let lock): Text("Type the password \(lock.name) was locked with.")
        case .unlockEditRange(let range): Text("Type the password for \(range.name).")
        default: Text("")
        }
      }
      .alert("That password isn't right", isPresented: $wrong) {
        Button("OK", role: .cancel) {}
      }
  }

  private var title: String {
    guard let asking else { return "" }
    return isRemove(asking) ? "Remove Range Lock" : "Unlock Edit Range"
  }

  private func isRemove(_ request: RangeLockRequest) -> Bool {
    if case .removeLock = request { return true }
    return false
  }
}
