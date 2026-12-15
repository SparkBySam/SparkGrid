import SparkGridCore
import SwiftUI

/// Format › Conditional Formatting on iPad (Nov 24), as the Mac's: the rules on the selection,
/// each removable, and Add Rule with the Mac's kinds: compare a value, text, blanks, duplicates,
/// a formula, color scales, data bars and icon sets. Rules from files keep working as before.
struct ConditionalFormatView: View {
  var range: CellRange
  var rules: [ConditionalFormatRule]
  var onChange: (_ rules: [ConditionalFormatRule], _ actionName: String) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var adding = false

  private var here: [ConditionalFormatRule] {
    rules.filter { Self.intersects($0.range, range) }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          if here.isEmpty {
            Text("No rules on \(range.a1Label) yet.").foregroundStyle(.secondary)
          }
          ForEach(here) { rule in
            HStack(spacing: 12) {
              RulePreview(rule: rule)
              VStack(alignment: .leading, spacing: 2) {
                Text(rule.predicate.title)
                Text(rule.range.a1Label).font(.caption).foregroundStyle(.secondary)
              }
            }
            .swipeActions {
              Button("Delete", role: .destructive) { remove(rule) }
            }
            .contextMenu {
              Button("Delete Rule", systemImage: "trash", role: .destructive) { remove(rule) }
            }
          }
        } header: {
          Text("Rules on \(range.a1Label)")
        } footer: {
          if !here.isEmpty { Text("Swipe a rule to delete it. Rules higher up win.") }
        }
        Section {
          NavigationLink("Add Rule…") {
            RuleEditor(range: range) { rule in
              onChange(rules + [rule], "Add Conditional Format")
              dismiss()
            }
          }
          if !here.isEmpty {
            Button("Clear Rules from Selection", role: .destructive) {
              onChange(
                rules.filter { !Self.intersects($0.range, range) }, "Clear Conditional Formats")
              dismiss()
            }
          }
        }
      }
      .navigationTitle("Conditional Formatting")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
  }

  private func remove(_ rule: ConditionalFormatRule) {
    onChange(rules.filter { $0.id != rule.id }, "Remove Conditional Format")
  }

  static func intersects(_ a: CellRange, _ b: CellRange) -> Bool {
    let x = a.normalized
    let y = b.normalized
    return x.minRow <= y.maxRow && y.minRow <= x.maxRow && x.minCol <= y.maxCol
      && y.minCol <= x.maxCol
  }
}

/// A swatch of how a rule paints cells.
private struct RulePreview: View {
  var rule: ConditionalFormatRule

  var body: some View {
    let fill = rule.style.fillColor.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
    let text = rule.style.textColor.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
    ZStack {
      switch rule.predicate {
      case .colorScale(let stops):
        LinearGradient(
          colors: stops.map {
            Color(red: $0.color.red, green: $0.color.green, blue: $0.color.blue)
          },
          startPoint: .leading, endPoint: .trailing)
      case .dataBar(let bar):
        HStack(spacing: 0) {
          Color(red: bar.color.red, green: bar.color.green, blue: bar.color.blue)
            .frame(width: 22)
          Color.clear
        }
      case .iconSet:
        Image(systemName: "circle.fill").foregroundStyle(.green)
      default:
        (fill ?? Color.clear)
        Text("Aa").font(.caption.weight(rule.style.bold == true ? .bold : .regular))
          .foregroundStyle(text ?? .primary)
      }
    }
    .frame(width: 40, height: 26)
    .clipShape(RoundedRectangle(cornerRadius: 5))
    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.primary.opacity(0.15)))
  }
}

/// Add Rule: what to look for, and how to show it.
private struct RuleEditor: View {
  var range: CellRange
  var onAdd: (ConditionalFormatRule) -> Void

  enum Kind: String, CaseIterable, Identifiable {
    case greaterThan = "Greater Than"
    case lessThan = "Less Than"
    case between = "Between"
    case equal = "Equal To"
    case textContains = "Text Contains"
    case blanks = "Blank"
    case nonBlanks = "Not Blank"
    case duplicates = "Duplicate Values"
    case unique = "Unique Values"
    case formula = "Formula Is True"
    case colorScale = "Color Scale"
    case dataBar = "Data Bar"
    case iconSet = "Icon Set"
    var id: String { rawValue }

    var needsFirst: Bool {
      [.greaterThan, .lessThan, .between, .equal, .textContains, .formula].contains(self)
    }
    var paintsCells: Bool { ![.colorScale, .dataBar, .iconSet].contains(self) }
  }

  enum Look: String, CaseIterable, Identifiable {
    case red = "Light Red Fill"
    case yellow = "Yellow Fill"
    case green = "Green Fill"
    case blue = "Blue Fill"
    case orange = "Orange Fill"
    case purple = "Purple Fill"
    case gray = "Gray Fill"
    case redText = "Red Text"
    case boldText = "Bold"
    var id: String { rawValue }
    var style: ConditionalFormatStyle {
      switch self {
      case .red: .redFill
      case .yellow: .yellowFill
      case .green: .greenFill
      case .blue: .blueFill
      case .orange: .orangeFill
      case .purple: .purpleFill
      case .gray: .grayFill
      case .redText:
        ConditionalFormatStyle(textColor: CodableColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1))
      case .boldText: ConditionalFormatStyle(bold: true)
      }
    }
  }

  enum Scale: String, CaseIterable, Identifiable {
    case greenYellowRed = "Green – Yellow – Red"
    case redYellowGreen = "Red – Yellow – Green"
    case whiteGreen = "White – Green"
    case whiteBlue = "White – Blue"
    var id: String { rawValue }
    var stops: [ColorScaleStop] {
      let green = CodableColor(red: 0.39, green: 0.75, blue: 0.48, alpha: 1)
      let yellow = CodableColor(red: 1, green: 0.92, blue: 0.52, alpha: 1)
      let red = CodableColor(red: 0.97, green: 0.41, blue: 0.42, alpha: 1)
      let white = CodableColor(red: 1, green: 1, blue: 1, alpha: 1)
      let blue = CodableColor(red: 0.35, green: 0.54, blue: 0.78, alpha: 1)
      switch self {
      case .greenYellowRed:
        return [
          .init(type: .min, value: nil, color: green),
          .init(type: .percentile, value: 50, color: yellow),
          .init(type: .max, value: nil, color: red),
        ]
      case .redYellowGreen:
        return [
          .init(type: .min, value: nil, color: red),
          .init(type: .percentile, value: 50, color: yellow),
          .init(type: .max, value: nil, color: green),
        ]
      case .whiteGreen:
        return [
          .init(type: .min, value: nil, color: white), .init(type: .max, value: nil, color: green),
        ]
      case .whiteBlue:
        return [
          .init(type: .min, value: nil, color: white), .init(type: .max, value: nil, color: blue),
        ]
      }
    }
  }

  @State private var kind = Kind.greaterThan
  @State private var first = ""
  @State private var second = ""
  @State private var look = Look.red
  @State private var scale = Scale.greenYellowRed
  @State private var barGreen = false
  @State private var icons = IconSetStyle.threeTrafficLights

  private var predicate: ConditionalFormatPredicate? {
    let a = Double(first.trimmingCharacters(in: .whitespaces))
    let b = Double(second.trimmingCharacters(in: .whitespaces))
    switch kind {
    case .greaterThan: return a.map { .greaterThan($0) }
    case .lessThan: return a.map { .lessThan($0) }
    case .equal: return a.map { .equal($0) }
    case .between:
      guard let a, let b else { return nil }
      return .between(min(a, b), max(a, b))
    case .textContains:
      return first.isEmpty ? nil : .textContains(first)
    case .blanks: return .blanks
    case .nonBlanks: return .nonBlanks
    case .duplicates: return .duplicateValues
    case .unique: return .uniqueValues
    case .formula:
      var text = first.trimmingCharacters(in: .whitespaces)
      if text.hasPrefix("=") { text.removeFirst() }
      return text.isEmpty ? nil : .formula(text)
    case .colorScale: return .colorScale(scale.stops)
    case .dataBar: return .dataBar(barGreen ? .green : .blue)
    case .iconSet: return .iconSet(icons)
    }
  }

  var body: some View {
    Form {
      Section("Format Cells When") {
        Picker("Rule", selection: $kind) {
          ForEach(Kind.allCases) { Text($0.localizedName).tag($0) }
        }
        if kind.needsFirst {
          TextField(
            kind == .textContains ? "Text" : kind == .formula ? "=A1>100" : "Value",
            text: $first
          )
          .keyboardType(
            kind == .textContains || kind == .formula ? .default : .numbersAndPunctuation
          )
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        }
        if kind == .between {
          TextField("And", text: $second).keyboardType(.numbersAndPunctuation)
        }
      }
      Section("Show As") {
        switch kind {
        case .colorScale:
          Picker("Colors", selection: $scale) {
            ForEach(Scale.allCases) { Text($0.localizedName).tag($0) }
          }
        case .dataBar:
          Picker("Bar", selection: $barGreen) {
            Text("Blue").tag(false)
            Text("Green").tag(true)
          }
          .pickerStyle(.segmented)
        case .iconSet:
          Picker("Icons", selection: $icons) {
            ForEach(IconSetStyle.allCases, id: \.self) { Text($0.title).tag($0) }
          }
        default:
          Picker("Look", selection: $look) {
            ForEach(Look.allCases) { Text($0.localizedName).tag($0) }
          }
        }
      }
      Section {
        Text(
          kind == .formula
            ? "Write the formula for the top left cell of \(range.a1Label); it moves with each cell."
            : "Applies to \(range.a1Label)."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }
    }
    .navigationTitle("Add Rule")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Add") {
          guard let predicate else { return }
          onAdd(
            ConditionalFormatRule(
              range: range, predicate: predicate,
              style: kind.paintsCells ? look.style : ConditionalFormatStyle()))
        }
        .disabled(predicate == nil)
      }
    }
  }
}
