import SparkGridCore
import SwiftUI

/// Formula Help on iPad (Nov 25), as the Mac's Insert › Formula Help: write a formula from a
/// sentence, or explain the selected cell's, with Apple Intelligence on the iPad. Nothing leaves
/// the iPad. The model, the prompts and the sheet description are the Mac's (`Shared/`).
struct FormulaHelpView: View {
  @ObservedObject var document: WorkbookDocument
  let cell: CellAddress
  var undoManager: UndoManager?

  private enum Mode: String, CaseIterable, Identifiable {
    case write = "Write a Formula"
    case explain = "Explain This Formula"
    var id: String { rawValue }
  }

  @Environment(\.dismiss) private var dismiss
  @State private var mode: Mode
  @State private var request = ""
  @State private var suggestion: FormulaHelper.Suggestion?
  @State private var explanation = ""
  @State private var working = false
  @State private var failure: String?
  private let availability = FormulaHelper.availability
  private let formula: String?

  init(document: WorkbookDocument, cell: CellAddress, undoManager: UndoManager?) {
    self.document = document
    self.cell = cell
    self.undoManager = undoManager
    let existing = document.formula(at: cell)
    formula = existing
    _mode = State(initialValue: existing == nil ? .write : .explain)
  }

  var body: some View {
    NavigationStack {
      Form {
        content
      }
      .navigationTitle("Formula Help")
      .navigationBarTitleDisplayMode(.inline)
      .navigationBarBackButtonHidden()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          if working {
            ProgressView()
          } else if availability == .available, mode == .write {
            Button(suggestion == nil ? "Write" : "Insert", action: primary)
              .disabled(primaryDisabled)
          }
        }
      }
    }
    .task(id: mode) {
      if mode == .explain, explanation.isEmpty, let formula, availability == .available {
        await explain(formula)
      }
    }
  }

  private var primaryDisabled: Bool {
    guard suggestion != nil else {
      return request.trimmingCharacters(in: .whitespaces).isEmpty
    }
    return FormulaHelper.unknownFunctions(in: suggestion?.formula ?? "") == nil
  }

  @ViewBuilder private var content: some View {
    switch availability {
    case .unsupported:
      Section {
        Text(
          "Formula help uses Apple Intelligence, which needs iPadOS 26 or later on an iPad that "
            + "supports it. Everything else in Spark Grid works without it."
        )
        .foregroundStyle(.secondary)
      }
    case .needsAppleIntelligence(let message):
      Section { Text(message).foregroundStyle(.secondary) }
    case .available:
      Section {
        Picker("Mode", selection: $mode) {
          ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
      } footer: {
        Text("For \(cell.a1) on \(document.activeSheet.name). Runs on this iPad.")
      }
      switch mode {
      case .write: writeContent
      case .explain: explainContent
      }
      if let failure {
        Section { Text(failure).foregroundStyle(.red) }
      }
    }
  }

  @ViewBuilder private var writeContent: some View {
    Section {
      TextField(
        "What should it work out? For example: total of Sales where Region is West",
        text: $request, axis: .vertical
      )
      .lineLimit(2...4)
      .onSubmit { if suggestion == nil { primary() } }
      .onChange(of: request) { suggestion = nil }
    }
    if let suggestion {
      let result = document.previewResult(of: suggestion.formula, at: cell)
      let unknown = FormulaHelper.unknownFunctions(in: suggestion.formula)
      Section {
        Text(suggestion.formula)
          .font(.body.monospaced())
          .textSelection(.enabled)
        Text("Result: " + result).font(.subheadline.weight(.medium))
        if !suggestion.explanation.isEmpty {
          Text(suggestion.explanation).foregroundStyle(.secondary)
        }
      } footer: {
        if unknown == nil {
          Text("That formula doesn't read as a formula. Try asking another way.")
        } else if let unknown, !unknown.isEmpty {
          Text(
            "Spark Grid doesn't have \(unknown.joined(separator: ", ")); the cell would show "
              + "#NAME?.")
        } else if result.hasPrefix("#") {
          Text(
            "This gives an error, so it's probably not what you asked for. Try naming the "
              + "cells, such as \u{201C}total of H12:H15\u{201D}."
          )
          .foregroundStyle(.orange)
        } else {
          Text("Insert puts it in \(cell.a1). Check the result: the model can be wrong.")
        }
      }
    }
  }

  @ViewBuilder private var explainContent: some View {
    Section {
      if let formula {
        Text(formula).font(.body.monospaced()).textSelection(.enabled)
        if explanation.isEmpty {
          Text(working ? "Reading the formula…" : "").foregroundStyle(.secondary)
        } else {
          Text(explanation).textSelection(.enabled)
        }
      } else {
        Text("\(cell.a1) has no formula. Select a cell with one to have it explained.")
          .foregroundStyle(.secondary)
      }
    }
  }

  private func primary() {
    if let suggestion {
      document.setCell(suggestion.formula, at: cell, undoManager: undoManager)
      dismiss()
      return
    }
    let text = request.trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { return }
    Task { await write(text) }
  }

  /// As on the Mac: an answer that gives an error is asked for once more, saying what went wrong.
  private func write(_ text: String) async {
    working = true
    failure = nil
    defer { working = false }
    do {
      let context = document.formulaHelpContext(at: cell)
      var written = try await FormulaHelper.write(text, cell: cell.a1, context: context)
      written = .init(formula: tidied(written.formula), explanation: tidied(written.explanation))
      let first = document.previewResult(of: written.formula, at: cell)
      if first.hasPrefix("#") {
        let retry = try await FormulaHelper.write(
          text + "\nYour last answer, \(written.formula), gave \(first). Write a simpler formula "
            + "that works, such as SUM, AVERAGE or COUNT of the cells asked for.",
          cell: cell.a1, context: context)
        let again = FormulaHelper.Suggestion(
          formula: tidied(retry.formula), explanation: tidied(retry.explanation))
        if !document.previewResult(of: again.formula, at: cell).hasPrefix("#") { written = again }
      }
      suggestion = written
    } catch {
      failure = FormulaHelper.message(for: error)
    }
  }

  /// The model's text without sheet names it doesn't need, as the Mac tidies it.
  private func tidied(_ text: String) -> String {
    let others = document.workbook.sheets.map(\.name).filter { $0 != document.activeSheet.name }
    return SheetPrefixes.keepingOnly(others, in: text)
  }

  private func explain(_ formula: String) async {
    working = true
    failure = nil
    defer { working = false }
    do {
      explanation = tidied(
        try await FormulaHelper.explain(
          formula, cell: cell.a1, context: document.formulaHelpContext(at: cell)))
    } catch {
      failure = FormulaHelper.message(for: error)
    }
  }
}

/// For `.sheet(item:)` on the cell Formula Help was opened on.
extension CellAddress: @retroactive Identifiable {
  public var id: String { a1 }
}
