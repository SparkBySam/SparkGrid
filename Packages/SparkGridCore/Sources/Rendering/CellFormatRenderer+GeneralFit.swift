import Foundation
import GridCore
import Model
import NumberFormat

#if canImport(AppKit)
  import AppKit
#else
  import UIKit
#endif

/// General numbers drawn as other spreadsheet apps draw them (1.8, Nov 25): rounded to fit the
/// column, then scientific, then `#` (`GeneralNumberDisplay`). The grids and printing call this
/// with the text they were about to draw; anything else comes back unchanged.
extension CellFormatRenderer {
  /// `textWidth` is the width of the rectangle given to `drawText`, which keeps 4 points clear
  /// on each side. `format` carries the font size as drawn (zoom included).
  public static func fittedGeneralNumber(
    _ displayText: String, value: CellValue, format: CellFormat, textWidth: CGFloat
  ) -> String {
    guard case .number(let number) = value, format.numberFormat == .general,
      format.formatCode == nil, displayText == value.displayString,
      format.textRotation == 0, !format.isStackedVertically
    else { return displayText }
    let available = textWidth - 8
    guard available > 0 else { return displayText }
    let font = GeneralFitFont(
      size: format.fontSize ?? defaultFontSize, family: format.fontFamily, bold: format.bold,
      italic: format.italic)
    // Most numbers plainly fit: no character is wider than the widest one, so no measuring.
    let widest = widestNumberCharacter(font, format: format)
    let unsigned = displayText.hasPrefix("-") ? displayText.count - 1 : displayText.count
    if unsigned <= GeneralNumberDisplay.maxCharacters, !displayText.contains("e"),
      CGFloat(displayText.count) * widest <= available
    {
      return displayText
    }
    let key = GeneralFitKey(
      text: displayText, width: Int((available * 2).rounded(.down)), font: font)
    if let cached = generalFitCache.value(for: key) { return cached }
    let fitted = GeneralNumberDisplay.text(for: number) { candidate in
      CGFloat(candidate.count) * widest <= available
        || overflowWidth(for: candidate, format: format) <= available + 0.5
    }
    generalFitCache.store(fitted, for: key)
    return fitted
  }

  private struct GeneralFitFont: Hashable {
    var size: CGFloat
    var family: String?
    var bold: Bool
    var italic: Bool
  }

  private struct GeneralFitKey: Hashable {
    var text: String
    var width: Int
    var font: GeneralFitFont
  }

  /// The widest character a General number can show, per font.
  private static func widestNumberCharacter(_ font: GeneralFitFont, format: CellFormat) -> CGFloat {
    if let known = widestCharacterCache.value(for: font) { return known }
    let widest = "0123456789.-+E#".map { overflowWidth(for: String($0), format: format) }.max() ?? 0
    // A little extra for kerning and rounding, so the shortcut never says a text fits that
    // the measured width would not.
    let padded = widest * 1.02 + 0.1
    widestCharacterCache.store(padded, for: font)
    return padded
  }

  private final class WidestCharacterCache: @unchecked Sendable {
    private var entries: [GeneralFitFont: CGFloat] = [:]
    private let lock = NSLock()

    func value(for font: GeneralFitFont) -> CGFloat? {
      lock.lock()
      defer { lock.unlock() }
      return entries[font]
    }

    func store(_ width: CGFloat, for font: GeneralFitFont) {
      lock.lock()
      defer { lock.unlock() }
      entries[font] = width
    }
  }

  private static let widestCharacterCache = WidestCharacterCache()

  /// Texts already fitted; tiles are drawn off the main thread too, hence the lock.
  private final class GeneralFitCache: @unchecked Sendable {
    private var entries: [GeneralFitKey: String] = [:]
    private let lock = NSLock()

    func value(for key: GeneralFitKey) -> String? {
      lock.lock()
      defer { lock.unlock() }
      return entries[key]
    }

    func store(_ text: String, for key: GeneralFitKey) {
      lock.lock()
      defer { lock.unlock() }
      if entries.count > 20_000 { entries.removeAll(keepingCapacity: true) }
      entries[key] = text
    }
  }

  private static let generalFitCache = GeneralFitCache()
}
