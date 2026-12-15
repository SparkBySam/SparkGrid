import SparkGridCore
import SwiftUI
import UniformTypeIdentifiers

/// Browse Versions on iPad (Nov 25), as the Mac's: the versions Spark Grid kept of this workbook,
/// newest first. Restore puts one in place of the workbook, and Undo takes that back; Open a Copy
/// makes it a new file beside the others and opens it.
struct VersionsView: View {
  var file: WorkbookFile
  @ObservedObject var workbook: WorkbookDocument
  var onOpenCopy: (URL) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var versions: [WorkbookVersions.Version] = []
  @State private var selection: WorkbookVersions.Version?
  @State private var failure: String?

  var body: some View {
    NavigationStack {
      List {
        if versions.isEmpty {
          Text(
            WorkbookVersions.isOn
              ? "No earlier versions yet. Spark Grid keeps the workbook as it was opened, one every ten minutes while you work, and one when you close it."
              : "Keeping earlier versions is off. Turn it on in Settings."
          )
          .foregroundStyle(.secondary)
        } else {
          Section {
            ForEach(versions) { version in
              Button {
                selection = version
              } label: {
                HStack {
                  Image(systemName: selection == version ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selection == version ? SparkColors.amberOnLight : .secondary)
                  Text(WorkbookVersions.title(of: version)).foregroundStyle(.primary)
                  Spacer()
                  if version == versions.last {
                    Text("Oldest").font(.caption).foregroundStyle(.secondary)
                  }
                }
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityAddTraits(selection == version ? .isSelected : [])
            }
          } footer: {
            Text(
              "Restore replaces the workbook with the version you pick; Undo puts it back. Open a Copy makes it a new workbook. Versions stay on this iPad, in Spark Grid only."
            )
          }
        }
        if let failure {
          Text(failure).foregroundStyle(.red)
        }
      }
      .navigationTitle("Versions of \(file.name)")
      .navigationBarTitleDisplayMode(.inline)
      .navigationBarBackButtonHidden()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
        ToolbarItemGroup(placement: .bottomBar) {
          Button("Open a Copy", action: openCopy).disabled(selection == nil)
          Spacer()
          Button("Restore", action: restore)
            .buttonStyle(.borderedProminent)
            .disabled(selection == nil)
        }
      }
    }
    .onAppear { versions = WorkbookVersions.versions(of: file.fileURL) }
  }

  private func restore() {
    guard let selection else { return }
    do {
      let wrapper = try FileWrapper(url: selection.url, options: .immediate)
      let type = UTType(filenameExtension: selection.url.pathExtension) ?? .spreadsheetML
      let earlier = try WorkbookDocument(file: wrapper, type: type)
      workbook.replaceRebuilding(with: earlier.workbook, undoManager: file.undoManager)
      file.undoManager.setActionName(String(localized: "Restore Version"))
      dismiss()
    } catch {
      failure = String(localized: "Couldn't read that version: \(error.localizedDescription)")
    }
  }

  private func openCopy() {
    guard let selection else { return }
    let formatter = DateFormatter()
    formatter.dateFormat = "MMM d, h.mm a"
    let name = "\(file.name) (\(formatter.string(from: selection.date)))"
    do {
      let copy = try WorkbookLibrary.shared.copy(selection.url, named: name)
      dismiss()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onOpenCopy(copy) }
    } catch {
      failure = String(localized: "Couldn't copy that version: \(error.localizedDescription)")
    }
  }
}
