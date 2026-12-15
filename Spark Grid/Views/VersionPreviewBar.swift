import AppKit
import SparkGridCore
import SwiftUI

/// The bottom bar in an earlier version's window: what differs from now, stepping through the
/// shaded cells, and putting this version back (Sam, Dec 4).
struct VersionPreviewBar: View {
  @Bindable var viewModel: SpreadsheetViewModel
  let summary: String

  private var hasChanges: Bool { !viewModel.versionPreviewCells.isEmpty }

  var body: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(Color.orange)
        .frame(width: 7, height: 7)
      Text(summary)
        .font(.system(size: 11))
        .foregroundStyle(SparkStyle.label)
        .monospacedDigit()
        .lineLimit(1)
        .truncationMode(.middle)
        .help(summary)
      if let now = viewModel.versionPreviewNowText {
        Text(now)
          .font(.system(size: 11))
          .foregroundStyle(SparkStyle.secondaryLabel)
          .lineLimit(1)
          .truncationMode(.tail)
          .frame(maxWidth: 220, alignment: .leading)
          .help(now)
      }
      Button {
        viewModel.stepVersionChange(forward: false)
      } label: {
        Image(systemName: "chevron.left")
      }
      .buttonStyle(.plain)
      .disabled(!hasChanges)
      .help("Previous change")
      .accessibilityLabel("Previous change")
      Button {
        viewModel.stepVersionChange(forward: true)
      } label: {
        Image(systemName: "chevron.right")
      }
      .buttonStyle(.plain)
      .disabled(!hasChanges)
      .help("Next change")
      .accessibilityLabel("Next change")
      Button("Restore This Version") {
        let window = NSApp.keyWindow
        if viewModel.restoreVersionPreview() {
          viewModel.closeVersionPreview()
          window?.performClose(nil)
        } else {
          // The workbook's own window was closed: say so rather than do nothing (Dec 14).
          viewModel.protectionNotice = String(
            localized: "Open the workbook this version came from, then restore it from there.")
        }
      }
      .buttonStyle(.link)
      .font(.system(size: 11))
      .help("Put this version in place of the workbook. Edit › Undo there puts it back.")
      Button {
        viewModel.closeVersionPreview()
      } label: {
        Image(systemName: "xmark.circle.fill")
          .foregroundStyle(SparkStyle.secondaryLabel)
      }
      .buttonStyle(.plain)
      .help("Stop showing what changed")
      .accessibilityLabel("Stop showing what changed")
    }
    .padding(.horizontal, 8)
  }
}
