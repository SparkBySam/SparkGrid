import Foundation

/// Excel's built-in cell styles, to apply in one click (1.8, Sam's "more visual themes"). Fonts,
/// sizes and fills were read from Excel 16.115's own styles; borders follow Excel's built-in
/// definitions in its current Office theme (accent 1 #156082). A style sets the look (bold,
/// italic, underline, strikethrough, size, text color, fill and borders) and leaves the number
/// format, alignment, font family, wrapping and protection alone. It is saved as plain
/// formatting, so other apps show the same look; the style's name isn't kept.
public nonisolated enum CellStyle: String, CaseIterable, Identifiable, Sendable {
  case normal, good, bad, neutral
  case calculation, checkCell, explanatoryText, input, linkedCell, note, output, warningText
  case heading1, heading2, heading3, heading4, title, total

  public var id: String { rawValue }

  /// Excel's sections of its Cell Styles gallery.
  public enum Group: String, CaseIterable, Identifiable, Sendable {
    case goodBadNeutral = "Good, Bad and Neutral"
    case dataAndModel = "Data and Model"
    case titlesAndHeadings = "Titles and Headings"

    public var id: String { rawValue }

    public var styles: [CellStyle] {
      CellStyle.allCases.filter { $0.group == self }
    }
  }

  public var group: Group {
    switch self {
    case .normal, .good, .bad, .neutral: .goodBadNeutral
    case .calculation, .checkCell, .explanatoryText, .input, .linkedCell, .note, .output,
      .warningText:
      .dataAndModel
    case .heading1, .heading2, .heading3, .heading4, .title, .total: .titlesAndHeadings
    }
  }

  public var title: String {
    switch self {
    case .normal: "Normal"
    case .good: "Good"
    case .bad: "Bad"
    case .neutral: "Neutral"
    case .calculation: "Calculation"
    case .checkCell: "Check Cell"
    case .explanatoryText: "Explanatory Text"
    case .input: "Input"
    case .linkedCell: "Linked Cell"
    case .note: "Note"
    case .output: "Output"
    case .warningText: "Warning Text"
    case .heading1: "Heading 1"
    case .heading2: "Heading 2"
    case .heading3: "Heading 3"
    case .heading4: "Heading 4"
    case .title: "Title"
    case .total: "Total"
    }
  }

  /// Gives `format` this style's look.
  public func apply(to format: inout CellFormat) {
    let look = self.look
    format.bold = look.bold
    format.italic = look.italic
    format.underline = false
    format.strikethrough = false
    format.fontSize = look.size
    format.textColor = look.text
    format.fillColor = look.fill
    format.borders = look.borders
  }

  /// The parts of a format a style sets.
  public struct Look: Equatable, Sendable {
    public var bold = false
    public var italic = false
    /// Nil is the app's normal size (12).
    public var size: CGFloat?
    public var text: CodableColor?
    public var fill: CodableColor?
    public var borders = CellBorders.none
  }

  public var look: Look {
    let heading = Self.color(0x0E2841)
    let accent = Self.color(0x156082)
    switch self {
    case .normal:
      return Look()
    case .good:
      return Look(text: Self.color(0x006100), fill: Self.color(0xC6EFCE))
    case .bad:
      return Look(text: Self.color(0x9C0006), fill: Self.color(0xFFC7CE))
    case .neutral:
      return Look(text: Self.color(0x9C5700), fill: Self.color(0xFFEB9C))
    case .calculation:
      return Look(
        bold: true, text: Self.color(0xFA7D00), fill: Self.color(0xF2F2F2),
        borders: Self.box(.thin, 0x7F7F7F))
    case .checkCell:
      return Look(
        bold: true, text: Self.color(0xFFFFFF), fill: Self.color(0xA5A5A5),
        borders: Self.box(.double, 0x3F3F3F))
    case .explanatoryText:
      return Look(italic: true, text: Self.color(0x7F7F7F))
    case .input:
      return Look(
        text: Self.color(0x3F3F76), fill: Self.color(0xFFCC99),
        borders: Self.box(.thin, 0x7F7F7F))
    case .linkedCell:
      return Look(
        text: Self.color(0xFA7D00),
        borders: CellBorders(bottom: BorderEdge(style: .double, color: Self.color(0xFF8001))))
    case .note:
      return Look(fill: Self.color(0xFFFFCC), borders: Self.box(.thin, 0xB2B2B2))
    case .output:
      return Look(
        bold: true, text: Self.color(0x3F3F3F), fill: Self.color(0xF2F2F2),
        borders: Self.box(.thin, 0x3F3F3F))
    case .warningText:
      return Look(text: Self.color(0xFF0000))
    case .heading1:
      return Look(
        bold: true, size: 15, text: heading,
        borders: CellBorders(bottom: BorderEdge(style: .thick, color: accent)))
    case .heading2:
      return Look(
        bold: true, size: 13, text: heading,
        borders: CellBorders(bottom: BorderEdge(style: .thick, color: Self.color(0x64BEE6))))
    case .heading3:
      return Look(
        bold: true, size: 11, text: heading,
        borders: CellBorders(bottom: BorderEdge(style: .medium, color: Self.color(0x46B1E1))))
    case .heading4:
      return Look(bold: true, size: 11, text: heading)
    case .title:
      return Look(size: 18, text: heading)
    case .total:
      return Look(
        bold: true,
        borders: CellBorders(
          top: BorderEdge(style: .thin, color: accent),
          bottom: BorderEdge(style: .double, color: accent)))
    }
  }

  private static func color(_ hex: Int) -> CodableColor {
    CodableColor(
      red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255, alpha: 1)
  }

  private static func box(_ style: BorderStyle, _ hex: Int) -> CellBorders {
    let edge = BorderEdge(style: style, color: color(hex))
    return CellBorders(top: edge, bottom: edge, left: edge, right: edge)
  }
}
