import SparkGridCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Spark Grid's own start screen on iPad, as the Mac's (Sam, Nov 24: iPadOS's launch screen allows
/// two buttons, takes no other taps and leaves space empty). The logo and name with Settings, New
/// and Open, the Mac's templates, and recent files.
struct StartScreen: View {
  var onOpen: (URL) -> Void

  @ObservedObject private var library = WorkbookLibrary.shared
  @State private var showingSettings = false
  @State private var showingHelp = false
  @State private var intro: iPadLaunchIntro.Screen?
  /// Read so the screen redraws in a new accent at once.
  @AppStorage(iPadSettings.accentKey) private var accentChoice = iPadSettings.Accent.amber
  @State private var importing = false
  @State private var renaming: WorkbookLibrary.Item?
  @State private var renameText = ""
  @State private var problem: String?
  @State private var deleting: WorkbookLibrary.Item?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 34) {
        header
        actions
        templates
        recent
      }
      .padding(.horizontal, 40)
      .padding(.vertical, 28)
      .frame(maxWidth: 1100, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .background(Color(uiColor: .systemBackground))
    .onAppear {
      library.refresh()
      if intro == nil, let due = Self.dueIntro { intro = due }
    }
    .sheet(isPresented: $showingSettings) { SettingsView() }
    .sheet(isPresented: $showingHelp) { iPadHelpView() }
    .sheet(item: $intro) { screen in
      LaunchIntroView(screen: screen) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showingHelp = true }
      }
    }
    .alert(
      "Rename",
      isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    ) {
      TextField("Name", text: $renameText)
      Button("Cancel", role: .cancel) {}
      Button("Rename") {
        if let item = renaming, !library.rename(item, to: renameText) {
          problem = String(
            localized: "There's already a file named \(renameText), or the name is empty.")
        }
      }
    }
    .confirmationDialog(
      "Delete \(deleting?.name ?? "")?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      titleVisibility: .visible
    ) {
      Button("Delete", role: .destructive) {
        if let item = deleting {
          do { try library.delete(item) } catch { problem = error.localizedDescription }
        }
      }
    } message: {
      Text("It goes to Recently Deleted in Files, where it can be put back for 30 days.")
    }
    .alert(
      "Couldn't Do That",
      isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(problem ?? "")
    }
  }

  // MARK: - Header

  private var header: some View {
    HStack(alignment: .center, spacing: 16) {
      Image("TitleLogo")
        .resizable()
        .frame(width: 56, height: 56)
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text("Spark Grid").font(.system(size: 40, weight: .bold))
        Text("Start a workbook, pick a template, or open one you worked on.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      Spacer()
      Button {
        showingHelp = true
      } label: {
        Image(systemName: "questionmark")
          .font(.title2)
          .frame(width: 48, height: 48)
          .background(Color(uiColor: .secondarySystemBackground), in: Circle())
      }
      .foregroundStyle(.primary)
      .accessibilityLabel("Help")
      Button {
        showingSettings = true
      } label: {
        Image(systemName: "gearshape")
          .font(.title2)
          .frame(width: 48, height: 48)
          .background(Color(uiColor: .secondarySystemBackground), in: Circle())
      }
      .foregroundStyle(.primary)
      .accessibilityLabel("Settings")
      .keyboardShortcut(",", modifiers: .command)
    }
  }

  private var actions: some View {
    HStack(spacing: 12) {
      Button {
        create(named: String(localized: "Untitled"), Workbook())
      } label: {
        Label("New Spreadsheet", systemImage: "plus")
          .font(.headline)
          .padding(.horizontal, 22)
          .padding(.vertical, 12)
          .foregroundStyle(.white)
          .background(SparkColors.amberOnLight, in: Capsule())
      }
      .keyboardShortcut("n", modifiers: .command)
      Button {
        importing = true
      } label: {
        Label("Open…", systemImage: "folder")
          .font(.headline)
          .padding(.horizontal, 22)
          .padding(.vertical, 12)
          .foregroundStyle(.primary)
          .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
      }
      .keyboardShortcut("o", modifiers: .command)
      // On the button itself: beside the screen's sheets and alerts it never appeared.
      .fileImporter(
        isPresented: $importing, allowedContentTypes: WorkbookDocument.readableContentTypes
      ) { result in
        if case .success(let url) = result { onOpen(url) }
      }
    }
  }

  // MARK: - Templates

  private var templates: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Templates").font(.title3.weight(.semibold))
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 14) {
          ForEach(WorkbookTemplate.allCases) { template in
            Button {
              create(named: template.name, template.makeWorkbook())
            } label: {
              TemplateCard(template: template)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.vertical, 4)
      }
    }
  }

  // MARK: - Recent

  private var recent: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Recent").font(.title3.weight(.semibold))
      if library.items.isEmpty {
        Text("Workbooks you make or open show here.")
          .foregroundStyle(.secondary)
          .padding(.vertical, 20)
      } else {
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 18)],
          alignment: .leading, spacing: 22
        ) {
          ForEach(library.items) { item in
            Button {
              onOpen(item.url)
            } label: {
              FileCard(item: item)
            }
            .buttonStyle(.plain)
            .contextMenu {
              Button("Open", systemImage: "arrow.up.forward.app") { onOpen(item.url) }
              if item.isLocal {
                Button("Rename…", systemImage: "pencil") {
                  renameText = item.name
                  renaming = item
                }
              }
              Button("Duplicate", systemImage: "plus.square.on.square") {
                do { _ = try library.duplicate(item.url) } catch {
                  problem = error.localizedDescription
                }
              }
              ShareLink(item: item.url) {
                Label("Share…", systemImage: "square.and.arrow.up")
              }
              Divider()
              if item.isLocal {
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = item }
              } else {
                Button("Remove from Recent", systemImage: "minus.circle") {
                  library.forget(item.url)
                }
              }
            }
          }
        }
      }
    }
  }

  /// Asked once per launch, by the first window's start screen.
  @MainActor private static let dueIntro = iPadLaunchIntro.screenForThisLaunch()

  private func create(named name: String, _ workbook: Workbook) {
    do {
      onOpen(try library.newFile(named: name, workbook: workbook))
    } catch {
      problem = error.localizedDescription
    }
  }
}

/// A template: a little sheet in its color, its name and kind.
private struct TemplateCard: View {
  var template: WorkbookTemplate

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ThumbnailView(source: .template(template))
        .frame(width: 220, height: 130)
      Text(template.name).font(.subheadline.weight(.semibold))
      Text(template.category.localizedName).font(.caption).foregroundStyle(.secondary)
    }
    .frame(width: 220, alignment: .leading)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityHint(template.summary)
  }
}

/// A recent file: its kind, name and when it was changed.
private struct FileCard: View {
  var item: WorkbookLibrary.Item

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ZStack(alignment: .bottomTrailing) {
        ThumbnailView(source: .file(item.url, item.modified))
          .frame(height: 118)
        Text(item.kind)
          .font(.caption2.weight(.bold))
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(.regularMaterial, in: Capsule())
          .padding(6)
      }
      Text(item.name).font(.subheadline.weight(.medium)).lineLimit(1)
      Text(item.modified, format: .dateTime.month().day().hour().minute())
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .contentShape(Rectangle())
  }
}
