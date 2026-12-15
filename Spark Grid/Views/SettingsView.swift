import AppKit
import SparkGridCore
import SwiftUI

struct SettingsView: View {
  @Bindable private var settings = AppSettings.shared
  @State private var showAbout = false
  @State private var tab: SettingsTab = .general

  /// The tabs are drawn here rather than by a system tab view: its toolbar marks the selected
  /// tab in the macOS accent, so with Spark amber chosen it stayed blue.
  enum SettingsTab: CaseIterable {
    case general, shortcuts, assistants, about

    var title: String {
      switch self {
      case .general: String(localized: "General")
      case .shortcuts: String(localized: "Shortcuts")
      case .assistants: String(localized: "AI")
      case .about: String(localized: "About")
      }
    }

    var systemImage: String {
      switch self {
      case .general: "gearshape"
      case .shortcuts: "keyboard"
      case .assistants: "sparkles"
      case .about: "info.circle"
      }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      tabBar
      Rectangle().fill(SparkStyle.chromeDivider).frame(height: 1)
      switch tab {
      case .general: GeneralSettingsTab(settings: settings)
      case .shortcuts: ShortcutSettingsTab(settings: settings)
      case .assistants: AssistantSettingsTab()
      case .about: aboutTab
      }
    }
    .frame(width: 540)
    .background(SparkStyle.window)
    .background(SettingsWindowTitle(title: tab.title))
    .preferredColorScheme(settings.appearanceMode.colorScheme)
    .aboutPanel(isPresented: $showAbout)
  }

  private var tabBar: some View {
    let accent = SparkStyle.accent
    return HStack(spacing: 4) {
      ForEach(SettingsTab.allCases, id: \.self) { item in
        let selected = item == tab
        Button {
          tab = item
        } label: {
          VStack(spacing: 3) {
            Image(systemName: item.systemImage)
              .font(.system(size: 19))
              .frame(height: 22)
            Text(item.title)
              .font(.system(size: 11))
          }
          .foregroundStyle(selected ? accent : SparkStyle.secondaryLabel)
          .frame(width: 72, height: 50)
          .background(
            RoundedRectangle(cornerRadius: 7)
              .fill(selected ? SparkStyle.field : Color.clear)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 8)
    .background(SparkStyle.chrome)
  }

  private var aboutTab: some View {
    VStack(alignment: .leading, spacing: 12) {
      SparkDialogGroup {
        linkRow("About Spark Grid", systemImage: "info.circle") { showAbout = true }
        SparkDialogDivider()
        linkRow("Email support", systemImage: "envelope") { LegalLinks.openFeedback() }
        SparkDialogDivider()
        linkRow("Support page", systemImage: "questionmark.circle") { LegalLinks.openSupport() }
        SparkDialogDivider()
        linkRow(String(localized: "Terms of use and licenses"), systemImage: "doc.text") {
          LegalLinks.openTermsOfUse()
        }
        SparkDialogDivider()
        linkRow(String(localized: "Privacy policy"), systemImage: "hand.raised") {
          LegalLinks.openPrivacy()
        }
        SparkDialogDivider()
        linkRow("Spark Suite", systemImage: "square.grid.2x2") { LegalLinks.openSparkSuite() }
      }
      Spacer(minLength: 0)
    }
    .padding(20)
    .frame(height: 320, alignment: .top)
  }

  private func linkRow(_ title: String, systemImage: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: systemImage)
          .foregroundStyle(SparkStyle.secondaryLabel)
          .frame(width: 18)
        Text(title.localized)
          .font(.system(size: 13))
          .foregroundStyle(SparkStyle.label)
        Spacer()
        Image(systemName: "chevron.right")
          .font(.system(size: 10, weight: .semibold))
          .foregroundStyle(SparkStyle.secondaryLabel)
      }
      .padding(.horizontal, 12)
      .frame(minHeight: 36)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

// MARK: - AI assistants

/// How to connect an AI assistant on this Mac (Claude, Cursor and others) through the MCP helper
/// inside the app. The helper drives Spark Grid with AppleScript; nothing goes over the network.
private struct AssistantSettingsTab: View {
  @State private var copied: String?
  @Bindable private var settings = AppSettings.shared

  private static var helperPath: String {
    Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/spark-grid-mcp").path
  }

  /// A complete config file, so someone with no config yet can paste it as is. Someone who
  /// already has one adds the "spark-grid" entry to its mcpServers (Sam, Nov 20).
  private static var desktopConfig: String {
    let path = helperPath.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
    return """
      {
        "mcpServers": {
          "spark-grid": {
            "command": "\(path)"
          }
        }
      }

      """
  }

  private static var claudeCodeLine: String {
    "claude mcp add spark-grid \"\(helperPath)\""
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      SparkDialogSection(title: "Apple Intelligence")
      SparkDialogGroup {
        SparkDialogRow(label: "Use Apple Intelligence") {
          HStack(spacing: 8) {
            Text(appleIntelligenceStatus)
              .font(.system(size: 11))
              .foregroundStyle(SparkStyle.secondaryLabel)
            Toggle("", isOn: $settings.usesAppleIntelligence)
              .toggleStyle(.switch)
              .controlSize(.small)
              .labelsHidden()
              .tint(SparkStyle.accent)
          }
        }
      }
      Text(
        "Formula Help (Insert › Formula Help) and chart suggestions (Insert › Chart, Describe it) use the model built into your Mac. Your cells and questions stay on this Mac and are never sent anywhere. Off: both leave the menus."
      )
      .font(.system(size: 11))
      .foregroundStyle(SparkStyle.secondaryLabel)
      .fixedSize(horizontal: false, vertical: true)

      SparkDialogSection(title: "Assistants")
      Text(
        "AI assistants on this Mac can read and change your open workbooks: list sheets, read values and formulas, write cells, add sheets, save and export. Everything stays on this Mac. One Undo takes back each change an assistant makes."
      )
      .font(.system(size: 12))
      .foregroundStyle(SparkStyle.label)
      .fixedSize(horizontal: false, vertical: true)

      SparkDialogSection(title: "Connect")
      SparkDialogGroup {
        copyRow(
          "Claude Desktop, Cursor and others", detail: String(localized: "Whole config file"),
          text: Self.desktopConfig)
        SparkDialogDivider()
        copyRow(
          "Claude Code", detail: String(localized: "Terminal command"), text: Self.claudeCodeLine)
        SparkDialogDivider()
        copyRow(
          "Helper path", detail: String(localized: "For any other assistant"), text: Self.helperPath
        )
      }
      Text(
        "The config file can be pasted as is into an assistant with no MCP servers yet. If it already has some, add the spark-grid entry inside its mcpServers. The first time an assistant uses Spark Grid, macOS asks whether it may. To change that later, open System Settings › Privacy & Security › Automation."
      )
      .font(.system(size: 11))
      .foregroundStyle(SparkStyle.secondaryLabel)
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(20)
    .frame(height: 520, alignment: .top)
  }

  private var appleIntelligenceStatus: String {
    switch FormulaHelper.availability {
    case .available: return String(localized: "Ready on this Mac")
    case .needsAppleIntelligence: return String(localized: "Turn on in System Settings")
    case .unsupported: return String(localized: "Not on this Mac")
    }
  }

  private func copyRow(_ title: LocalizedStringKey, detail: String, text: String) -> some View {
    SparkDialogRow(label: title) {
      HStack(spacing: 8) {
        Text(copied == text ? String(localized: "Copied") : detail)
          .font(.system(size: 11))
          .foregroundStyle(SparkStyle.secondaryLabel)
        Button("Copy") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(text, forType: .string)
          copied = text
        }
        .controlSize(.small)
      }
    }
  }
}

// MARK: - General

private struct GeneralSettingsTab: View {
  @Bindable var settings: AppSettings
  @State private var contentHeight: CGFloat = 600

  /// The tallest the tab grows: the screen's height less the title bar, the tab bar and a
  /// margin.
  private static var maxHeight: CGFloat {
    let screen = NSScreen.main?.visibleFrame.height ?? 800
    return max(320, screen - 105)
  }

  var body: some View {
    // As tall as its rows when the screen has room; otherwise it scrolls, with the scroll bar
    // showing. At a fixed 600 points the last rows were cut off and nothing said the tab
    // scrolls (Sam, Dec 3; a customer, Dec 11).
    ScrollView {
      content
        .padding(20)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
    }
    .scrollIndicators(contentHeight > Self.maxHeight ? .visible : .automatic)
    .modifier(MoreBelowHint(contentHeight: contentHeight, visibleHeight: Self.maxHeight))
    .frame(height: min(contentHeight, Self.maxHeight), alignment: .top)
    .onChange(of: numberStyle) { saveNumberSettings() }
    .onChange(of: currencySymbol) { old, new in
      // A newly chosen symbol starts on the side its region writes it: € after, £ before.
      if old.isEmpty || !new.isEmpty {
        currencyAfter = RegionalNumbers.usualSide(of: new, else: currencyAfter)
      }
      saveNumberSettings()
    }
    .onChange(of: currencyAfter) { saveNumberSettings() }
  }

  @State private var numberStyle = RegionalNumbers.style
  @State private var currencySymbol =
    RegionalNumbers.currencyFollowsRegion ? "" : RegionalNumbers.currency.symbol
  @State private var currencyAfter = RegionalNumbers.currency.after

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

  private var content: some View {
    VStack(alignment: .leading, spacing: 12) {
      SparkDialogSection(title: "Appearance")
      SparkDialogGroup {
        SparkDialogRow(label: "Color scheme") {
          SparkSegmentedPicker(
            selection: $settings.appearanceMode,
            options: AppearanceMode.allCases.map { ($0, $0.title) }, equalWidths: true)
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Accent color") {
          SparkSegmentedPicker(
            selection: $settings.useSystemAccent,
            options: [(false, String(localized: "Spark amber")), (true, "macOS accent")])
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Readable text on filled cells") {
          SparkInfoButton(
            title: "Readable text on filled cells",
            text:
              "On: text with no color of its own turns light or dark so it can be read on the cell's fill, in dark mode and on conditional formatting colors, and blue text, such as the Input style's, is shown lighter or darker until it reads. Off: text keeps its own color, as other spreadsheet apps show it, so it can be hard to read on some fills. Only the screen changes; your files don't."
          )
          toggle($settings.readableTextOnFills)
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Names under toolbar buttons") {
          toggle($settings.showToolbarLabels)
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Start screen when Spark Grid opens") {
          toggle($settings.showStartScreen)
        }
      }

      SparkDialogSection(title: "Typing")
      SparkDialogGroup {
        SparkDialogRow(label: "Suggest entries from the column") {
          SparkInfoButton(
            title: "Suggestions while typing",
            text:
              "Typing the start of text already in the column offers the rest, such as West after We. Return or Tab takes it; keep typing to ignore it, or press Delete to remove it, and nothing more is offered in that cell. Only text from the filled cells above and below is offered, and only when one entry matches."
          )
          toggle($settings.typingSuggestions)
        }
      }

      SparkDialogSection(title: "Numbers")
      SparkDialogGroup {
        SparkDialogRow(label: "Decimal and thousands marks") {
          SparkInfoButton(
            title: "Decimal and thousands marks",
            text:
              "Region: numbers show and are typed the way your Mac's region writes them, such as 1 234,56 in France. 1,234.56: the same on every Mac. Formulas and files always use 1,234.56, so a file opens the same anywhere."
          )
          SparkSegmentedPicker(
            selection: $numberStyle,
            options: [
              (.region, "Region (\(RegionalNumbers.example(RegionalNumbers.regionMarks)))"),
              (.standard, "1,234.56"),
            ])
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Currency button") {
          Picker("Currency", selection: $currencySymbol) {
            Text(
              "Region (\(RegionalNumbers.example(CurrencyChoice.regionDefault(RegionalNumbers.personalLocale))))"
            )
            .tag("")
            Divider()
            ForEach(CurrencyChoice.common, id: \.symbol) {
              Text("\($0.symbol)  \($0.name)").tag($0.symbol)
            }
          }
          .labelsHidden()
          .fixedSize()
        }
        if !currencySymbol.isEmpty {
          SparkDialogDivider()
          SparkDialogRow(label: "Symbol goes") {
            SparkSegmentedPicker(
              selection: $currencyAfter,
              options: [(false, "Before the number"), (true, "After the number")])
          }
        }
      }

      SparkDialogSection(title: "Scrolling")
      SparkDialogGroup {
        SparkDialogRow(label: "Scroll bars") {
          SparkSegmentedPicker(
            selection: $settings.scrollBarVisibility,
            options: ScrollBarVisibility.allCases.map { ($0, $0.title) }, equalWidths: true)
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Bar length") {
          SparkInfoButton(
            title: "Bar length",
            text:
              "Rows in use: the scroll bars cover the rows and columns with something in them and a little more, so a short sheet has a big thumb. Whole grid: they cover every row and column, as far as the sheet goes."
          )
          SparkSegmentedPicker(
            selection: $settings.scrollBarLength,
            options: ScrollBarLength.allCases.map { ($0, $0.title) }, equalWidths: true)
        }
        SparkDialogDivider()
        // Spark Grid scrolls the way System Settings › Trackpad and Mouse say; this turns it
        // around for the grid only.
        SparkDialogRow(label: "Reverse scroll direction") {
          toggle($settings.invertScrollDirection)
        }
      }

      SparkDialogSection(title: "Saving")
      SparkDialogGroup {
        SparkDialogRow(label: "Save changes automatically") {
          toggle($settings.autosaveEnabled)
        }
        SparkDialogDivider()
        SparkDialogRow(label: "How often") {
          Picker("How often", selection: $settings.autosaveIntervalSeconds) {
            ForEach(AppSettings.autosaveIntervalOptions, id: \.self) { seconds in
              Text(AppSettings.label(forInterval: seconds)).tag(seconds)
            }
          }
          .labelsHidden()
          .fixedSize()
          .disabled(!settings.autosaveEnabled)
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Keep earlier versions") {
          SparkInfoButton(
            title: "Earlier versions",
            text:
              "Each save keeps the version before it, and autosave keeps one every ten minutes. File › Browse Versions opens or restores them. Turn it off to save space with very large files."
          )
          toggle($settings.keepVersions)
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Warn about formulas it can't calculate") {
          SparkInfoButton(
            title: "Formulas Spark Grid can't calculate",
            text:
              "When a file uses a function Spark Grid doesn't have, a note says which when it opens. Those cells keep the results saved in the file, and saving keeps their formulas for the app that made it."
          )
          toggle($settings.warnsAboutUncalculatedFormulas)
        }
      }
      Text(
        "Only files that have been saved once are saved automatically. A new workbook waits for Save. Earlier versions show in File › Browse Versions; turn them off to save space with very large files. A file with functions Spark Grid doesn't have opens with a note saying which."
      )
      .font(.system(size: 11))
      .foregroundStyle(SparkStyle.secondaryLabel)
      .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func toggle(_ binding: Binding<Bool>) -> some View {
    Toggle("", isOn: binding)
      .toggleStyle(.switch)
      .controlSize(.small)
      .labelsHidden()
      .tint(SparkStyle.accent)
  }

}

// MARK: - Shortcuts

/// A shortcut another action already has, waiting for the person to choose.
/// When the General tab scrolls: flashes the scroll bar as it opens, and fades its bottom edge
/// while rows are hidden below, since a trackpad Mac hides scroll bars until you scroll.
private struct MoreBelowHint: ViewModifier {
  let contentHeight: CGFloat
  let visibleHeight: CGFloat
  @State private var atBottom = false

  func body(content: Content) -> some View {
    if #available(macOS 15.0, *) {
      content
        .scrollIndicatorsFlash(onAppear: true)
        .onScrollGeometryChange(for: Bool.self) { geometry in
          geometry.contentOffset.y + geometry.containerSize.height
            >= geometry.contentSize.height - 4
        } action: { _, isAtBottom in
          atBottom = isAtBottom
        }
        .overlay(alignment: .bottom) {
          if contentHeight > visibleHeight, !atBottom {
            LinearGradient(
              colors: [SparkStyle.window.opacity(0), SparkStyle.window],
              startPoint: .top, endPoint: .bottom
            )
            .frame(height: 36)
            .allowsHitTesting(false)
          }
        }
    } else {
      content
    }
  }
}

private struct ShortcutConflict: Equatable {
  var action: HotkeyAction
  var shortcut: StoredShortcut
  var other: HotkeyAction
}

private struct ShortcutNotice: Equatable {
  var action: HotkeyAction
  var text: String
}

private struct ShortcutSettingsTab: View {
  @Bindable var settings: AppSettings
  @State private var search = ""
  @State private var recording: HotkeyAction?
  @State private var monitor: Any?
  @State private var conflict: ShortcutConflict?
  @State private var notice: ShortcutNotice?

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        TextField("Search shortcuts", text: $search)
          .textFieldStyle(.roundedBorder)
          .frame(width: 220)
        Spacer()
        Button("Reset All") {
          stopRecording()
          conflict = nil
          notice = nil
          settings.resetShortcutsToDefaults()
        }
        .controlSize(.small)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(HotkeyAction.Group.allCases) { group in
            let actions = visible(in: group)
            if !actions.isEmpty {
              SparkDialogSection(title: "\(group.localizedName)")
              SparkDialogGroup {
                ForEach(Array(actions.enumerated()), id: \.element) { index, action in
                  if index > 0 { SparkDialogDivider() }
                  row(action)
                }
              }
            }
          }
          if HotkeyAction.Group.allCases.allSatisfy({ visible(in: $0).isEmpty }) {
            Text("No shortcut matches \u{201C}\(search)\u{201D}.")
              .foregroundStyle(SparkStyle.secondaryLabel)
          }
        }
      }
      Text(
        "Click a shortcut, then press the new keys. Esc cancels. Arrows, Return, Tab and Delete move and edit as usual and aren't listed."
      )
      .font(.system(size: 11))
      .foregroundStyle(SparkStyle.secondaryLabel)
    }
    .padding(20)
    .frame(height: 460, alignment: .top)
    .onDisappear { stopRecording() }
  }

  private func visible(in group: HotkeyAction.Group) -> [HotkeyAction] {
    let query = search.trimmingCharacters(in: .whitespaces).lowercased()
    return HotkeyAction.allCases.filter { action in
      guard action.group == group else { return false }
      guard !query.isEmpty else { return true }
      return action.displayName.lowercased().contains(query)
        || action.detail.lowercased().contains(query)
        || settings.shortcut(for: action).displayString.lowercased().contains(query)
    }
  }

  private func row(_ action: HotkeyAction) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 1) {
          Text(action.displayName)
            .font(.system(size: 13))
            .foregroundStyle(SparkStyle.label)
          if !action.detail.isEmpty {
            Text(action.detail)
              .font(.system(size: 11))
              .foregroundStyle(SparkStyle.secondaryLabel)
          }
        }
        Spacer(minLength: 8)
        // On every row, so each shortcut can go back on its own; greyed out while it is the
        // default (Sam, Nov 20).
        let changed = settings.shortcut(for: action) != settings.defaultShortcut(for: action)
        Button {
          settings.resetShortcut(for: action)
          notice = nil
          conflict = nil
        } label: {
          Image(systemName: "arrow.uturn.backward")
            .foregroundStyle(changed ? SparkStyle.accent : SparkStyle.secondaryLabel.opacity(0.4))
        }
        .buttonStyle(.borderless)
        .disabled(!changed)
        .help(
          changed
            ? "Reset to \(settings.defaultShortcut(for: action).displayString)"
            : "Already the default")
        keyButton(action)
      }
      if let conflict, conflict.action == action {
        HStack(spacing: 8) {
          Text("\(conflict.shortcut.displayString) is used by \(conflict.other.displayName).")
            .font(.system(size: 11))
          Spacer()
          Button("Use Here") { swap(conflict) }
            .controlSize(.small)
            .help("\(conflict.other.displayName) gets this action's old shortcut")
          Button("Cancel") { self.conflict = nil }
            .controlSize(.small)
        }
        .foregroundStyle(SparkStyle.label)
      }
      if let notice, notice.action == action {
        Text(notice.text)
          .font(.system(size: 11))
          .foregroundStyle(.orange)
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
  }

  private func keyButton(_ action: HotkeyAction) -> some View {
    let isRecording = recording == action
    return Button {
      if isRecording { stopRecording() } else { beginRecording(action) }
    } label: {
      Text(
        isRecording
          ? String(localized: "Type shortcut…") : settings.shortcut(for: action).displayString
      )
      .font(.system(size: 12, weight: .medium, design: isRecording ? .default : .rounded))
      .foregroundStyle(isRecording ? SparkStyle.accent : SparkStyle.label)
      .frame(minWidth: 96)
      .padding(.vertical, 4)
      .padding(.horizontal, 8)
      .background(
        RoundedRectangle(cornerRadius: 6)
          .fill(isRecording ? SparkStyle.accent.opacity(0.14) : SparkStyle.chrome)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 6)
          .stroke(isRecording ? SparkStyle.accent : SparkStyle.separator, lineWidth: 1)
      )
    }
    .buttonStyle(.plain)
    .help("Click, then press the new shortcut")
  }

  private func beginRecording(_ action: HotkeyAction) {
    stopRecording()
    conflict = nil
    notice = nil
    recording = action
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      if event.keyCode == 53 {
        stopRecording()
      } else {
        record(event, for: action)
      }
      return nil
    }
  }

  private func record(_ event: NSEvent, for action: HotkeyAction) {
    let needed: NSEvent.ModifierFlags = [.command, .option, .control]
    guard let shortcut = StoredShortcut.from(event: event),
      shortcut.isFunctionKey
        || !NSEvent.ModifierFlags(rawValue: shortcut.modifiers).intersection(needed).isEmpty
    else {
      notice = ShortcutNotice(
        action: action,
        text: String(
          localized: "Include ⌘, ⌥ or ⌃ (or use a function key) so the keys don't type into a cell."
        ))
      return
    }
    stopRecording()
    if let reserved = AppSettings.reservedShortcuts[shortcut] {
      notice = ShortcutNotice(
        action: action,
        text: String(localized: "\(shortcut.displayString) is \(reserved) and can't be changed."))
      return
    }
    if let other = settings.action(using: shortcut, except: action) {
      conflict = ShortcutConflict(action: action, shortcut: shortcut, other: other)
      return
    }
    settings.setShortcut(shortcut, for: action)
  }

  /// Gives the shortcut to the action and its old one to the action that had it.
  private func swap(_ pending: ShortcutConflict) {
    let previous = settings.shortcut(for: pending.action)
    settings.setShortcut(pending.shortcut, for: pending.action)
    settings.setShortcut(previous, for: pending.other)
    notice = ShortcutNotice(
      action: pending.action,
      text: String(localized: "\(pending.other.displayName) now uses \(previous.displayString)."))
    conflict = nil
  }

  private func stopRecording() {
    if let monitor {
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }
    recording = nil
  }
}

#Preview {
  SettingsView()
}

/// The Settings window shows the open tab's name, as the system tab view did.
private struct SettingsWindowTitle: NSViewRepresentable {
  let title: String

  func makeNSView(context: Context) -> NSView { KeepsWindowOnScreen() }

  func updateNSView(_ view: NSView, context: Context) {
    DispatchQueue.main.async { view.window?.title = title }
  }
}

/// Moves the Settings window up when switching tabs makes it taller than the room below it.
/// It grows downward from where it opened, and the General tab's last rows ended up below the
/// bottom of the screen (a customer, Dec 11).
private final class KeepsWindowOnScreen: NSView {
  private var observer: NSObjectProtocol?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    guard let window else { return }
    observer = NotificationCenter.default.addObserver(
      forName: NSWindow.didResizeNotification, object: window, queue: .main
    ) { [weak window] _ in
      MainActor.assumeIsolated {
        guard let window, let area = (window.screen ?? NSScreen.main)?.visibleFrame else {
          return
        }
        var frame = window.frame
        guard frame.minY < area.minY else { return }
        frame.origin.y = min(area.minY, area.maxY - frame.height)
        window.setFrameOrigin(frame.origin)
      }
    }
  }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }
}
