import SparkGridCore
import SwiftUI
import UIKit

/// Spark Grid on iPad (iPad version, step 2, Nov 23). One purchase covers this and the Mac app:
/// both use the bundle ID com.sparkbysam.SparkGrid.
@main
struct SparkGridiPadApp: App {
  init() {
    // Fonts added to Spark Grid earlier, for the font menu and the cells that use them.
    MainActor.assumeIsolated { ImportedFonts.registerSaved() }
    // Numbers shown with the region's marks (`1 234,50` in France) unless Settings says otherwise.
    MainActor.assumeIsolated { RegionalNumbers.start() }
    // Settings › Appearance on every window as each one opens.
    NotificationCenter.default.addObserver(
      forName: UIScene.willEnterForegroundNotification, object: nil, queue: .main
    ) { _ in MainActor.assumeIsolated { iPadSettings.applyAppearance() } }
    NotificationCenter.default.addObserver(
      forName: UIScene.didActivateNotification, object: nil, queue: .main
    ) { _ in MainActor.assumeIsolated { iPadSettings.applyAppearance() } }
  }

  var body: some Scene {
    // Each window shows the start screen or one workbook (Nov 24: Spark Grid's own start screen
    // in place of iPadOS's, which allowed two buttons and no Settings).
    WindowGroup {
      AppWindow()
        // A file sent from Files opens in the window in front, not in a new hidden one.
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
    }
    .handlesExternalEvents(matching: [])
  }
}

/// One window: the start screen, or the workbook opened from it or from Files.
struct AppWindow: View {
  /// Read here so a new accent redraws the window's controls.
  @AppStorage(iPadSettings.accentKey) private var accent = iPadSettings.Accent.amber
  @State private var file: WorkbookFile?
  /// The file being read, and the folder access kept while it's open.
  @State private var opening = false
  @State private var accessing: URL?
  @State private var problem: String?
  @State private var renaming = false
  @State private var renameText = ""
  @State private var moving = false
  @State private var confirmingDelete = false
  @State private var browsingVersions = false
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    Group {
      if let file, let workbook = file.workbook {
        NavigationStack {
          WorkbookScreen(
            document: workbook, canEdit: file.isEditable, fileName: file.name,
            undoManager: file.undoManager
          )
          .navigationTitle(file.name)
          .navigationBarTitleDisplayMode(.inline)
          // The title's menu: what Apple's document screen used to offer there.
          .toolbarTitleMenu {
            if file.isLocal {
              Button("Rename…", systemImage: "pencil") {
                renameText = file.name
                renaming = true
              }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(file) }
            Button("Move To…", systemImage: "folder") { moving = true }
            if file.isEditable {
              Button("Browse Versions…", systemImage: "clock.arrow.circlepath") {
                file.autosave { _ in browsingVersions = true }
              }
            }
            Divider()
            if file.isLocal {
              Button("Delete", systemImage: "trash", role: .destructive) { confirmingDelete = true }
            }
          }
          .toolbarRole(.editor)
          .sheet(isPresented: $browsingVersions) {
            VersionsView(file: file, workbook: workbook) { copy in open(copy) }
          }
          .toolbar {
            ToolbarItem(placement: .topBarLeading) {
              Button("Close", systemImage: "chevron.backward") { close() }
                .keyboardShortcut("w", modifiers: .command)
            }
          }
        }
      } else {
        StartScreen { url in open(url) }
          .overlay {
            if opening { ProgressView().controlSize(.large) }
          }
      }
    }
    .tint(iPadSettings.Accent(rawValue: accent.rawValue).map { Color(uiColor: $0.onLight) })
    .onOpenURL { url in open(url) }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { file?.autosave(completionHandler: nil) }
    }
    .alert("Rename", isPresented: $renaming) {
      TextField("Name", text: $renameText)
      Button("Cancel", role: .cancel) {}
      Button("Rename") { rename(to: renameText) }
    }
    .confirmationDialog(
      "Delete \(file?.name ?? "")?", isPresented: $confirmingDelete, titleVisibility: .visible
    ) {
      Button("Delete", role: .destructive) { deleteOpenFile() }
    } message: {
      Text("It goes to Recently Deleted in Files, where it can be put back for 30 days.")
    }
    .fileMover(isPresented: $moving, file: file?.fileURL) { result in
      // Files has moved it; open it from where it went, with its versions.
      if case .success(let url) = result {
        if let old = file?.fileURL { WorkbookVersions.move(from: old, to: url) }
        file = nil
        open(url)
      }
    }
    .alert(
      "Couldn't Open the File",
      isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(problem ?? "")
    }
  }

  private func open(_ url: URL) {
    guard !opening else { return }
    if file != nil { close() }
    opening = true
    let reading = url.startAccessingSecurityScopedResource()
    let document = WorkbookFile(fileURL: url)
    document.open { ok in
      opening = false
      if ok, document.workbook != nil {
        accessing = reading ? url : nil
        file = document
        WorkbookLibrary.shared.remember(url)
      } else {
        if reading { url.stopAccessingSecurityScopedResource() }
        problem =
          String(
            localized:
              "\(url.lastPathComponent) couldn't be read. It may be damaged or not a spreadsheet.")
      }
    }
  }

  /// Saves, closes, renames the file in its folder, and opens it again under the new name.
  private func rename(to newName: String) {
    guard let current = file else { return }
    let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "/", with: "-")
    guard !trimmed.isEmpty, trimmed != current.name else { return }
    let source = current.fileURL
    let target = source.deletingLastPathComponent().appendingPathComponent(trimmed)
      .appendingPathExtension(source.pathExtension)
    guard !FileManager.default.fileExists(atPath: target.path) else {
      problem = String(localized: "There's already a file named \(trimmed).")
      return
    }
    file = nil
    current.close { _ in
      do {
        try FileManager.default.moveItem(at: source, to: target)
        WorkbookVersions.move(from: source, to: target)
        open(target)
      } catch {
        problem = error.localizedDescription
        open(source)
      }
    }
  }

  private func duplicate(_ current: WorkbookFile) {
    current.save(to: current.fileURL, for: .forOverwriting) { _ in
      do {
        let copy = try WorkbookLibrary.shared.duplicate(current.fileURL)
        close()
        open(copy)
      } catch {
        problem = error.localizedDescription
      }
    }
  }

  private func deleteOpenFile() {
    guard let current = file else { return }
    let url = current.fileURL
    file = nil
    current.close { _ in
      try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
      WorkbookLibrary.shared.refresh()
    }
  }

  private func close() {
    guard let closing = file else { return }
    let access = accessing
    file = nil
    accessing = nil
    closing.close { _ in
      closing.keepClosingVersion()
      access?.stopAccessingSecurityScopedResource()
      WorkbookLibrary.shared.refresh()
    }
  }
}

/// The accent the iPad screens use: Spark amber, or another color from Settings › Accent Color
/// (Sam, Nov 24: the Mac has the option). iPadOS has no accent setting of its own, so the choices
/// are macOS's accent colors. `amberOnLight` is the shade for text and symbols on light grounds.
enum SparkColors {
  static var amber: Color { Color(uiColor: iPadSettings.accent.color) }
  static var amberOnLight: Color { Color(uiColor: iPadSettings.accent.onLight) }
}
