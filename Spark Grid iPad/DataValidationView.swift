import SparkGridCore
import SwiftUI

/// Data › Data Validation… on iPad (Nov 25), as the Mac's: what the cells may hold (whole numbers,
/// decimals, dates, times, text length or a formula), the message while typing, and what happens
/// to an entry that breaks the rule. Lists have their own Dropdown List….
struct DataValidationView: View {
  var range: CellRange
  var onApply: (DataValidationRule.Parts?) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var parts: DataValidationRule.Parts
  private let hadRule: Bool

  init(
    range: CellRange, current: DataValidationRule.Parts?,
    onApply: @escaping (DataValidationRule.Parts?) -> Void
  ) {
    self.range = range
    self.onApply = onApply
    hadRule = current != nil
    var start = current ?? DataValidationRule.Parts()
    if start.kind == .list || start.kind == .any { start.kind = .whole }
    _parts = State(initialValue: start)
  }

  private static let kinds: [(DataValidationRule.Kind, String)] = [
    (.whole, "Whole Number"), (.decimal, String(localized: "Decimal")),
    (.date, String(localized: "Date")), (.time, String(localized: "Time")),
    (.textLength, "Text Length"), (.custom, "Formula"),
  ]

  private static let comparisons: [(DataValidationRule.Comparison, String)] = [
    (.between, String(localized: "Between")), (.notBetween, "Not Between"), (.equal, "Equal To"),
    (.notEqual, "Not Equal To"), (.greaterThan, "Greater Than"), (.lessThan, "Less Than"),
    (.greaterThanOrEqual, "At Least"), (.lessThanOrEqual, "At Most"),
  ]

  private var hint: String {
    switch parts.kind {
    case .date: String(localized: "1/1/2026 or =TODAY()")
    case .time: String(localized: "9:00")
    case .custom: String(localized: "=A1>0")
    default: String(localized: "A number or =B1")
    }
  }

  private var canApply: Bool {
    !parts.formula1.trimmingCharacters(in: .whitespaces).isEmpty
      && (parts.kind == .custom || !parts.comparison.takesTwo
        || !parts.formula2.trimmingCharacters(in: .whitespaces).isEmpty)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Allow", selection: $parts.kind) {
            ForEach(Self.kinds, id: \.0) { Text($0.1).tag($0.0) }
          }
          if parts.kind != .custom {
            Picker("Data", selection: $parts.comparison) {
              ForEach(Self.comparisons, id: \.0) { Text($0.1).tag($0.0) }
            }
          }
          TextField(
            parts.kind == .custom
              ? "Formula, \(hint)" : parts.comparison.takesTwo ? "Minimum, \(hint)" : hint,
            text: $parts.formula1
          )
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          if parts.kind != .custom, parts.comparison.takesTwo {
            TextField("Maximum", text: $parts.formula2)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
          }
          Toggle("Allow Blank Cells", isOn: $parts.allowBlank)
        } header: {
          Text("Rule")
        } footer: {
          Text("Applies to \(range.a1Label).")
        }
        Section("While Typing") {
          Toggle("Show a Message", isOn: $parts.showInput)
          if parts.showInput {
            TextField("Title (optional)", text: $parts.promptTitle)
            TextField("Message (optional)", text: $parts.prompt)
          }
        }
        Section {
          Toggle("Check Entries", isOn: $parts.showError)
          if parts.showError {
            Picker("When One Breaks It", selection: $parts.alertStyle) {
              Text("Refuse It").tag(DataValidationRule.AlertStyle.stop)
              Text("Warn").tag(DataValidationRule.AlertStyle.warning)
              Text("Inform").tag(DataValidationRule.AlertStyle.information)
            }
            TextField("Title (optional)", text: $parts.errorTitle)
            TextField("Message (optional)", text: $parts.error)
          }
        } header: {
          Text("Wrong Entries")
        } footer: {
          Text("Refuse It keeps the old value. Warn asks first. Inform enters it and says so.")
        }
        if hadRule {
          Section {
            Button("Clear Rule", role: .destructive) {
              onApply(nil)
              dismiss()
            }
          }
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Data Validation")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Apply") {
            onApply(parts)
            dismiss()
          }
          .disabled(!canApply)
        }
      }
    }
  }
}
