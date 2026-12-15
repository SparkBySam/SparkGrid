import SparkGridCore
import SwiftUI

struct AutosaveStatusView: View {
  @Bindable var store: SpreadsheetDocumentStore
  @Bindable private var settings = AppSettings.shared
  @State private var showSettings = false

  var body: some View {
    Button {
      showSettings.toggle()
    } label: {
      statusIcon
    }
    .buttonStyle(.plain)
    .help(helpText)
    .popover(isPresented: $showSettings, arrowEdge: .bottom) {
      // The app's own look, as Settings › General › Saving, not system controls (Sam, Nov 20).
      VStack(alignment: .leading, spacing: 10) {
        Text("Autosave")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(SparkStyle.label)
        SparkDialogGroup {
          SparkDialogRow(label: "Save automatically") {
            Toggle("", isOn: $settings.autosaveEnabled)
              .labelsHidden()
              .toggleStyle(.switch)
              .controlSize(.small)
              .tint(SparkStyle.accent)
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
        }
        Text(helpText)
          .font(.system(size: 11))
          .foregroundStyle(SparkStyle.secondaryLabel)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(14)
      .frame(width: 300)
      .background(SparkStyle.window)
    }
  }

  @ViewBuilder
  private var statusIcon: some View {
    Group {
      if !settings.autosaveEnabled {
        Image(systemName: "icloud.slash")
          .foregroundStyle(.secondary)
      } else if store.isAutosaving || store.isCalculatingForSave {
        ProgressView()
          .controlSize(.small)
          .scaleEffect(0.75)
      } else if !store.hasOpenFile {
        Image(systemName: "icloud")
          .foregroundStyle(.tertiary)
      } else if store.isDirty {
        Image(systemName: "icloud.and.arrow.up")
          .foregroundStyle(.secondary)
          .symbolEffect(.pulse, options: .repeating)
      } else {
        Image(systemName: "checkmark.icloud")
          .foregroundStyle(.secondary)
      }
    }
    .frame(width: 20, height: 20)
  }

  private var helpText: String {
    if store.isCalculatingForSave {
      return String(localized: "Saving — working out every formula's result to keep in the file")
    }
    if !settings.autosaveEnabled {
      return String(localized: "Autosave is off — click for settings")
    }
    if store.isAutosaving {
      return String(localized: "Autosaving…")
    }
    if !store.hasOpenFile {
      return String(localized: "Save this document to enable autosave")
    }
    if store.isDirty {
      return
        String(
          localized:
            "Unsaved changes — autosaves \(AppSettings.label(forInterval: settings.autosaveIntervalSeconds).lowercased())"
        )
    }
    return
      String(
        localized:
          "All changes saved — autosaves \(AppSettings.label(forInterval: settings.autosaveIntervalSeconds).lowercased())"
      )
  }
}

/// The toolbar's history button: opens the versions the Mac has kept of this workbook.
struct VersionHistoryButton: View {
  @Bindable var store: SpreadsheetDocumentStore

  var body: some View {
    Button {
      VersionsSheet.present(for: store)
    } label: {
      Image(systemName: "clock.arrow.circlepath")
        .foregroundStyle(store.hasOpenFile ? .secondary : .tertiary)
        .frame(width: 20, height: 20)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!store.hasOpenFile)
    .help(
      store.hasOpenFile
        ? "Earlier versions of this workbook" : "Save this workbook to keep earlier versions"
    )
    .accessibilityLabel("Version history")
    .padding(.leading, 6)
    // Clear room before the autosave cloud, so the two don't read as one control (Sam, Dec 4).
    .padding(.trailing, 12)
  }
}

#Preview {
  AutosaveStatusView(store: SpreadsheetDocumentStore())
    .padding()
}
