import SparkGridCore
import SwiftUI

/// Goal Seek on iPad, as the Mac's: a formula cell, the number it should reach, and the cell to
/// change. Find shows the answer (six decimals at most); Keep writes it, one Undo step.
struct GoalSeekView: View {
  @ObservedObject var document: WorkbookDocument
  /// The document's undo manager, from the screen: a sheet's own environment has a different one,
  /// so Keep couldn't be undone (Nov 23).
  var undoManager: UndoManager?
  var onKeep: (CellAddress) -> Void

  @Environment(\.dismiss) private var dismiss
  @State var setCell: String
  @State private var goal = ""
  @State private var changingCell = ""
  @State private var outcome: GoalSeek.Outcome?
  @State private var message: String?
  @State private var working = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          LabeledContent("Formula cell") { field("B8", text: $setCell) }
          LabeledContent("Should equal") {
            field("500", text: $goal).keyboardType(.numbersAndPunctuation)
          }
          LabeledContent("By changing") { field("B5", text: $changingCell) }
        } footer: {
          Text("Spark Grid tries values in the cell to change until the formula gives the number.")
        }
        if working {
          Section { ProgressView("Finding…") }
        } else if let outcome {
          Section {
            Text(summary(outcome))
              .foregroundStyle(outcome.found ? Color.primary : Color.orange)
          }
        }
        if let message {
          Section { Text(message).foregroundStyle(.red) }
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Goal Seek")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(outcome == nil ? "Find" : "Keep") { primary() }
            .disabled(working || (outcome == nil && !canFind))
        }
      }
      .onChange(of: setCell) { _, _ in outcome = nil }
      .onChange(of: goal) { _, _ in outcome = nil }
      .onChange(of: changingCell) { _, _ in outcome = nil }
    }
  }

  private func field(_ prompt: String, text: Binding<String>) -> some View {
    TextField(prompt, text: text)
      .multilineTextAlignment(.trailing)
      .textInputAutocapitalization(.characters)
      .autocorrectionDisabled()
      .onSubmit { if !working, outcome != nil || canFind { primary() } }
  }

  private var canFind: Bool {
    Double(goal.trimmingCharacters(in: .whitespaces)) != nil
      && !setCell.trimmingCharacters(in: .whitespaces).isEmpty
      && !changingCell.trimmingCharacters(in: .whitespaces).isEmpty
  }

  private func summary(_ outcome: GoalSeek.Outcome) -> String {
    let input = Self.shown(outcome.input)
    let result = Self.shown(outcome.result)
    let cell = changingCell.uppercased()
    return outcome.found
      ? String(localized: "Found it: \(cell) = \(input) gives \(result)")
      : String(localized: "No exact answer. The closest: \(cell) = \(input) gives \(result)")
  }

  /// Six decimals at most here; Keep writes the full answer, as on the Mac.
  private static func shown(_ x: Double) -> String {
    let rounded = abs(x) < 1e9 ? (x * 1e6).rounded() / 1e6 : x
    return CellValue.number(rounded).displayString
  }

  private func primary() {
    guard !working else { return }
    if let outcome {
      if let place = document.keepGoalSeek(
        outcome.input, at: changingCell, undoManager: undoManager)
      {
        onKeep(place)
      }
      dismiss()
      return
    }
    message = nil
    guard let value = Double(goal.trimmingCharacters(in: .whitespaces)) else { return }
    working = true
    Task { @MainActor in
      // Let "Finding…" show before the search, which works over its own copy of the workbook.
      try? await Task.sleep(for: .milliseconds(30))
      switch document.goalSeek(setCell: setCell, goal: value, changingCell: changingCell) {
      case .success(let found): outcome = found
      case .failure(let problem): message = problem.text
      }
      working = false
    }
  }
}
