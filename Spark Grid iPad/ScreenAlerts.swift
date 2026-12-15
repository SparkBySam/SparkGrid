import SwiftUI

/// Alerts kept out of `WorkbookScreen`'s body so it still type-checks.

/// What Add Fonts… did (Nov 25).
struct FontsAddedAlert: ViewModifier {
  /// The families just loaded; empty when none of the files were fonts.
  @Binding var families: [String]?

  func body(content: Content) -> some View {
    content.alert(
      families?.isEmpty == false ? "Fonts Added" : "Couldn't Add Fonts",
      isPresented: Binding(get: { families != nil }, set: { if !$0 { families = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(message)
    }
  }

  private var message: String {
    guard let families, !families.isEmpty else {
      return String(
        localized: "Those files aren't fonts Spark Grid can use. Try .ttf, .otf or .ttc files.")
    }
    let verb = families.count == 1 ? "is" : "are"
    return String(localized: "\(families.joined(separator: ", ")) \(verb) in the font menu now.")
  }
}

/// A titled message with OK, shown while `message` holds one.
struct MessageAlert: ViewModifier {
  var title: String
  @Binding var message: String?

  func body(content: Content) -> some View {
    content.alert(
      title, isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(message ?? "")
    }
  }
}
