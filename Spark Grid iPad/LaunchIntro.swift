import SparkGridCore
import SwiftUI

/// Welcome the first time Spark Grid opens on iPad, and What's New the first time a later iPad
/// version with notes opens (Nov 25, as the Mac's `LaunchIntro`). Each shows once; Help shows the
/// welcome again. The Mac's notes aren't used: they describe the Mac's changes, and this is the
/// iPad's first version.
enum iPadLaunchIntro {
  enum Screen: String, Identifiable {
    case welcome, whatsNew
    var id: String { rawValue }
  }

  struct Item: Identifiable {
    var symbol: String
    var title: String
    var detail: String
    var id: String { title }
  }

  private static let lastVersionKey = "iPadLaunchIntro.lastVersion"

  static var currentVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
  }

  /// What each later iPad version brings, by "major.minor". Empty until there is a second one.
  static func notes(for version: String) -> [Item]? {
    let major = version.split(separator: ".").prefix(2).joined(separator: ".")
    let all: [String: [Item]] = [:]
    return all[major]
  }

  /// The screen due at this launch, or nil. Records this version so it isn't shown again.
  static func screenForThisLaunch(defaults: UserDefaults = .standard) -> Screen? {
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
      return nil
    }
    let version = currentVersion
    defer { defaults.set(version, forKey: lastVersionKey) }
    guard let last = defaults.string(forKey: lastVersionKey) else { return .welcome }
    guard last != version, notes(for: version) != nil else { return nil }
    return .whatsNew
  }

  /// What the welcome shows: only what the iPad version does.
  static let welcomeItems: [Item] = [
    Item(
      symbol: "doc.on.doc", title: String(localized: "Opens what you have"),
      detail: String(
        localized:
          ".xlsx, .csv, Numbers and .ods files open as they are, and the same files open on your Mac."
      )),
    Item(
      symbol: "function", title: String(localized: "\(FormulaFunctions.all.count) functions"),
      detail: String(localized: "Formulas work as you expect, with suggestions as you type.")),
    Item(
      symbol: "hand.tap", title: String(localized: "Made for touch"),
      detail: String(
        localized: "Tap to select, drag the dot to fill, long-press for Cut, Copy, Paste and more.")
    ),
    Item(
      symbol: "chart.bar", title: String(localized: "Charts, tables and pictures"),
      detail: String(localized: "Select data and choose Insert › Chart, Table or Picture.")),
    Item(
      symbol: "lock", title: String(localized: "Private by design"),
      detail: String(localized: "No account, no ads, no tracking. Your files stay on your iPad.")),
    Item(
      symbol: "questionmark.circle", title: String(localized: "Help when you need it"),
      detail: String(localized: "The ? on the start screen explains every part, and works offline.")
    ),
  ]
}

/// The welcome, or What's New, as a sheet over the start screen.
struct LaunchIntroView: View {
  var screen: iPadLaunchIntro.Screen
  /// Shows Open Help; nil inside Help itself.
  var onHelp: (() -> Void)?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  private var items: [iPadLaunchIntro.Item] {
    screen == .welcome
      ? iPadLaunchIntro.welcomeItems
      : iPadLaunchIntro.notes(for: iPadLaunchIntro.currentVersion) ?? []
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 22) {
        Image("TitleLogo")
          .resizable()
          .frame(width: 84, height: 84)
          .accessibilityHidden(true)
        VStack(spacing: 6) {
          Text(
            screen == .welcome
              ? "Welcome to Spark Grid"
              : "What's New in Spark Grid \(iPadLaunchIntro.currentVersion)"
          )
          .font(.title.weight(.semibold))
          .multilineTextAlignment(.center)
          Text(
            screen == .welcome
              ? "A fast spreadsheet for your iPad. Here's what it can do." : "Thanks for updating."
          )
          .foregroundStyle(.secondary)
        }
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 240), spacing: 20, alignment: .topLeading)],
          alignment: .leading, spacing: 20
        ) {
          ForEach(items) { item in
            HStack(alignment: .top, spacing: 12) {
              Image(systemName: item.symbol)
                .font(.title3)
                .foregroundStyle(SparkColors.amberOnLight)
                .frame(width: 30)
                .accessibilityHidden(true)
              VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.headline)
                Text(item.detail)
                  .font(.subheadline)
                  .foregroundStyle(.secondary)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
          }
        }
        HStack {
          if screen == .welcome, let onHelp {
            Button("Open Help") {
              dismiss()
              onHelp()
            }
          }
          if screen != .welcome {
            Button("Rate Spark Grid", systemImage: "star") { openURL(RatingPrompt.reviewURL) }
          }
          Spacer()
          Button(screen == .welcome ? "Get Started" : "Continue") { dismiss() }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
      }
      .padding(32)
    }
  }
}
