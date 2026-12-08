import AppKit
import Foundation
import SparkGridCore

/// Opening a big CSV: read off the main thread with a progress bar and Cancel, the first screen
/// of rows shown as soon as it is read, then more as the row count doubles, then the whole
/// sheet. The grid is read-only until the last swap, so no edit can be lost or saved half-read.
extension SpreadsheetDocumentStore {
  /// CSVs at least this big open this way; smaller ones open at once as before.
  nonisolated static let progressiveOpenBytes = 4 * 1_024 * 1_024

  /// A CSV big enough to show while it is read: not a workbook, a Numbers document or an
  /// OpenDocument file, and not a zip whatever its name says.
  nonisolated static func opensProgressively(_ url: URL) -> Bool {
    let ext = url.pathExtension.lowercased()
    guard !["xlsx", "xlsm", "numbers", "ods"].contains(ext) else { return false }
    guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
      size >= progressiveOpenBytes
    else { return false }
    return !startsLikeZip(url)
  }

  /// What the window held before the open began, put back when it is cancelled.
  struct StateBeforeOpening {
    var document: SpreadsheetDocument
    var fileURL: URL?
    var importedName: String?
    var showsStartScreen: Bool
    var startScreenReturnsToDocument: Bool
  }

  func loadProgressively(from url: URL) {
    let accessing = url.startAccessingSecurityScopedResource()
    let cancel = OpeningCancel()
    let generation = UUID()
    let loading = WorkbookLoadingWindow(filename: url.lastPathComponent) { [weak self] in
      self?.cancelOpening()
    }
    beginOpening(
      OpeningState(
        id: generation, url: url, cancel: cancel, loadingWindow: loading,
        before: StateBeforeOpening(
          document: document, fileURL: fileURL, importedName: importedName,
          showsStartScreen: showsStartScreen,
          startScreenReturnsToDocument: startScreenReturnsToDocument),
        accessingSecurityScope: accessing))

    let name = url.deletingPathExtension().lastPathComponent
    let sheetName = name.isEmpty ? "Sheet1" : name
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      // One sheet, filled again for each early view, so its id stays the same throughout.
      var sheet = Sheet(name: sheetName)
      var sentFraction = -1.0
      let callbacks = CSVImportCallbacks(
        progress: { done, total in
          let fraction = total > 0 ? Double(done) / Double(total) : 1
          guard fraction - sentFraction >= 0.005 || done == total else { return }
          sentFraction = fraction
          DispatchQueue.main.async {
            self?.openingDidProgress(generation, done: done, total: total)
          }
        },
        chunk: { cells, rows in
          sheet.replaceCells(cells)
          let early = Workbook(sheets: [sheet])
          DispatchQueue.main.async {
            self?.openingShowsEarlyRows(generation, early, rows: rows)
          }
        },
        isCancelled: { cancel.isCancelled })
      let outcome: Result<CSVImportResult, Error>
      do {
        outcome = .success(try CSVCodec.importCSV(contentsOf: url, callbacks: callbacks))
      } catch {
        outcome = .failure(error)
      }
      var finished: Workbook?
      if case .success(let result) = outcome, !result.cancelled, !cancel.isCancelled {
        sheet.replaceCells(result.cells)
        finished = Workbook(sheets: [sheet])
      }
      DispatchQueue.main.async {
        self?.openingFinished(generation, outcome: outcome, workbook: finished)
      }
    }
  }
}

/// Set from the main thread, read by the reader every few thousand rows.
final class OpeningCancel: @unchecked Sendable {
  private let lock = NSLock()
  private var cancelled = false

  var isCancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return cancelled
  }

  func cancel() {
    lock.lock()
    cancelled = true
    lock.unlock()
  }
}
