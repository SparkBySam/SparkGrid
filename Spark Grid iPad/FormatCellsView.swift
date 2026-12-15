import SparkGridCore
import SwiftUI

/// Format Cells on iPad (Nov 25), as the Mac's Format › Cells: the number types on the left, the
/// selected cell shown as it would look, and only the options its type has. The choices and the
/// codes they write are the Mac's (`CellFormatDraft`); Custom keeps the iPad's preset list.
struct FormatCellsView: View {
  var format: CellFormat
  var sample: CellValue
  var raw: String
  var range: CellRange
  var onApply: (String?) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var draft: CellFormatDraft

  init(
    format: CellFormat, sample: CellValue, raw: String, range: CellRange,
    onApply: @escaping (String?) -> Void
  ) {
    self.format = format
    self.sample = sample
    self.raw = raw
    self.range = range
    self.onApply = onApply
    _draft = State(initialValue: CellFormatDraft.reading(format))
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Type", selection: $draft.category) {
            ForEach(CellFormatDraft.Category.allCases) { Text($0.title).tag($0) }
          }
          .pickerStyle(.menu)
        }
        Section {
          sampleView
        } header: {
          Text(isExample ? "Sample (example value)" : "Sample")
        }
        options
      }
      .navigationTitle("Format Cells")
      .navigationBarTitleDisplayMode(.inline)
      .navigationBarBackButtonHidden()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Apply") {
            onApply(draft.category == .custom ? straightCustom : draft.code)
            dismiss()
          }
        }
      }
    }
  }

  private var straightCustom: String? {
    var copy = draft
    copy.customCode = CustomFormatView.straightened(draft.customCode)
    return copy.code
  }

  // MARK: Sample

  private var isExample: Bool {
    if case .blank = sample { return true }
    return false
  }

  /// The cell's value, or an example that suits the type when the cell is empty, as the Mac.
  private var sampleValue: CellValue {
    guard isExample else { return sample }
    switch draft.category {
    case .date: return .number(46_327)
    case .time: return .number(0.75)
    case .percent: return .number(0.256)
    default: return .number(1234.5)
    }
  }

  private func shown(_ value: CellValue, code: String?) -> String {
    var f = format
    f.numberFormat = code.map { ExcelFormatCode.numberFormatKind(for: $0) } ?? .general
    f.formatCode = code
    f.decimalPlaces = nil
    return CellFormatRenderer.displayText(for: value, format: f, fallbackRaw: isExample ? "" : raw)
  }

  private var sampleView: some View {
    let code = draft.category == .custom ? straightCustom : draft.code
    let text = shown(sampleValue, code: code)
    var negative: String?
    if case .number(let n) = sampleValue, draft.category == .number || draft.category == .currency {
      negative = shown(.number(-abs(n)), code: code)
    }
    let red = draft.negative == .minusRed || draft.negative == .parenthesesRed
    return VStack(alignment: .leading, spacing: 4) {
      Text(text.isEmpty ? " " : text)
        .font(.title2.weight(.semibold))
        .monospacedDigit()
        .lineLimit(1)
      if let negative {
        Text(negative)
          .monospacedDigit()
          .foregroundStyle(red ? Color.red : Color.secondary)
      }
    }
  }

  // MARK: Options

  @ViewBuilder private var options: some View {
    switch draft.category {
    case .general:
      Section {
        Text("Shows the value as it was typed.").foregroundStyle(.secondary)
      }
    case .number, .currency, .percent, .scientific:
      Section {
        if draft.category == .currency {
          // € before or after the number, as the region writes it (Dec 9).
          Picker("Symbol", selection: $draft.currency.symbol) {
            ForEach(draft.currencyChoices, id: \.self) {
              Text(CellFormatDraft.currencyName($0)).tag($0)
            }
          }
          Picker("Position", selection: $draft.currency.after) {
            Text("Before the Number").tag(false)
            Text("After the Number").tag(true)
          }
        }
        Stepper(value: $draft.decimals, in: 0...10) {
          LabeledContent("Decimal Places", value: "\(draft.decimals)")
        }
        if draft.category.usesThousands {
          Toggle("Thousands Separator", isOn: $draft.thousands)
          Picker("Negative Numbers", selection: $draft.negative) {
            ForEach(CellFormatDraft.Negative.allCases) { Text($0.title).tag($0) }
          }
        }
      }
    case .date:
      Section {
        Picker("Style", selection: $draft.dateCode) {
          ForEach(CellFormatDraft.dateCodes, id: \.self) {
            Text(shown(.number(46_327), code: $0)).tag($0)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
      }
    case .time:
      Section {
        Picker("Style", selection: $draft.timeCode) {
          ForEach(CellFormatDraft.timeCodes, id: \.self) {
            Text(shown(.number(0.75), code: $0)).tag($0)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
      }
    case .custom:
      Section {
        TextField("Format code", text: $draft.customCode)
          .font(.body.monospaced())
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
      } footer: {
        Text("Sections are positive; negative; zero; text. Put words in quotes.")
      }
      Section("Common Formats") {
        ForEach(CustomFormatView.presets, id: \.code) { preset in
          Button {
            draft.customCode = preset.code
          } label: {
            LabeledContent(preset.name) { Text(shown(sampleValue, code: preset.code)) }
          }
          .foregroundStyle(.primary)
        }
      }
    }
  }
}
