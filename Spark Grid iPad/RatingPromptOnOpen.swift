import StoreKit
import SwiftUI

/// The system's rating prompt on iPad (1.8), by the Mac's rules (`RatingPrompt`): each workbook
/// opened with something in it counts, and once Spark Grid has been used on a few days the
/// system is asked, at most once per version and a few seconds after the file is on screen.
/// The system decides whether it shows.
struct RatingPromptOnOpen: ViewModifier {
  var hasContent: Bool
  @Environment(\.requestReview) private var requestReview

  func body(content: Content) -> some View {
    content.task {
      guard hasContent else { return }
      RatingPrompt.recordOpen()
      let version = RatingPrompt.currentVersion
      guard RatingPrompt.shouldAsk(version: version) else { return }
      RatingPrompt.markAsked(version: version)
      try? await Task.sleep(for: .seconds(3))
      requestReview()
    }
  }
}
