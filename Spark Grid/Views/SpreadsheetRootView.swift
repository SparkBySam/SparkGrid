import AppKit
import SparkGridCore
import SwiftUI

struct SpreadsheetRootView: View {
  @Bindable var store: SpreadsheetDocumentStore
  @Bindable private var settings = AppSettings.shared
  @State private var showAbout = false

  var body: some View {
    ZStack {
      SpreadsheetWindowView(store: store) {
        store.documentDidChange()
      }
      .id(store.viewIdentity)
      .accessibilityHidden(store.showsStartScreen && !store.startScreenReturnsToDocument)
      // At launch the start screen covers the blank workbook it gives way to.
      if store.showsStartScreen && !store.startScreenReturnsToDocument {
        StartScreenView(store: store)
      }
      // Close and Quit wait for a big workbook's save to finish; without a sign the window
      // looked stuck for several seconds (Sam, Nov 19).
      if store.isSavingBeforeClosing {
        SavingBeforeClosingBadge(name: store.fileURL?.lastPathComponent ?? store.displayTitle)
      }
    }
    .sheet(isPresented: startScreenSheet) {
      StartScreenView(store: store, isSheet: true)
        .frame(width: 1040, height: 700)
    }
    .preferredColorScheme(settings.appearanceMode.colorScheme)
    .aboutPanel(isPresented: $showAbout)
    .onReceive(NotificationCenter.default.publisher(for: AppUINotifications.showAbout)) { _ in
      showAbout = true
    }
    .background {
      SpreadsheetWindowTitle(store: store)
    }
    .onChange(of: settings.autosaveEnabled) { _, _ in
      store.restartAutosave()
    }
    .onChange(of: settings.autosaveIntervalSeconds) { _, _ in
      store.restartAutosave()
    }
  }

  /// From File > New from Template over an open workbook.
  private var startScreenSheet: Binding<Bool> {
    Binding(
      get: { store.showsStartScreen && store.startScreenReturnsToDocument },
      set: { if !$0 { store.dismissStartScreen() } })
  }
}

/// "Saving…" in the middle of the window while Close or Quit waits for the file to be written.
private struct SavingBeforeClosingBadge: View {
  let name: String

  var body: some View {
    VStack(spacing: 10) {
      ProgressView().controlSize(.regular)
      Text("Saving \u{201C}\(name)\u{201D}…")
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(SparkStyle.label)
      Text("The window closes when the file is written.")
        .font(.system(size: 11))
        .foregroundStyle(SparkStyle.secondaryLabel)
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 18)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    .shadow(radius: 12)
    .accessibilityElement(children: .combine)
  }
}

/// Title updates live here so the root view does not refresh when dirty state changes.
/// The title goes on this document's own window, which may not be the one in front: a file
/// opened in the background, or one of several open documents.
private struct SpreadsheetWindowTitle: View {
  @Bindable var store: SpreadsheetDocumentStore

  var body: some View {
    WindowTitleSetter(
      title: store.displayTitle, name: store.titleName, file: store.fileURL,
      isDirty: store.isDirty, onMove: { [weak store] url in store?.fileWasMoved(to: url) }
    )
    .frame(width: 0, height: 0)
  }
}

private struct WindowTitleSetter: NSViewRepresentable {
  /// With "Edited" for a workbook with no file; a file's window shows AppKit's own.
  let title: String
  let name: String
  let file: URL?
  let isDirty: Bool
  let onMove: (URL) -> Void

  func makeNSView(context: Context) -> TitleView { TitleView() }

  func updateNSView(_ view: TitleView, context: Context) {
    view.title = title
    view.name = name
    view.file = file
    view.isDirty = isDirty
    view.onMove = onMove
    view.apply()
  }

  final class TitleView: NSView {
    var title = ""
    var name = ""
    var file: URL?
    var isDirty = false
    var onMove: (URL) -> Void = { _ in }
    /// Gives a saved workbook's title the rename and move popover (`WorkbookTitleDocument`).
    private var titleDocument: WorkbookTitleDocument?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      apply()
    }

    func apply() {
      guard let window else { return }
      let controller = window.windowController
      if let file, let controller {
        let document = titleDocument ?? WorkbookTitleDocument()
        titleDocument = document
        document.onMove = { [weak self] url in self?.onMove(url) }
        if document.fileURL != file {
          // Our own change of place: not a move from the title bar.
          let onMove = document.onMove
          document.onMove = nil
          document.fileURL = file
          document.fileType = WorkbookTitleDocument.type(of: file)
          document.onMove = onMove
        }
        document.hasChanges = isDirty
        // Attached with addWindowController, not `controller.document =`: that setter leaves the
        // controller out of `document.windowControllers`, so AppKit's rename and move (the title
        // click, File › Rename… and Move To…) found no window and did nothing (Sam, Nov 27).
        if controller.document !== document {
          (controller.document as? NSDocument)?.removeWindowController(controller)
          document.addWindowController(controller)
        }
        window.isDocumentEdited = isDirty
        // The bare name: with the window now the document's, AppKit adds "Edited" itself from
        // `isDocumentEdited` (Spark Grid's own made it "— Edited — Edited").
        if window.title != name { window.title = name }
      } else {
        if let titleDocument, let controller, controller.document === titleDocument {
          titleDocument.removeWindowController(controller)
          window.representedURL = nil
        }
        titleDocument = nil
        window.isDocumentEdited = false
        if window.title != title { window.title = title }
      }
    }
  }
}

#Preview {
  SpreadsheetRootView(store: SpreadsheetDocumentStore())
}
