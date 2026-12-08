import AppKit
import Foundation
import SparkGridCore

/// Measures how long the main thread is blocked while a file opens and while the selection
/// moves afterwards, in the real app with its real windows (Release counts).
///
/// Launch with `SPARK_GRID_STALL_PROBE=1` and a file to open, for example
/// `open -g -n --env SPARK_GRID_STALL_PROBE=1 --env SPARK_GRID_STALL_LOG=stall.txt
/// -a "Spark Grid.app" big.csv`. A background thread asks the main thread to answer every
/// 10 ms; the time an answer takes is how long the main thread was busy. When the file is in,
/// the probe moves the selection ten times, writes the report and quits.
@MainActor
enum StallProbe {
  private static var phase = "loading"
  private static let started = CFAbsoluteTimeGetCurrent()

  static func startIfRequested() {
    let env = ProcessInfo.processInfo.environment
    guard env["SPARK_GRID_STALL_PROBE"] == "1" else { return }
    // The sandbox lets the app write only inside its container, so the report goes to its
    // temporary folder (~/Library/Containers/<bundle id>/Data/tmp/) under the given name.
    let logPath = FileManager.default.temporaryDirectory
      .appendingPathComponent(env["SPARK_GRID_STALL_LOG"] ?? "spark-grid-stall.txt").path
    let recorder = StallRecorder()
    let thread = Thread {
      while true {
        let asked = CFAbsoluteTimeGetCurrent()
        let answered = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
          let phase = MainActor.assumeIsolated { StallProbe.phase }
          recorder.add(
            phase: phase, at: asked - StallProbe.started,
            seconds: CFAbsoluteTimeGetCurrent() - asked)
          answered.signal()
        }
        answered.wait()
        usleep(10_000)
      }
    }
    thread.start()
    print("stall probe started")
    fflush(stdout)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      waitForOpen(recorder: recorder, logPath: logPath, sawOpening: false)
    }
  }

  private static func waitForOpen(recorder: StallRecorder, logPath: String, sawOpening: Bool) {
    let store = WorkbookWindows.shared.frontStore
    let opening = store?.isOpening == true || store?.isLoadingRemainder == true
    let cells = store?.document.workbook.activeSheet.cells.count ?? 0
    let elapsed = CFAbsoluteTimeGetCurrent() - started
    if let store, !opening, cells > 0 || elapsed > 120 {
      recorder.note(String(format: "open done %.2f s after launch, %d cells", elapsed, cells))
      recorder.note("truncated note shown \(store.openingNotice != nil)")
      phase = "settle"
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        moveSelection(store: store, step: 0, recorder: recorder, logPath: logPath)
      }
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      waitForOpen(recorder: recorder, logPath: logPath, sawOpening: sawOpening || opening)
    }
  }

  private static func moveSelection(
    store: SpreadsheetDocumentStore, step: Int, recorder: StallRecorder, logPath: String
  ) {
    guard step < 10 else {
      phase = "done"
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        let report = recorder.report()
        try? Data(report.utf8).write(to: URL(fileURLWithPath: logPath))
        print(report)
        fflush(stdout)
        exit(0)
      }
      return
    }
    phase = "select"
    let viewModel = store.attachedViewModel()
    viewModel.select(CellAddress(row: 3 + step * 7, col: step % 6))
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
      moveSelection(store: store, step: step + 1, recorder: recorder, logPath: logPath)
    }
  }
}

/// Main-thread answer times, by phase. Written from the main thread, read at the end.
private final class StallRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var samples: [(phase: String, at: Double, seconds: Double)] = []
  private var notes: [String] = []

  func add(phase: String, at: Double, seconds: Double) {
    lock.lock()
    samples.append((phase, at, seconds))
    lock.unlock()
  }

  func note(_ text: String) {
    lock.lock()
    notes.append(text)
    lock.unlock()
  }

  func report() -> String {
    lock.lock()
    defer { lock.unlock() }
    var lines = notes
    for phase in ["loading", "settle", "select"] {
      let mine = samples.filter { $0.phase == phase }
      let worst = mine.map(\.seconds).max() ?? 0
      let over = mine.filter { $0.seconds > 0.1 }
      lines.append(
        String(
          format: "%@: %d answers, worst %.3f s, %d over 0.1 s, %.2f s blocked over 0.1 s",
          phase, mine.count, worst, over.count, over.reduce(0) { $0 + $1.seconds }))
      for stall in over.prefix(12) {
        lines.append(String(format: "  at %.2f s: %.3f s", stall.at, stall.seconds))
      }
    }
    return lines.joined(separator: "\n") + "\n"
  }
}
