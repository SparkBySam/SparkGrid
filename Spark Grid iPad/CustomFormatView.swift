import SparkGridCore
import SwiftUI
import UIKit

/// Format › Custom… (Sam, Nov 24: "format needs a custom option in the dropdown"): type a number
/// format code, or start from a common one, with the selected cell shown in it. Saved as the
/// Mac's `setFormatCode` saves it, so other apps read the same format.
struct CustomFormatView: View {
  /// The code the cell has now, and its value for the preview.
  var currentCode: String
  var sample: CellValue
  var onApply: (String) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var code: String
  @FocusState private var focused: Bool

  init(currentCode: String, sample: CellValue, onApply: @escaping (String) -> Void) {
    self.currentCode = currentCode
    self.sample = sample
    self.onApply = onApply
    _code = State(initialValue: currentCode)
  }

  /// Common codes, as other spreadsheet apps list them.
  static let presets: [(name: String, code: String)] = [
    (String(localized: "Thousands, two decimals"), "#,##0.00"),
    (String(localized: "Negative in red"), "#,##0.00;[Red]-#,##0.00"),
    (String(localized: "Negative in parentheses"), "#,##0.00_);(#,##0.00)"),
    ("Dollars, no cents", "$#,##0"),
    (String(localized: "Accounting"), "_($* #,##0.00_);_($* (#,##0.00);_($* \"-\"??_);_(@_)"),
    (String(localized: "Percent, one decimal"), "0.0%"),
    (String(localized: "Thousands as K"), "#,##0,\"K\""),
    (String(localized: "Millions as M"), "#,##0.0,,\"M\""),
    (String(localized: "Leading zeros"), "00000"),
    ("Scientific", "0.00E+00"),
    (String(localized: "Fraction"), "# ?/?"),
    ("Date, 2026-11-24", "yyyy-mm-dd"),
    ("Date, Nov 24, 2026", "mmm d, yyyy"),
    (String(localized: "Day and date"), "dddd, mmmm d"),
    ("Time, 4:30 PM", "h:mm AM/PM"),
    (String(localized: "Hours over 24"), "[h]:mm:ss"),
    ("Text", "@"),
  ]

  /// Curly quotes from a keyboard or a paste, made straight, as format codes need them.
  static func straightened(_ code: String) -> String {
    code.replacingOccurrences(of: "\u{201C}", with: "\"")
      .replacingOccurrences(of: "\u{201D}", with: "\"")
      .replacingOccurrences(of: "\u{2018}", with: "'")
      .replacingOccurrences(of: "\u{2019}", with: "'")
  }

  /// The selected cell in the code being typed; a number stands in when the cell has none.
  private var preview: String {
    let trimmed = Self.straightened(code).trimmingCharacters(in: .whitespacesAndNewlines)
    switch sample {
    case .string(let text):
      return ExcelFormatCode.formattedText(text, code: trimmed) ?? text
    default:
      let number = sample.asNumber ?? 1234.5
      if trimmed.isEmpty || trimmed.caseInsensitiveCompare("General") == .orderedSame {
        return sample.asNumber == nil ? "1234.5" : sample.asString
      }
      return ExcelFormatCode.formatted(number, code: trimmed, fractionDigits: nil)
        ?? String(localized: "Not a format Spark Grid can show")
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Format code, such as #,##0.00", text: $code)
            .font(.system(.body, design: .monospaced))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focused)
            // Format codes need straight quotes; the keyboard's curly ones aren't code.
            .keyboardType(.asciiCapable)
            .background(SmartQuotesOff())
          LabeledContent("Preview") {
            Text(preview).font(.body.monospacedDigit())
          }
        } footer: {
          Text(
            "0 and # are digits, a comma separates thousands, and ; starts the format for negative numbers, then zero, then text. Empty or General goes back to General."
          )
        }
        Section("Start From") {
          ForEach(Self.presets, id: \.code) { preset in
            Button {
              code = preset.code
            } label: {
              LabeledContent {
                Text(preset.code)
                  .font(.system(.footnote, design: .monospaced))
                  .lineLimit(1)
              } label: {
                Text(preset.name)
              }
            }
            .foregroundStyle(.primary)
          }
        }
      }
      .onAppear { focused = true }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Custom Format")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Apply") {
            onApply(Self.straightened(code))
            dismiss()
          }
        }
      }
    }
  }
}

/// Turns off smart quotes and dashes on the text field it sits behind.
private struct SmartQuotesOff: UIViewRepresentable {
  func makeUIView(context: Context) -> UIView { Finder() }
  func updateUIView(_ uiView: UIView, context: Context) {}

  private final class Finder: UIView {
    override func didMoveToWindow() {
      super.didMoveToWindow()
      DispatchQueue.main.async { [weak self] in
        guard let row = self?.superview?.superview else { return }
        for field in Self.fields(in: row) {
          field.smartQuotesType = .no
          field.smartDashesType = .no
        }
      }
    }

    private static func fields(in view: UIView) -> [UITextField] {
      (view as? UITextField).map { [$0] } ?? view.subviews.flatMap(fields)
    }
  }
}
