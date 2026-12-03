import Combine
import SparkGridCore
import UIKit
import UniformTypeIdentifiers

/// An open workbook file (Nov 24). Spark Grid's own start screen opens files itself, so this
/// does what `DocumentGroup` did: reads the file, autosaves edits as .xlsx, and gives the screen
/// the undo manager whose changes mark the file as edited. CSV, Numbers and OpenDocument files
/// open read-only, as before, so they are never written over with a workbook.
final class WorkbookFile: UIDocument {
  private(set) var workbook: WorkbookDocument?
  private(set) var contentType: UTType = .spreadsheetML

  /// Only .xlsx files are saved; the rest are shown.
  var isEditable: Bool { contentType.conforms(to: .spreadsheetML) }

  var name: String { fileURL.deletingPathExtension().lastPathComponent }

  /// In Spark Grid's own folder, so it can be renamed and deleted here.
  var isLocal: Bool {
    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    return fileURL.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path)
  }

  override func load(fromContents contents: Any, ofType typeName: String?) throws {
    let wrapper: FileWrapper
    if let file = contents as? FileWrapper {
      wrapper = file
    } else if let data = contents as? Data {
      wrapper = FileWrapper(regularFileWithContents: data)
    } else {
      throw CocoaError(.fileReadCorruptFile)
    }
    wrapper.preferredFilename = fileURL.lastPathComponent
    let type =
      typeName.flatMap(UTType.init) ?? UTType(filenameExtension: fileURL.pathExtension)
      ?? .spreadsheetML
    contentType = type
    workbook = try MainActor.assumeIsolated { try WorkbookDocument(file: wrapper, type: type) }
  }

  override func contents(forType typeName: String) throws -> Any {
    guard isEditable, let workbook else { throw CocoaError(.fileWriteNoPermission) }
    return try MainActor.assumeIsolated { try workbook.xlsxData() }
  }

  /// The file's own type; never saved as anything else.
  override var savingFileType: String? { contentType.identifier }

  // MARK: Versions (Browse Versions)

  /// Whether the file as it was opened has been kept, and when a version was last kept.
  private var keptOpenedVersion = false
  private var lastVersionKept: Date?

  /// Keeps the file as it was opened before the first save, and a version at most every ten
  /// minutes after, as the Mac does. Runs on the save's own queue, inside its file access.
  override func writeContents(
    _ contents: Any, andAttributes attributes: [AnyHashable: Any]? = nil, safelyTo url: URL,
    for saveOperation: UIDocument.SaveOperation
  ) throws {
    if !keptOpenedVersion, saveOperation == .forOverwriting {
      WorkbookVersions.keep(url)
      keptOpenedVersion = true
    }
    try super.writeContents(
      contents, andAttributes: attributes, safelyTo: url, for: saveOperation)
    let now = Date()
    if lastVersionKept.map({ now.timeIntervalSince($0) >= WorkbookVersions.autosaveInterval })
      ?? true
    {
      lastVersionKept = now
      WorkbookVersions.keep(url)
    }
  }

  /// The file as it is when closed, kept after the last save.
  func keepClosingVersion() {
    guard isEditable else { return }
    let url = fileURL
    DispatchQueue.global(qos: .utility).async {
      let reading = url.startAccessingSecurityScopedResource()
      defer { if reading { url.stopAccessingSecurityScopedResource() } }
      WorkbookVersions.keep(url)
    }
  }
}

/// The start screen's files: workbooks in Spark Grid's folder, and files opened from elsewhere
/// in Files (kept as bookmarks so they open again), most recent first.
@MainActor
final class WorkbookLibrary: ObservableObject {
  static let shared = WorkbookLibrary()

  struct Item: Identifiable, Equatable {
    var url: URL
    var modified: Date
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var kind: String { url.pathExtension.uppercased() }
    /// In Spark Grid's own folder, so it can be renamed here.
    var isLocal: Bool
  }

  @Published private(set) var items: [Item] = []

  private let bookmarksKey = "recentFileBookmarks"
  private var folder: URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
  }

  private init() { refresh() }

  func refresh() {
    let fileManager = FileManager.default
    let types = Set(["xlsx", "xlsm", "xls", "csv", "tsv", "txt", "ods", "numbers"])
    var found: [Item] = []
    let local =
      (try? fileManager.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
        options: [.skipsHiddenFiles])) ?? []
    for url in local where types.contains(url.pathExtension.lowercased()) {
      found.append(Item(url: url, modified: Self.modified(url), isLocal: true))
    }
    for url in bookmarkedURLs() where !found.contains(where: { $0.url == url }) {
      found.append(Item(url: url, modified: Self.modified(url), isLocal: false))
    }
    items = found.sorted { $0.modified > $1.modified }
  }

  private static func modified(_ url: URL) -> Date {
    let reading = url.startAccessingSecurityScopedResource()
    defer { if reading { url.stopAccessingSecurityScopedResource() } }
    return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
      .contentModificationDate ?? .distantPast
  }

  /// Remembers a file opened from elsewhere, so it shows under Recent.
  func remember(_ url: URL) {
    guard !url.path.hasPrefix(folder.path) else { return refresh() }
    let reading = url.startAccessingSecurityScopedResource()
    defer { if reading { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? url.bookmarkData() else { return }
    var stored = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
    stored.removeAll { Self.resolve($0) == url }
    stored.insert(data, at: 0)
    UserDefaults.standard.set(Array(stored.prefix(30)), forKey: bookmarksKey)
    refresh()
  }

  /// Takes a file off the Recent list without touching the file.
  func forget(_ url: URL) {
    var stored = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
    stored.removeAll { Self.resolve($0) == url }
    UserDefaults.standard.set(stored, forKey: bookmarksKey)
    refresh()
  }

  private func bookmarkedURLs() -> [URL] {
    let stored = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
    return stored.compactMap(Self.resolve)
  }

  private static func resolve(_ data: Data) -> URL? {
    var stale = false
    return try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
  }

  /// A new file in Spark Grid's folder, named `base`, `base 2`, … so none is written over.
  func newFile(named base: String, workbook: Workbook) throws -> URL {
    var name = base
    var number = 2
    while FileManager.default.fileExists(
      atPath: folder.appendingPathComponent(name + ".xlsx").path)
    {
      name = "\(base) \(number)"
      number += 1
    }
    let url = folder.appendingPathComponent(name + ".xlsx")
    let data = try WorkbookDocument(workbook: workbook).xlsxData()
    try data.write(to: url, options: .atomic)
    refresh()
    return url
  }

  /// A copy beside the file, named "<name> copy" (then "copy 2"…), as Files names them.
  func duplicate(_ url: URL) throws -> URL {
    let reading = url.startAccessingSecurityScopedResource()
    defer { if reading { url.stopAccessingSecurityScopedResource() } }
    let base = url.deletingPathExtension().lastPathComponent + " copy"
    let ext = url.pathExtension
    var name = base
    var number = 2
    while FileManager.default.fileExists(
      atPath: folder.appendingPathComponent(name).appendingPathExtension(ext).path)
    {
      name = "\(base) \(number)"
      number += 1
    }
    let target = folder.appendingPathComponent(name).appendingPathExtension(ext)
    try FileManager.default.copyItem(at: url, to: target)
    refresh()
    return target
  }

  /// A new file in Spark Grid's folder holding `source`'s contents, named `base` (then
  /// "base 2"…). For Browse Versions › Open a Copy.
  func copy(_ source: URL, named base: String) throws -> URL {
    let ext = source.pathExtension.isEmpty ? "xlsx" : source.pathExtension
    let clean = base.replacingOccurrences(of: "/", with: "-").replacingOccurrences(
      of: ":", with: ".")
    var name = clean
    var number = 2
    while FileManager.default.fileExists(
      atPath: folder.appendingPathComponent(name).appendingPathExtension(ext).path)
    {
      name = "\(clean) \(number)"
      number += 1
    }
    let target = folder.appendingPathComponent(name).appendingPathExtension(ext)
    try FileManager.default.copyItem(at: source, to: target)
    refresh()
    return target
  }

  /// Moves a file in Spark Grid's folder to the Trash (Recently Deleted in Files), so it can be
  /// got back; a file from elsewhere only leaves the list.
  func delete(_ item: Item) throws {
    if item.isLocal {
      try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
    } else {
      forget(item.url)
    }
    refresh()
  }

  /// Renames a file in Spark Grid's folder. False when the name is taken or empty.
  @discardableResult
  func rename(_ item: Item, to newName: String) -> Bool {
    let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "/", with: "-")
    guard item.isLocal, !trimmed.isEmpty else { return false }
    let target = item.url.deletingLastPathComponent()
      .appendingPathComponent(trimmed).appendingPathExtension(item.url.pathExtension)
    guard !FileManager.default.fileExists(atPath: target.path) else { return false }
    let done = (try? FileManager.default.moveItem(at: item.url, to: target)) != nil
    if done { WorkbookVersions.move(from: item.url, to: target) }
    refresh()
    return done
  }
}
