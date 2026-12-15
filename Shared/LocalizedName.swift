import Foundation

extension RawRepresentable where RawValue == String {
  /// The raw value in the person's language, for choices whose raw value is their English name
  /// (a print scope, a rule type). The raw value itself stays English: it is saved in settings.
  var localizedName: String { String(localized: String.LocalizationValue(rawValue)) }
}

extension String {
  /// This English text in the person's language, for helpers that take a plain `String` label
  /// (`row("Formula cell")`). Text already translated, or not in the catalog, comes back as is.
  var localized: String { String(localized: String.LocalizationValue(self)) }
}
