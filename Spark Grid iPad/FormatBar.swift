import SparkGridCore
import SwiftUI
import UIKit

/// The row of formatting buttons under the formula bar, in the Mac toolbar's order and with its
/// symbols (Sam, Nov 24): number formats, font, style, colors, layout, then the data tools. Each
/// applies to the whole selection as one step for Undo, as the Mac's toolbar does.
struct FormatBar: View {
  /// The active cell's format, which the buttons show.
  var format: CellFormat
  var apply: (_ actionName: String, _ mutate: (inout CellFormat) -> Void) -> Void
  var applyBorders: (BorderPreset) -> Void
  /// Whether the selection is merged, can be merged, and merging (true) or unmerging it.
  var isMerged: Bool
  var canMerge: Bool
  var merge: (Bool) -> Void
  /// Sort, Filter and AutoSum, as the Mac's data group has them.
  var filterOn: Bool = false
  var perform: (GridMenuAction) -> Void = { _ in }
  var autoSum: (WorkbookDocument.AutoSumFunction) -> Void = { _ in }
  /// Format › Custom…: a number format code typed in.
  var customFormat: () -> Void = {}
  var mergeAxis: (WorkbookDocument.MergeAxis) -> Void = { _ in }
  /// Format Painter: on while a format is held to paint onto the next selection.
  var painting: Bool = false
  var formatPainter: () -> Void = {}
  /// Highlight: conditional formatting, as the Mac toolbar's.
  var conditionalFormatting: () -> Void = {}
  var clearFormats: () -> Void = {}
  /// Format Cells: the number types with their options, as the Mac's Cell Format….
  var formatCells: () -> Void = {}
  /// Font files from Files, loaded for Spark Grid, as the Mac's Format › Add Fonts….
  var addFonts: () -> Void = {}
  /// Settings › Names under toolbar buttons.
  @AppStorage(iPadSettings.toolbarLabelsKey) private var showLabels = false
  /// Read so the screen redraws in a new accent at once.
  @AppStorage(iPadSettings.accentKey) private var accentChoice = iPadSettings.Accent.amber

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 4) {
        // Format Painter, as the Mac's first button after Undo.
        Button {
          formatPainter()
        } label: {
          face("Painter", "paintbrush.pointed", on: painting)
        }
        .accessibilityLabel("Format Painter")
        separator
        // Number: currency, percent, decimals and the format list.
        // A code of its own shows as Custom, not as the kind it falls under.
        let custom = Self.name(of: format) == "Custom"
        toggle(
          "Currency", RegionalNumbers.currencyIcon, on: !custom && format.numberFormat == .currency
        ) {
          Self.setKind(&$0, format.numberFormat == .currency ? .general : .currency)
        }
        toggle("Percent", "percent", on: !custom && format.numberFormat == .percent) {
          Self.setKind(&$0, format.numberFormat == .percent ? .general : .percent)
        }
        textButton("Fewer Decimals", NumberMarks.display.decimal + "0", arrow: "arrow.left") {
          format in
          format.decimalPlaces = max(Self.decimals(of: format) - 1, 0)
        }
        textButton("More Decimals", NumberMarks.display.decimal + "00", arrow: "arrow.right") {
          format in
          format.decimalPlaces = min(Self.decimals(of: format) + 1, 10)
          if format.numberFormat == .general { format.numberFormat = .number }
        }
        numberFormatMenu
        separator
        // Font.
        fontMenu
        fontSizeMenu
        separator
        // Style.
        toggle("Bold", "bold", on: format.bold) { $0.bold = !format.bold }
        toggle("Italic", "italic", on: format.italic) { $0.italic = !format.italic }
        toggle("Underline", "underline", on: format.underline) {
          $0.underline = !format.underline
        }
        moreMenu
        separator
        // Colors and borders.
        textColorMenu
        colorMenu("Fill", "paintbrush.fill", current: format.fillColor) { format, color in
          format.fillColor = color
        }
        bordersMenu
        separator
        // Layout.
        alignMenu
        mergeMenu
        separator
        // Data.
        sortMenu
        toggle(filterOn ? "Remove Filter" : "Filter", "line.3.horizontal.decrease", on: filterOn) {
          _ in
        } action: {
          perform(filterOn ? .removeFilter : .createFilter)
        }
        autoSumMenu
        Button {
          conditionalFormatting()
        } label: {
          face("Highlight", "circle.lefthalf.filled")
        }
        .accessibilityLabel("Conditional Formatting")
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 4)
    }
    .background(.bar)
  }

  /// A button's look: the symbol, with its name under it when Settings asks for names.
  private func face(_ title: String, _ symbol: String, on: Bool = false) -> some View {
    VStack(spacing: 1) {
      Image(systemName: symbol)
        .frame(height: 20)
      if showLabels {
        Text(Self.shortName(title).localized).font(.system(size: 9)).lineLimit(1)
      }
    }
    .foregroundStyle(on ? SparkColors.amberOnLight : Color.primary)
    .frame(minWidth: 34, minHeight: 30)
    .padding(.horizontal, showLabels ? 2 : 0)
    .background(
      on ? AnyShapeStyle(SparkColors.amber.opacity(0.18)) : AnyShapeStyle(.clear),
      in: RoundedRectangle(cornerRadius: 6, style: .continuous))
  }

  /// The word under a button: the Mac's short names.
  private static func shortName(_ title: String) -> String {
    switch title {
    case "Fewer Decimals", "More Decimals": "Decimals"
    case "Text Color": "Text"
    case "Remove Filter": "Filter"
    default: title
    }
  }

  private static func setKind(_ format: inout CellFormat, _ kind: CellFormat.NumberFormat) {
    format.numberFormat = kind
    // Currency is the one chosen in Settings, or the region's: `1 234,50 €` in France.
    format.formatCode = kind == .currency ? RegionalNumbers.currencyCode() : nil
    format.decimalPlaces = defaultDecimals(for: kind)
  }

  /// Strikethrough, Cell Styles and Clear Formats, as the Mac's "…" menu and Format menu.
  private var moreMenu: some View {
    Menu {
      Button {
        apply("Strikethrough") { $0.strikethrough = !format.strikethrough }
      } label: {
        Label("Strikethrough", systemImage: format.strikethrough ? "checkmark" : "strikethrough")
      }
      // Excel's built-in styles, in its gallery's sections, as the Mac's Format › Cell Styles.
      Menu("Cell Styles", systemImage: "paintpalette") {
        ForEach(CellStyle.Group.allCases) { group in
          Section(group.localizedName) {
            ForEach(group.styles) { style in
              Button(style.title) { apply(style.title) { style.apply(to: &$0) } }
            }
          }
        }
      }
      Divider()
      Button("Clear Formats", systemImage: "eraser") { clearFormats() }
    } label: {
      face("More", "ellipsis", on: format.strikethrough)
    }
    .accessibilityLabel("More")
  }

  /// Text color: an A underlined in the color, as on the Mac.
  private var textColorMenu: some View {
    Menu {
      colorChoices("Text Color", current: format.textColor) { $0.textColor = $1 }
    } label: {
      VStack(spacing: 1) {
        Text("A")
          .font(.system(size: 17, weight: .semibold))
          .underline(
            true,
            color: format.textColor.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
              ?? .primary
          )
          .frame(height: 20)
        if showLabels { Text("Text").font(.system(size: 9)) }
      }
      .foregroundStyle(Color.primary)
      .frame(minWidth: 34, minHeight: 30)
    }
    .accessibilityLabel("Text Color")
  }

  /// Align left, center or right, top, middle or bottom, and how long text shows, in one menu
  /// whose symbol is the cell's alignment, as the Mac's Layout menu.
  private var alignMenu: some View {
    Menu {
      Section("Horizontal") {
        alignChoice(String(localized: "Left"), "text.alignleft", format.horizontalAlign == .left) {
          $0.horizontalAlign = .left
        }
        alignChoice(
          String(localized: "Center"), "text.aligncenter", format.horizontalAlign == .center
        ) {
          $0.horizontalAlign = .center
        }
        alignChoice(String(localized: "Right"), "text.alignright", format.horizontalAlign == .right)
        {
          $0.horizontalAlign = .right
        }
        alignChoice("Automatic", "text.justify.leading", format.horizontalAlign == .general) {
          $0.horizontalAlign = .general
        }
      }
      Section("Vertical") {
        alignChoice(String(localized: "Top"), "arrow.up.to.line", format.verticalAlign == .top) {
          $0.verticalAlign = .top
        }
        alignChoice(
          String(localized: "Middle"), "arrow.up.and.down", format.verticalAlign == .middle
        ) {
          $0.verticalAlign = .middle
        }
        alignChoice(
          String(localized: "Bottom"), "arrow.down.to.line", format.verticalAlign == .bottom
        ) {
          $0.verticalAlign = .bottom
        }
      }
      Section("Long Text") {
        alignChoice("Overflow", "arrow.right.to.line", format.textDisplay == .overflow) {
          $0.textDisplay = .overflow
        }
        alignChoice("Wrap", "text.word.spacing", format.textDisplay == .wrap) {
          $0.textDisplay = .wrap
        }
        alignChoice("Clip", "scissors", format.textDisplay == .clip) {
          $0.textDisplay = .clip
        }
      }
    } label: {
      face("Align", Self.alignSymbol(format))
    }
    .accessibilityLabel("Align")
  }

  private func alignChoice(
    _ title: String, _ symbol: String, _ chosen: Bool,
    _ mutate: @escaping (inout CellFormat) -> Void
  ) -> some View {
    Button {
      apply("Align") { mutate(&$0) }
    } label: {
      Label(title.localized, systemImage: chosen ? "checkmark" : symbol)
    }
  }

  private static func alignSymbol(_ format: CellFormat) -> String {
    switch format.horizontalAlign {
    case .center: "text.aligncenter"
    case .right: "text.alignright"
    default: "text.alignleft"
    }
  }

  private var mergeMenu: some View {
    Menu {
      Button("Merge All", systemImage: "rectangle.split.2x1") { merge(true) }
        .disabled(!canMerge)
      Button("Merge Across", systemImage: "arrow.left.and.right") { mergeAxis(.across) }
        .disabled(!canMerge)
      Button("Merge Vertically", systemImage: "arrow.up.and.down") { mergeAxis(.vertically) }
        .disabled(!canMerge)
      Button("Unmerge", systemImage: "rectangle.split.2x1.slash") { merge(false) }
        .disabled(!isMerged)
    } label: {
      face("Merge", "rectangle.split.2x1", on: isMerged)
    }
    .accessibilityLabel("Merge")
  }

  private var sortMenu: some View {
    Menu {
      Button("Sort A to Z", systemImage: "arrow.up") { perform(.sortAscending) }
      Button("Sort Z to A", systemImage: "arrow.down") { perform(.sortDescending) }
      Button("Sort…", systemImage: "arrow.up.arrow.down") { perform(.sortCustom) }
    } label: {
      face("Sort", "arrow.up.arrow.down")
    }
    .accessibilityLabel("Sort")
  }

  private var autoSumMenu: some View {
    Menu {
      ForEach(WorkbookDocument.AutoSumFunction.allCases, id: \.self) { function in
        Button(function.title) { autoSum(function) }
      }
    } label: {
      face("AutoSum", "sum")
    }
    .accessibilityLabel("AutoSum")
  }

  private var separator: some View {
    Divider().frame(height: 22).padding(.horizontal, 4)
  }

  private func toggle(
    _ title: String, _ symbol: String, on: Bool, _ mutate: @escaping (inout CellFormat) -> Void,
    action: (() -> Void)? = nil
  ) -> some View {
    Button {
      if let action { action() } else { apply(title, mutate) }
    } label: {
      face(title, symbol, on: on)
    }
    .accessibilityLabel(title)
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  /// A button labelled with text, for the decimal places, which have no symbol.
  private func textButton(
    _ title: String, _ text: String, arrow: String,
    _ mutate: @escaping (inout CellFormat) -> Void
  ) -> some View {
    Button {
      apply(title, mutate)
    } label: {
      HStack(spacing: 1) {
        if arrow == "arrow.left" { Image(systemName: arrow).font(.caption2) }
        Text(text).font(.subheadline.monospacedDigit())
        if arrow == "arrow.right" { Image(systemName: arrow).font(.caption2) }
      }
      .foregroundStyle(Color.primary)
      .frame(minWidth: 40, minHeight: 30)
    }
    .accessibilityLabel(title)
  }

  private var numberFormatMenu: some View {
    Menu {
      ForEach(Self.numberFormats, id: \.0) { name, kind in
        Button {
          apply("Number Format") { format in
            format.numberFormat = kind
            format.formatCode = nil
            format.decimalPlaces = Self.defaultDecimals(for: kind)
          }
        } label: {
          if kind == Self.kind(of: format), Self.name(of: format) != "Custom" {
            Label(name, systemImage: "checkmark")
          } else {
            Text(name)
          }
        }
      }
      Divider()
      // A format code typed in, as the Mac's Format › Number › Custom.
      Button {
        customFormat()
      } label: {
        if Self.name(of: format) == "Custom" {
          Label("Custom…", systemImage: "checkmark")
        } else {
          Text("Custom…")
        }
      }
      Button("Cell Format…") { formatCells() }
    } label: {
      HStack(spacing: 4) {
        Text(Self.name(of: format))
          .font(.subheadline)
        Image(systemName: "chevron.down").font(.caption2)
      }
      .foregroundStyle(Color.primary)
      .padding(.horizontal, 8)
      .frame(height: 30)
    }
    .accessibilityLabel("Number Format")
  }

  private func colorMenu(
    _ title: String, _ symbol: String, current: CodableColor?,
    _ set: @escaping (inout CellFormat, CodableColor?) -> Void
  ) -> some View {
    Menu {
      colorChoices(title, current: current, set)
    } label: {
      face(title, symbol)
        .overlay(alignment: .bottom) {
          Rectangle()
            .fill(current.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? .clear)
            .frame(width: 20, height: 3)
            .padding(.bottom, showLabels ? 12 : 1)
        }
    }
    .accessibilityLabel(title)
  }

  @ViewBuilder
  private func colorChoices(
    _ title: String, current: CodableColor?,
    _ set: @escaping (inout CellFormat, CodableColor?) -> Void
  ) -> some View {
    Button("None") { apply(title) { set(&$0, nil) } }
    ForEach(Self.palette, id: \.0) { name, color in
      Button {
        apply(title) { set(&$0, color) }
      } label: {
        Label {
          Text(name)
        } icon: {
          // Menus draw symbols in one tint; a picture keeps each swatch's own color.
          Image(uiImage: Self.swatch(color, checked: current == color))
        }
      }
    }
  }

  /// A round swatch of a color, with a ring when it's the current one.
  static func swatch(_ color: CodableColor, checked: Bool) -> UIImage {
    let size = CGSize(width: 20, height: 20)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
      let rect = CGRect(origin: .zero, size: size).insetBy(dx: checked ? 4 : 2, dy: checked ? 4 : 2)
      UIColor(red: color.red, green: color.green, blue: color.blue, alpha: 1).setFill()
      UIBezierPath(ovalIn: rect).fill()
      UIColor.separator.setStroke()
      UIBezierPath(ovalIn: rect).stroke()
      if checked {
        UIColor.label.setStroke()
        let ring = UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1))
        ring.lineWidth = 1.5
        ring.stroke()
      }
    }
    return image.withRenderingMode(.alwaysOriginal)
  }

  private var bordersMenu: some View {
    Menu {
      ForEach(BorderPreset.allCases, id: \.self) { preset in
        Button(preset.title) { applyBorders(preset) }
      }
    } label: {
      face("Borders", "square.split.2x2")
    }
    .accessibilityLabel("Borders")
  }

  private var fontSizeMenu: some View {
    Menu {
      ForEach(Self.fontSizes, id: \.self) { size in
        Button {
          apply("Font Size") {
            $0.fontSize = size == CellFormatRenderer.defaultFontSize ? nil : size
          }
        } label: {
          if size == (format.fontSize ?? CellFormatRenderer.defaultFontSize) {
            Label("\(Int(size)) pt", systemImage: "checkmark")
          } else {
            Text("\(Int(size)) pt")
          }
        }
      }
    } label: {
      HStack(spacing: 3) {
        Text("\(Int(format.fontSize ?? CellFormatRenderer.defaultFontSize))")
          .font(.subheadline.monospacedDigit())
        Image(systemName: "textformat.size").font(.caption)
      }
      .foregroundStyle(Color.primary)
      .padding(.horizontal, 6)
      .frame(height: 30)
    }
    .accessibilityLabel("Font Size")
  }

  /// The font family: the sheet's own (Default) or any font on this iPad.
  private var fontMenu: some View {
    Menu {
      Button {
        apply("Font") { $0.fontFamily = nil }
      } label: {
        if format.fontFamily == nil {
          Label("Default", systemImage: "checkmark")
        } else {
          Text("Default")
        }
      }
      // At the top: under a long list of fonts it took a long scroll to find.
      Button("Add Fonts…", systemImage: "plus") { addFonts() }
      Divider()
      ForEach(WorkbookDocument.fontFamilies, id: \.self) { family in
        Button {
          apply("Font") { $0.fontFamily = family }
        } label: {
          if format.fontFamily == family {
            Label(family, systemImage: "checkmark")
          } else {
            Text(family)
          }
        }
      }
    } label: {
      HStack(spacing: 4) {
        Text(format.fontFamily ?? "Default")
          .font(.subheadline)
          .lineLimit(1)
          .frame(maxWidth: 140)
        Image(systemName: "chevron.down").font(.caption2)
      }
      .foregroundStyle(Color.primary)
      .padding(.horizontal, 6)
      .frame(height: 30)
    }
    .accessibilityLabel("Font")
  }

  static let fontSizes: [CGFloat] = [9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 36, 48]

  // MARK: - Choices

  static let numberFormats: [(String, CellFormat.NumberFormat)] = [
    ("General", .general), ("Number", .number), ("Currency", .currency),
    ("Percent", .percent), ("Scientific", .scientific), ("Date", .date), ("Time", .time),
  ]

  /// The fills and text colors offered, as on the Mac's toolbar.
  static let palette: [(String, CodableColor)] = [
    (String(localized: "Black"), CodableColor(red: 0, green: 0, blue: 0, alpha: 1)),
    (String(localized: "Gray"), CodableColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 1)),
    (String(localized: "Red"), CodableColor(red: 0.86, green: 0.2, blue: 0.18, alpha: 1)),
    (String(localized: "Orange"), CodableColor(red: 0.95, green: 0.55, blue: 0.15, alpha: 1)),
    (
      String(localized: "Amber"),
      CodableColor(red: 0xE0 / 255, green: 0xA2 / 255, blue: 0x4A / 255, alpha: 1)
    ),
    (String(localized: "Yellow"), CodableColor(red: 1, green: 0.92, blue: 0.5, alpha: 1)),
    ("Green", CodableColor(red: 0.3, green: 0.68, blue: 0.31, alpha: 1)),
    ("Light Green", CodableColor(red: 0.85, green: 0.94, blue: 0.83, alpha: 1)),
    ("Blue", CodableColor(red: 0.2, green: 0.47, blue: 0.85, alpha: 1)),
    ("Light Blue", CodableColor(red: 0.85, green: 0.91, blue: 0.98, alpha: 1)),
    (String(localized: "Purple"), CodableColor(red: 0.55, green: 0.35, blue: 0.75, alpha: 1)),
  ]

  /// The menu's name for a format. A file stores its formats as codes ($#,##0.00), so a code
  /// is named by its kind; only a General code is Custom.
  static func name(of format: CellFormat) -> String {
    let kind = kind(of: format)
    if let code = format.formatCode?.trimmingCharacters(in: .whitespaces), !code.isEmpty,
      code != CellFormat.builtinFormatCode(for: kind, decimalPlaces: format.decimalPlaces)
    {
      // `1 234,50 €` from the Currency button is Currency, not Custom.
      let plainMoney =
        kind == .currency && !code.contains(";") && CurrencyChoice.detect(in: code) != nil
      return plainMoney ? "Currency" : "Custom"
    }
    return numberFormats.first { $0.1 == kind }?.0 ?? "General"
  }

  /// What kind of number a format shows, read from its code when it has one.
  static func kind(of format: CellFormat) -> CellFormat.NumberFormat {
    if let code = format.formatCode, format.numberFormat == .general {
      return ExcelFormatCode.numberFormatKind(for: code)
    }
    return format.numberFormat
  }

  static func defaultDecimals(for kind: CellFormat.NumberFormat) -> Int? {
    switch kind {
    case .general, .date, .time: return nil
    case .number, .currency, .percent, .scientific: return 2
    }
  }

  static func decimals(of format: CellFormat) -> Int {
    if let places = format.decimalPlaces { return places }
    if let code = format.formatCode, let digits = ExcelFormatCode.fractionDigits(in: code) {
      return digits
    }
    return defaultDecimals(for: format.numberFormat) ?? 0
  }
}
