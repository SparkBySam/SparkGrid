import AppKit
import UniformTypeIdentifiers

/// Clicking a workbook's name in its title bar renames or moves the file (1.8, Sam, Nov 25), as
/// in other Mac document apps. AppKit offers that popover (Name, Tags, Where) for a window whose
/// controller has a document, and does the rename or move itself, with the sandbox's leave to
/// change the file's folder. This document only carries the file's place: Spark Grid reads,
/// saves, autosaves and asks about unsaved changes itself, so this never does any of them.
/// `onMove` hands the new place to the window's store.
final class WorkbookTitleDocument: NSDocument {
  /// The file's new place after a rename or move from the title bar.
  nonisolated(unsafe) var onMove: ((URL) -> Void)?
  /// Whether the workbook has unsaved changes, for the title's "Edited".
  nonisolated(unsafe) var hasChanges = false

  nonisolated override class var autosavesInPlace: Bool { true }

  /// AppKit only offers rename and move for a document it believes it can write, so this
  /// document claims every type Spark Grid opens. It never writes them (`data(ofType:)`).
  nonisolated static let workbookTypes = [
    "org.openxmlformats.spreadsheetml.sheet", "public.comma-separated-values-text",
    "public.tab-separated-values-text", "org.oasis-open.opendocument.spreadsheet",
    "com.apple.iwork.numbers.sheetpro", "public.data",
  ]

  nonisolated override class var readableTypes: [String] { workbookTypes }

  nonisolated override class var writableTypes: [String] { workbookTypes }

  nonisolated override class func isNativeType(_ type: String) -> Bool { true }

  nonisolated override func writableTypes(for saveOperation: NSDocument.SaveOperationType)
    -> [String]
  {
    [fileType ?? "public.data"]
  }

  nonisolated override func fileNameExtension(
    forType typeName: String, saveOperation: NSDocument.SaveOperationType
  ) -> String? {
    fileURL?.pathExtension
  }

  /// The file's type, which AppKit needs to keep the extension through a rename.
  static func type(of url: URL) -> String {
    (UTType(filenameExtension: url.pathExtension) ?? .data).identifier
  }

  nonisolated override var fileURL: URL? {
    didSet {
      guard let fileURL, let oldValue, fileURL != oldValue else { return }
      nonisolated(unsafe) let move = onMove
      if Thread.isMainThread {
        move?(fileURL)
      } else {
        DispatchQueue.main.async { move?(fileURL) }
      }
    }
  }

  nonisolated override var isDocumentEdited: Bool { hasChanges }

  nonisolated override var hasUnautosavedChanges: Bool { false }

  nonisolated override func makeWindowControllers() {}

  nonisolated override func read(from data: Data, ofType typeName: String) throws {}

  nonisolated override func data(ofType typeName: String) throws -> Data {
    throw CocoaError(.featureUnsupported)
  }

  nonisolated override func autosave(
    withImplicitCancellability autosavingIsImplicitlyCancellable: Bool,
    completionHandler: @escaping ((any Error)?) -> Void
  ) {
    completionHandler(nil)
  }

  /// The window's own close asks about unsaved changes; this says yes to AppKit.
  nonisolated override func canClose(
    withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?,
    contextInfo: UnsafeMutableRawPointer?
  ) {
    guard let shouldCloseSelector else { return }
    let target = delegate as AnyObject
    typealias Reply =
      @convention(c) (
        AnyObject, Selector, NSDocument, Bool, UnsafeMutableRawPointer?
      ) -> Void
    let reply = unsafeBitCast(target.method(for: shouldCloseSelector), to: Reply.self)
    reply(target, shouldCloseSelector, self, true, contextInfo)
  }
}
