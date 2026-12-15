import AppKit
import SparkGridCore
import UniformTypeIdentifiers

/// Format › Add Fonts… on the Mac: the file panel. Copying and loading the fonts is shared with
/// iPad (`Shared/ImportedFonts.swift`).
extension ImportedFonts {
  /// Asks for font files, copies and loads them, and says which families were added.
  static func chooseAndAdd(in window: NSWindow?, then done: @escaping ([String]) -> Void) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    panel.allowedContentTypes = [.font]
    panel.message = String(
      localized: "Choose font files (.ttf, .otf or .ttc) to use in Spark Grid.")
    panel.prompt = String(localized: "Add Fonts")
    let handle: (NSApplication.ModalResponse) -> Void = { response in
      guard response == .OK else { return }
      done(add(panel.urls))
    }
    if let window {
      panel.beginSheetModal(for: window, completionHandler: handle)
    } else {
      handle(panel.runModal())
    }
  }

}
