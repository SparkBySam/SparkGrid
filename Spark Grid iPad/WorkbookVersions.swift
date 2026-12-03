import CryptoKit
import Foundation

/// Earlier versions of a workbook on iPad (Nov 25, as the Mac's File › Browse Versions). The Mac
/// keeps them in macOS's version store, which iPadOS doesn't offer to apps, so here they're
/// copies in Spark Grid's own Application Support folder, one folder per workbook: never in
/// Files, never shared. As on the Mac: the file as it was opened, before the first save; then at
/// most one every ten minutes of autosave; and one when it's closed. The newest 50 are kept.
enum WorkbookVersions {
  static let keepKey = "keepVersions"
  static let autosaveInterval: TimeInterval = 600
  static let limit = 50

  struct Version: Identifiable, Hashable {
    var url: URL
    var date: Date
    var id: URL { url }
  }

  /// On unless turned off in Settings (the Mac's key).
  static var isOn: Bool {
    UserDefaults.standard.object(forKey: keepKey) == nil
      ? true : UserDefaults.standard.bool(forKey: keepKey)
  }

  private static var root: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Versions", isDirectory: true)
  }

  /// The folder for one workbook, named from its path. A file in Spark Grid's own container is
  /// named by its path inside it, as iPadOS moves the container when the app is updated.
  static func folder(for file: URL) -> URL {
    var path = file.standardizedFileURL.resolvingSymlinksInPath().path
    let home = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL
      .resolvingSymlinksInPath().path
    if path.hasPrefix(home + "/") { path = "~" + path.dropFirst(home.count) }
    let digest = SHA256.hash(data: Data(path.utf8)).prefix(12)
    let name = digest.map { String(format: "%02x", $0) }.joined()
    return root.appendingPathComponent(name, isDirectory: true)
  }

  /// Earlier versions of `file`, newest first.
  static func versions(of file: URL) -> [Version] {
    let folder = folder(for: file)
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
        options: [.skipsHiddenFiles])) ?? []
    return urls.map { url in
      Version(
        url: url,
        date: (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
          .contentModificationDate ?? .distantPast)
    }
    .sorted { $0.date > $1.date }
  }

  /// Copies `file` as it is on disk now, unless the newest version already holds it. Off the
  /// main thread is fine; the caller has the file's access.
  static func keep(_ file: URL) {
    guard isOn, FileManager.default.fileExists(atPath: file.path),
      let fileDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
        .contentModificationDate
    else { return }
    let existing = versions(of: file)
    if let newest = existing.first, newest.date >= fileDate.addingTimeInterval(-1) { return }
    let folder = folder(for: file)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let target = folder.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(file.pathExtension)
    guard (try? FileManager.default.copyItem(at: file, to: target)) != nil else { return }
    // The copy keeps the file's date, so the list shows when that content was saved.
    try? FileManager.default.setAttributes([.modificationDate: fileDate], ofItemAtPath: target.path)
    for old in versions(of: file).dropFirst(limit) {
      try? FileManager.default.removeItem(at: old.url)
    }
  }

  /// After Spark Grid renames or moves a file, its versions go with it.
  static func move(from old: URL, to new: URL) {
    let source = folder(for: old)
    guard FileManager.default.fileExists(atPath: source.path) else { return }
    let target = folder(for: new)
    try? FileManager.default.removeItem(at: target)
    try? FileManager.default.moveItem(at: source, to: target)
  }

  static func title(of version: Version) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .medium
    formatter.doesRelativeDateFormatting = true
    return formatter.string(from: version.date)
  }
}
