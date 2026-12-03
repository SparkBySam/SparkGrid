import UIKit
import UniformTypeIdentifiers

/// iPadOS's Files picker, shown from the window in front. Used where SwiftUI's `fileImporter`
/// didn't open (Add Fonts, Nov 25). Hands back copies of the files picked, so no access to the
/// originals is needed.
@MainActor
enum FilesPicker {
  private final class Delegate: NSObject, UIDocumentPickerDelegate {
    let done: ([URL]) -> Void
    init(done: @escaping ([URL]) -> Void) { self.done = done }

    func documentPicker(
      _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
    ) {
      done(urls)
      FilesPicker.current = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
      FilesPicker.current = nil
    }
  }

  /// Kept while the picker is up: the picker holds its delegate weakly.
  private static var current: Delegate?

  static func present(types: [UTType], multiple: Bool, then done: @escaping ([URL]) -> Void) {
    guard
      let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .first(where: { $0.activationState == .foregroundActive }),
      var top = scene.keyWindow?.rootViewController
    else { return }
    while let shown = top.presentedViewController { top = shown }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.allowsMultipleSelection = multiple
    let delegate = Delegate(done: done)
    current = delegate
    picker.delegate = delegate
    top.present(picker, animated: true)
  }
}
