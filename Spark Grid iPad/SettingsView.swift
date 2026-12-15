import SparkGridCore
import SwiftUI
import UIKit

/// The iPad's settings, as the Mac's Settings window has them where they make sense on iPad
/// (Sam, Nov 24: "I don't recall seeing a place to change app settings on the iPad version").
/// The keys are the Mac's, so the two read alike.
enum iPadSettings {
  static let appearanceKey = "appearanceMode"
  static let warnsUncalculatedKey = "warnsUncalculatedFormulas"
  /// The Mac's key: names under the toolbar's buttons.
  static let toolbarLabelsKey = "showToolbarLabels"
  static let accentKey = "accentColor"

  /// Spark amber, or one of macOS's accent colors.
  enum Accent: String, CaseIterable, Identifiable {
    case amber, blue, purple, pink, red, orange, green, graphite
    var id: String { rawValue }
    var title: String {
      switch self {
      case .amber: String(localized: "Spark Amber")
      case .graphite: String(localized: "Graphite")
      default: String(localized: String.LocalizationValue(rawValue.capitalized))
      }
    }
    var color: UIColor {
      switch self {
      case .amber: UIColor(red: 0xE0 / 255, green: 0xA2 / 255, blue: 0x4A / 255, alpha: 1)
      case .blue: .systemBlue
      case .purple: .systemPurple
      case .pink: .systemPink
      case .red: .systemRed
      case .orange: .systemOrange
      case .green: .systemGreen
      case .graphite: .systemGray
      }
    }
    /// Darker where the color is too light for text on white.
    var onLight: UIColor {
      switch self {
      case .amber: UIColor(red: 0xB8 / 255, green: 0x78 / 255, blue: 0x1F / 255, alpha: 1)
      case .orange: UIColor(red: 0.86, green: 0.45, blue: 0.0, alpha: 1)
      case .graphite: .darkGray
      default: color
      }
    }
  }

  static var accent: Accent {
    UserDefaults.standard.string(forKey: accentKey).flatMap(Accent.init(rawValue:)) ?? .amber
  }

  /// System, Light or Dark, as on the Mac.
  enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
      switch self {
      case .system: String(localized: "System")
      case .light: String(localized: "Light")
      case .dark: String(localized: "Dark")
      }
    }
    var style: UIUserInterfaceStyle {
      switch self {
      case .system: .unspecified
      case .light: .light
      case .dark: .dark
      }
    }
  }

  static var appearance: Appearance {
    UserDefaults.standard.string(forKey: appearanceKey).flatMap(Appearance.init(rawValue:))
      ?? .system
  }

  /// On by default, as on the Mac.
  static var warnsAboutUncalculatedFormulas: Bool {
    get { UserDefaults.standard.object(forKey: warnsUncalculatedKey) as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: warnsUncalculatedKey) }
  }

  /// Puts the chosen appearance on every window, the file browser's included.
  @MainActor static func applyAppearance() {
    let style = appearance.style
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
      for window in scene.windows { window.overrideUserInterfaceStyle = style }
    }
  }
}

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @AppStorage(iPadSettings.appearanceKey) private var appearance = iPadSettings.Appearance.system
  @AppStorage(SparkTheme.readableTextDefaultsKey) private var readableTextOnFills = true
  @AppStorage(iPadSettings.warnsUncalculatedKey) private var warnsUncalculated = true
  @AppStorage(iPadSettings.toolbarLabelsKey) private var toolbarLabels = false
  @AppStorage(iPadSettings.accentKey) private var accent = iPadSettings.Accent.amber
  @AppStorage(WorkbookVersions.keepKey) private var keepVersions = true
  @AppStorage(TypingSuggestion.settingKey) private var typingSuggestions = true
  @State private var numberStyle = RegionalNumbers.style
  @State private var currencySymbol =
    RegionalNumbers.currencyFollowsRegion ? "" : RegionalNumbers.currency.symbol
  @State private var currencyAfter = RegionalNumbers.currency.after

  /// A round chip of `color`; menus draw pictures, not SwiftUI shapes.
  static func swatch(_ color: UIColor) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { _ in
      color.setFill()
      UIBezierPath(ovalIn: CGRect(x: 1, y: 1, width: 14, height: 14)).fill()
    }.withRenderingMode(.alwaysOriginal)
  }

  private var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(short) (\(build))"
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Appearance", selection: $appearance) {
            ForEach(iPadSettings.Appearance.allCases) { Text($0.title).tag($0) }
          }
          .pickerStyle(.segmented)
          // As the Mac's Accent color row; iPadOS has no accent of its own to follow.
          Picker("Accent Color", selection: $accent) {
            ForEach(iPadSettings.Accent.allCases) { choice in
              Label {
                Text(choice.title)
              } icon: {
                Image(uiImage: Self.swatch(choice.color))
              }
              .tag(choice)
            }
          }
          Toggle("Readable Text on Filled Cells", isOn: $readableTextOnFills)
          Toggle("Names Under Format Bar Buttons", isOn: $toolbarLabels)
        } header: {
          Text("Appearance")
        } footer: {
          Text(
            "Readable text: text with no color of its own turns light or dark so it can be read on the cell's fill, in dark mode and on conditional formatting colors. Off, text keeps its own color, as other spreadsheet apps show it. Only the screen changes; your files don't. Names under the buttons say what each one in the format bar does, as on the Mac."
          )
        }

        Section {
          Toggle("Suggest Entries from the Column", isOn: $typingSuggestions)
        } header: {
          Text("Typing")
        } footer: {
          Text(
            "Typing the start of text already in the column offers the rest, such as West after We. Return takes it; keep typing to ignore it, or delete it. Only text from the filled cells above and below is offered, and only when one entry matches."
          )
        }

        Section {
          Picker("Decimal and Thousands Marks", selection: $numberStyle) {
            Text("Region (\(RegionalNumbers.example(RegionalNumbers.regionMarks)))")
              .tag(RegionalNumbers.Style.region)
            Text("1,234.56").tag(RegionalNumbers.Style.standard)
          }
          Picker("Currency Button", selection: $currencySymbol) {
            Text(
              "Region (\(RegionalNumbers.example(CurrencyChoice.regionDefault(RegionalNumbers.personalLocale))))"
            ).tag("")
            ForEach(CurrencyChoice.common, id: \.symbol) {
              Text("\($0.symbol)  \($0.name)").tag($0.symbol)
            }
          }
          if !currencySymbol.isEmpty {
            Picker("Symbol Goes", selection: $currencyAfter) {
              Text("Before the Number").tag(false)
              Text("After the Number").tag(true)
            }
          }
        } header: {
          Text("Numbers")
        } footer: {
          Text(
            "Region shows and reads numbers the way your iPad's region writes them, such as 1 234,56 in France. Formulas and files always use 1,234.56, so a file opens the same anywhere."
          )
        }

        Section {
          Toggle("Warn About Formulas It Can't Calculate", isOn: $warnsUncalculated)
          Toggle("Keep Earlier Versions", isOn: $keepVersions)
        } header: {
          Text("Files")
        } footer: {
          Text(
            "When a file uses a function Spark Grid doesn't have, a note says which when it opens. Those cells keep the results saved in the file, and saving keeps their formulas for the app that made it. Earlier versions: the workbook as it was opened, one every ten minutes while you work and one when you close it, up to 50, for the title menu's Browse Versions. They stay on this iPad."
          )
        }

        Section {
          NavigationLink {
            iPadHelpView().navigationBarHidden(true)
          } label: {
            Label("Spark Grid Help", systemImage: "questionmark.circle")
          }
        }
        Section("About") {
          LabeledContent("Version", value: version)
          Link("Help and Support", destination: URL(string: "https://sparkgridapp.com/support/")!)
          Link("Privacy Policy", destination: URL(string: "https://sparkgridapp.com/privacy/")!)
        }
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
    .tint(SparkColors.amberOnLight)
    .onChange(of: appearance) { _, _ in iPadSettings.applyAppearance() }
    .onChange(of: accent) { _, _ in
      // The grid draws the selection in the accent; this redraws it.
      NotificationCenter.default.post(name: SparkTheme.didChangeNotification, object: nil)
    }
    .onChange(of: numberStyle) { _, _ in saveNumberSettings() }
    .onChange(of: currencySymbol) { _, new in
      // A newly chosen symbol starts on the side its region writes it: € after, £ before.
      if !new.isEmpty { currencyAfter = RegionalNumbers.usualSide(of: new, else: currencyAfter) }
      saveNumberSettings()
    }
    .onChange(of: currencyAfter) { _, _ in saveNumberSettings() }
    .onChange(of: readableTextOnFills) { _, on in
      SparkTheme.readableTextOnFills = on
      NotificationCenter.default.post(name: SparkTheme.didChangeNotification, object: nil)
    }
  }

  /// Saves the Numbers choices and redraws open sheets with them.
  private func saveNumberSettings() {
    RegionalNumbers.style = numberStyle
    if currencySymbol.isEmpty {
      RegionalNumbers.currencyFollowsRegion = true
    } else {
      RegionalNumbers.currency = CurrencyChoice(symbol: currencySymbol, after: currencyAfter)
    }
    NotificationCenter.default.post(name: SparkTheme.didChangeNotification, object: nil)
  }
}
