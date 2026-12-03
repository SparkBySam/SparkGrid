import SparkGridCore
import SwiftUI

/// Insert › Sparklines on iPad (Nov 25), as the Mac's dialog: the kind, the data, where they go,
/// a color, markers and high/low points.
struct SparklinesView: View {
  @ObservedObject var document: WorkbookDocument
  var undoManager: UndoManager?

  @Environment(\.dismiss) private var dismiss
  @State private var kind: SparklineGroup.Kind = .line
  @State private var dataText: String
  @State private var locationText: String
  @State private var color = Color(
    uiColor: SparklinesView.uiColor(SparklineGroup.defaultColor))
  @State private var showsMarkers = false
  @State private var showsHighLow = false
  @State private var message: String?

  init(document: WorkbookDocument, selection: CellRange, undoManager: UndoManager?) {
    self.document = document
    self.undoManager = undoManager
    let suggestion = document.sparklineSuggestion(for: selection)
    _dataText = State(initialValue: suggestion.data.a1Label)
    _locationText = State(initialValue: suggestion.locations.a1Label)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Type", selection: $kind) {
            ForEach(SparklineGroup.Kind.allCases) { Text($0.title).tag($0) }
          }
          .pickerStyle(.segmented)
        } footer: {
          Text(
            "Line follows the numbers' rise and fall. Column shows each number as a bar, "
              + "negatives below the line. Win/Loss shows only whether each number is above or "
              + "below zero.")
        }
        Section {
          LabeledContent("Data") { field("B2:M5", text: $dataText) }
          LabeledContent("Put In") { field("N2:N5", text: $locationText) }
        } footer: {
          Text(
            "One sparkline for each row or column of the data. Data on another sheet: "
              + "'Sheet 2'!B2:M5.")
        }
        Section {
          ColorPicker("Color", selection: $color, supportsOpacity: false)
          if kind == .line { Toggle("Markers", isOn: $showsMarkers) }
          Toggle("High and Low Points", isOn: $showsHighLow)
        }
        if let message {
          Text(message).foregroundStyle(.red)
        }
      }
      .navigationTitle("Insert Sparklines")
      .navigationBarTitleDisplayMode(.inline)
      .navigationBarBackButtonHidden()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Insert", action: insert)
            .disabled(Self.parse(dataText) == nil || locationRange == nil)
        }
      }
    }
  }

  private func field(_ prompt: String, text: Binding<String>) -> some View {
    TextField(prompt, text: text)
      .multilineTextAlignment(.trailing)
      .font(.body.monospaced())
      .textInputAutocapitalization(.characters)
      .autocorrectionDisabled()
  }

  private var locationRange: CellRange? {
    guard let place = Self.parse(locationText), place.sheet == nil else { return nil }
    return place.range
  }

  /// `B2:M5`, `B2`, or `'Sheet 2'!B2:M5`, as on the Mac.
  static func parse(_ text: String) -> (sheet: String?, range: CellRange)? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    if let (start, end) = A1Reference.parseFormulaRange(trimmed) {
      return (start.sheet ?? end.sheet, CellRange(start: start.address, end: end.address))
    }
    if let ref = A1Reference.parseFormulaRef(trimmed) {
      return (ref.sheet, CellRange(start: ref.address, end: ref.address))
    }
    return nil
  }

  private func insert() {
    guard let data = Self.parse(dataText), let locations = locationRange else { return }
    if let problem = document.insertSparklines(
      kind: kind, data: data.range, dataSheet: data.sheet, locations: locations,
      colorHex: Self.hex(UIColor(color)), showsMarkers: kind == .line && showsMarkers,
      showsHighLow: showsHighLow, undoManager: undoManager)
    {
      message = problem
    } else {
      dismiss()
    }
  }

  static func uiColor(_ hex: String) -> UIColor {
    let value = UInt32(hex, radix: 16) ?? 0x376092
    return UIColor(
      red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
      blue: CGFloat(value & 0xFF) / 255, alpha: 1)
  }

  static func hex(_ color: UIColor) -> String {
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else {
      return SparklineGroup.defaultColor
    }
    func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    return String(format: "%02X%02X%02X", byte(r), byte(g), byte(b))
  }
}
