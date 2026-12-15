import AppKit
import SparkGridCore
import SwiftUI

struct FormattingToolbar: View {
  @Bindable var viewModel: SpreadsheetViewModel
  @Bindable var store: SpreadsheetDocumentStore
  @Bindable private var settings = AppSettings.shared
  let undoManager: UndoManager?

  @State private var textColor: Color = .primary
  @State private var fillColor: Color = .clear
  @State private var borderColor: Color = .primary
  @State private var fontSizeText = "12"
  @State private var showFillPopover = false
  @State private var showBorderPopover = false
  @State private var bandHasHeader = true
  @State private var bandColor = Color(nsColor: NSColor.systemBlue.withAlphaComponent(0.22))
  /// Prevents ColorPicker `onChange` from writing synced swatch values back onto the selection.
  @State private var suppressColorApply = false
  /// Bumped on each sync so delayed clear only applies to the latest suppress cycle.
  @State private var colorSyncGeneration = 0

  private var showLabels: Bool { settings.showToolbarLabels }
  @State private var variantWidths: [Int: CGFloat] = [:]
  @State private var availableWidth: CGFloat = 0

  enum ToolbarFold: Int, Comparable {
    case none, insert, dataAndInsert, layoutDataAndInsert
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
  }
  private var toolbarHeight: CGFloat { SpreadsheetChrome.toolbarHeight(showLabels: showLabels) }
  private var dividerHeight: CGFloat { showLabels ? 36 : 30 }
  private var iconAreaHeight: CGFloat { 24 }

  /// The toolbar's variants, widest first: captions, then none, then the Insert group and then
  /// the Data group folded into the » menu.
  private var variants: [(labels: Bool, fold: ToolbarFold)] {
    (showLabels ? [(true, ToolbarFold.none)] : [])
      + [(false, .none), (false, .insert), (false, .dataAndInsert)]
  }

  /// The first variant whose measured width fits, or nil for the narrowest (scrolling) one.
  /// Until the widths are measured it is the narrowest, which never overflows: a wider one
  /// would widen the space measured for it, and then every variant would seem to fit.
  private var chosenVariant: Int? {
    guard variantWidths.count == variants.count, availableWidth > 0 else { return nil }
    return variants.indices.first { (variantWidths[$0] ?? .infinity) <= availableWidth }
  }

  var body: some View {
    HStack(spacing: 0) {
      // One row at any width: captions go first, then the Insert group and then the Data group
      // fold into a » menu at the end. Nothing scrolls out of sight. Each variant's width is
      // measured once; ViewThatFits measured every variant again on each selection change,
      // about 65 ms a move in a half-screen window.
      Group {
        if let index = chosenVariant {
          toolbarContent(labels: variants[index].labels, fold: variants[index].fold)
        } else {
          // Narrower still: the formatting scrolls, and the » menu stays in reach at the end.
          HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
              toolbarContent(labels: false, fold: .layoutDataAndInsert, overflow: false)
            }
            toolbarDivider
            overflowMenu(fold: .layoutDataAndInsert)
              .environment(\.toolbarCaptions, false)
              .padding(.horizontal, 6)
          }
        }
      }
      // `minWidth: 0` makes this the width the window gives, not the shown variant's: a wide
      // variant chosen in a full-screen window kept its width when the window was made half as
      // wide, so it still "fit", and pushed the grid off to the right (Sam, Nov 18; in 1.4).
      // Clipped for the moment before the narrower variant takes over.
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
      .clipped()
      .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { availableWidth = $0 }
      .background(alignment: .topLeading) {
        if variantWidths.count < variants.count {
          // Measured once, hidden, then taken away.
          ZStack(alignment: .topLeading) {
            ForEach(variants.indices, id: \.self) { index in
              toolbarContent(labels: variants[index].labels, fold: variants[index].fold)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) {
                  variantWidths[index] = $0
                }
            }
          }
          .hidden()
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
      }
      .onChange(of: showLabels) { _, _ in variantWidths = [:] }

      // On screen as in other apps; it was only in View and ⌘+ / ⌘− (Sam, Dec 4).
      zoomMenu
        .padding(.leading, 6)

      // Earlier versions beside autosave, as File › Browse Versions (Sam, Dec 3).
      VersionHistoryButton(store: store)
      AutosaveStatusView(store: store)
        .padding(.trailing, 6)
    }
    .frame(maxWidth: .infinity)
    .frame(height: toolbarHeight)
    .background(toolbarBackground)
    .overlay(alignment: .bottom) { ChromeDivider() }
    .onChange(of: viewModel.selection) { _, _ in
      syncColorsFromSelection()
      syncFontSizeFromSelection()
    }
    .onAppear {
      syncColorsFromSelection()
      syncFontSizeFromSelection()
    }
  }

  private func toolbarContent(labels: Bool, fold: ToolbarFold, overflow: Bool = true)
    -> some View
  {
    ToolbarRow(labels: labels) {
      historyGroup
      toolbarDivider
      numberGroup
      toolbarDivider
      fontGroup
      toolbarDivider
      styleGroup
      toolbarDivider
      colorGroup
      if fold < .layoutDataAndInsert {
        toolbarDivider
        layoutGroup
      }
      if fold < .dataAndInsert {
        toolbarDivider
        dataGroup
      }
      if fold == .none {
        toolbarDivider
        insertGroup
      }
      if fold != .none, overflow {
        toolbarDivider
        overflowMenu(fold: fold)
      }
    }
    .fixedSize(horizontal: true, vertical: false)
  }

  private var toolbarBackground: Color {
    SparkStyle.chrome
  }

  // MARK: - Groups

  private var historyGroup: some View {
    HStack(spacing: 2) {
      ToolbarIconButton(
        systemName: "arrow.uturn.backward", title: "Undo", showLabel: showLabels, active: false
      ) {
        viewModel.undo()
      }
      .disabled(!(undoManager?.canUndo ?? false))

      ToolbarIconButton(
        systemName: "arrow.uturn.forward", title: "Redo", showLabel: showLabels, active: false
      ) {
        viewModel.redo()
      }
      .disabled(!(undoManager?.canRedo ?? false))

      ToolbarIconButton(
        systemName: "paintbrush.pointed", title: "Painter", showLabel: showLabels,
        active: viewModel.formatPainterBlock != nil
      ) {
        viewModel.toggleFormatPainter()
      }
      .help("Format Painter: copy these cells' formats to the next cells you select")
    }
  }

  private var numberGroup: some View {
    HStack(spacing: 2) {
      ToolbarIconButton(
        systemName: RegionalNumbers.currencyIcon,
        title: "Currency",
        showLabel: showLabels,
        active: viewModel.selectedFormat.numberFormat == .currency
      ) {
        viewModel.setNumberFormat(.currency)
      }

      ToolbarIconButton(
        systemName: "percent",
        title: "Percent",
        showLabel: showLabels,
        active: viewModel.selectedFormat.numberFormat == .percent
      ) {
        viewModel.setNumberFormat(.percent)
      }

      ToolbarDecimalPair(
        showLabel: showLabels,
        decrease: { viewModel.decreaseDecimalPlaces() },
        increase: { viewModel.increaseDecimalPlaces() })

      ToolbarMenuButton(title: "Format", showLabel: showLabels, width: showLabels ? 44 : 32) {
        Button("General") { viewModel.setNumberFormat(.general) }
        Button("Number") { viewModel.setNumberFormat(.number) }
        Button("Scientific") { viewModel.setNumberFormat(.scientific) }
        Divider()
        Button("Cell Format…") { CellFormatViewerPresenter.present(from: viewModel) }
      } label: {
        Text("123")
          .font(.system(size: 13, weight: .medium, design: .monospaced))
      }
    }
  }

  private var fontGroup: some View {
    HStack(spacing: 8) {
      Picker("Font", selection: fontFamilyBinding) {
        // Read so that fonts added from the Format menu show here at once.
        let _ = viewModel.fontListRevision
        ForEach(CellFormatRenderer.fontFamilies, id: \.self) { family in
          Text(family).tag(family)
        }
        // A file's font that this Mac does not have still shows as chosen.
        let current = fontFamilyBinding.wrappedValue
        if !CellFormatRenderer.fontFamilies.contains(current),
          !CellFormatRenderer.installedFontFamilies.contains(current)
        {
          Divider()
          Text(current).tag(current)
        }
        Divider()
        ForEach(
          CellFormatRenderer.installedFontFamilies.filter {
            !CellFormatRenderer.fontFamilies.contains($0)
          }, id: \.self
        ) { family in
          Text(family).tag(family)
        }
      }
      .labelsHidden()
      .frame(width: 124)

      // Smaller and Larger are the size field's arrows.
      HStack(spacing: 2) {
        FontSizeTextField(text: $fontSizeText, onSubmit: applyFontSizeFromField)
          .frame(width: 32)
        Stepper(
          "Font size",
          onIncrement: {
            viewModel.adjustFontSize(by: 1)
            syncFontSizeFromSelection()
          },
          onDecrement: {
            viewModel.adjustFontSize(by: -1)
            syncFontSizeFromSelection()
          }
        )
        .labelsHidden()
        .help("Smaller or larger")
      }
    }
  }

  private var styleGroup: some View {
    HStack(spacing: 2) {
      ToolbarIconButton(
        systemName: "bold", title: "Bold", showLabel: showLabels,
        active: viewModel.selectedFormat.bold
      ) {
        viewModel.toggleBold()
      }

      ToolbarIconButton(
        systemName: "italic", title: "Italic", showLabel: showLabels,
        active: viewModel.selectedFormat.italic
      ) {
        viewModel.toggleItalic()
      }

      ToolbarIconButton(
        systemName: "underline", title: "Underline", showLabel: showLabels,
        active: viewModel.selectedFormat.underline
      ) {
        viewModel.toggleUnderline()
      }

      ToolbarMenuButton(title: "More", showLabel: showLabels, width: 32) {
        Button {
          viewModel.toggleStrikethrough()
        } label: {
          if viewModel.selectedFormat.strikethrough {
            Label("Strikethrough", systemImage: "checkmark")
          } else {
            Label("Strikethrough", systemImage: "strikethrough")
          }
        }
        Divider()
        Button {
          viewModel.clearFormats()
        } label: {
          Label("Clear Formats", systemImage: "eraser")
        }
      } label: {
        Image(systemName: "ellipsis")
          .font(
            .system(size: 13, weight: viewModel.selectedFormat.strikethrough ? .semibold : .regular)
          )
      }
    }
  }

  private var colorGroup: some View {
    HStack(spacing: 6) {
      // Text color: swatch alone opens the system ColorPicker (no redundant chevron).
      ToolbarColorSwatch(
        title: "Text",
        showLabel: showLabels,
        selection: $textColor,
        suppressColorApply: suppressColorApply,
        onColorChange: { color in
          if color == .clear {
            viewModel.setTextColor(nil)
          } else {
            viewModel.setTextColor(CellFormatRenderer.codableColor(from: NSColor(color)))
          }
        }
      ) {
        Text("A")
          .font(.system(size: 15, weight: .semibold))
          .underline(true, color: textColor)
      }

      ToolbarSwatchDisclosure(
        title: "Fill",
        showLabel: showLabels,
        selection: $fillColor,
        isPopoverPresented: $showFillPopover,
        suppressColorApply: suppressColorApply,
        onColorChange: applyFillColor,
        icon: {
          Image(systemName: "paintbrush.fill")
            .font(.system(size: 14))
            .foregroundStyle(fillColor == .clear ? Color(nsColor: .labelColor) : fillColor)
            .overlay(alignment: .bottom) {
              RoundedRectangle(cornerRadius: 1)
                .fill(fillColor == .clear ? Color(nsColor: .labelColor).opacity(0.25) : fillColor)
                .frame(height: 3)
                .padding(.horizontal, 1)
                .offset(y: 4)
            }
        },
        popoverContent: {
          FillToolbarPopoverContent(
            bandHasHeader: $bandHasHeader,
            bandColor: $bandColor,
            onNoFill: {
              beginColorApplySuppress()
              fillColor = .clear
              viewModel.setFillColor(nil)
              scheduleColorApplySuppressClear()
              showFillPopover = false
            },
            onApplyBands: {
              viewModel.applyAlternatingRowColors(
                bandColor: CellFormatRenderer.codableColor(from: NSColor(bandColor)),
                hasHeader: bandHasHeader
              )
              showFillPopover = false
            }
          )
        }
      )

      ToolbarSwatchDisclosure(
        title: "Borders",
        showLabel: showLabels,
        selection: $borderColor,
        isPopoverPresented: $showBorderPopover,
        suppressColorApply: suppressColorApply,
        chartOnLeading: false,
        onColorChange: { color in
          if color == .clear {
            viewModel.setBorderColor(nil)
          } else {
            viewModel.setBorderColor(CellFormatRenderer.codableColor(from: NSColor(color)))
          }
        },
        icon: {
          Image(systemName: "square.split.2x2")
            .font(.system(size: 13))
            .overlay(alignment: .bottom) {
              BorderStylePreview(style: viewModel.borderStyle, color: borderColor)
                .frame(height: 3)
                .padding(.horizontal, 2)
                .offset(y: 3)
            }
        },
        popoverContent: {
          BorderPopoverContent(
            viewModel: viewModel,
            borderColor: borderColor,
            onApplyPreset: { preset in
              viewModel.applyBorderPreset(preset)
              showBorderPopover = false
            }
          )
        }
      )
    }
  }

  private var mergeMenu: some View {
    ToolbarMenuButton(title: "Merge", showLabel: showLabels, width: 32) {
      Button("Merge All") { viewModel.mergeSelection(axis: .all) }
        .disabled(!viewModel.canMergeSelection)
      Button("Merge Across") { viewModel.mergeSelection(axis: .horizontal) }
        .disabled(!viewModel.canMergeHorizontally)
      Button("Merge Vertically") { viewModel.mergeSelection(axis: .vertical) }
        .disabled(!viewModel.canMergeVertically)
      Divider()
      Button("Unmerge") { viewModel.unmergeSelection() }
        .disabled(!viewModel.canUnmergeSelection)
    } label: {
      Image(systemName: "rectangle.split.2x1")
        .font(.system(size: 13))
    }
    .help("Merge cells")
  }

  /// Align, Vertical, Overflow and Rotate in one menu, with Merge beside it.
  private var layoutGroup: some View {
    HStack(spacing: 2) {
      ToolbarMenuButton(
        title: String(localized: "Layout"), showLabel: showLabels, width: 32, style: .panel
      ) {
        ToolbarLayoutPanel(viewModel: viewModel)
      } label: {
        Image(systemName: horizontalAlignIcon)
          .font(.system(size: 13))
      }
      .help("Align, wrap, and rotate")

      mergeMenu

      freezeMenu
    }
  }

  /// Keep rows or columns in view while the rest scrolls (Sam, Dec 4: from the Sheet menu).
  private var freezeMenu: some View {
    ToolbarMenuButton(title: "Freeze", showLabel: showLabels, width: 32) {
      freezeItems
    } label: {
      Image(systemName: "snowflake")
        .font(.system(size: 13, weight: viewModel.hasFrozenPanes ? .semibold : .regular))
        .foregroundStyle(viewModel.hasFrozenPanes ? SparkStyle.accent : SparkStyle.label)
    }
    .help("Freeze rows or columns")
  }

  @ViewBuilder private var freezeItems: some View {
    Button("Freeze Top Row") { viewModel.freezeTopRow() }
    Button("Freeze First Column") { viewModel.freezeFirstColumn() }
    Button("Freeze up to Selection") { viewModel.freezePanesOrExplain(.both) }
    Divider()
    Button("Unfreeze") { viewModel.unfreezePanes() }
      .disabled(!viewModel.hasFrozenPanes)
  }

  /// The zoom, as a percentage that opens the choices.
  private var zoomMenu: some View {
    ToolbarMenuButton(title: "Zoom", showLabel: showLabels, width: 44) {
      ForEach(Self.zoomSteps, id: \.self) { step in
        Button("\(Int((step * 100).rounded()))%") { viewModel.zoomScale = step }
      }
      Divider()
      Button("Zoom In") { viewModel.zoomIn() }
      Button("Zoom Out") { viewModel.zoomOut() }
    } label: {
      Text("\(Int((viewModel.zoomScale * 100).rounded()))%")
        .font(.system(size: 11, weight: .medium))
        .monospacedDigit()
    }
    .help("Zoom")
  }

  private static let zoomSteps: [CGFloat] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

  /// Sort, Filter, AutoSum and Highlight: the everyday data tools.
  private var dataGroup: some View {
    HStack(spacing: 2) {
      ToolbarMenuButton(title: "Sort", showLabel: showLabels, width: 32) {
        sortItems
      } label: {
        Image(systemName: "arrow.up.arrow.down")
          .font(.system(size: 13))
      }
      .help("Sort the block around the cell by its column")

      ToolbarIconButton(
        systemName: "line.3.horizontal.decrease",
        title: "Filter",
        showLabel: showLabels,
        active: viewModel.filterState != nil
      ) {
        toggleFilter()
      }

      ToolbarMenuButton(title: "AutoSum", showLabel: showLabels, width: 32) {
        autoSumItems
      } label: {
        Image(systemName: "sum")
          .font(.system(size: 13))
      }

      ToolbarMenuButton(title: "Highlight", showLabel: showLabels, width: 32) {
        highlightItems
      } label: {
        Image(systemName: "circle.lefthalf.filled")
          .font(.system(size: 13))
      }
      .help("Conditional formatting")
    }
  }

  /// Chart, Table and Comment.
  private var insertGroup: some View {
    HStack(spacing: 2) {
      ToolbarIconButton(systemName: "chart.bar.xaxis", title: "Chart", showLabel: showLabels) {
        viewModel.beginInsertChart()
      }
      let tableIndex = viewModel.selectedTableIndex
      ToolbarIconButton(
        systemName: "tablecells", title: "Table", showLabel: showLabels, active: tableIndex != nil
      ) {
        toggleTable()
      }
      .disabled(tableIndex == nil && !viewModel.canCreateTable)
      ToolbarIconButton(
        systemName: "text.bubble", title: "Comment", showLabel: showLabels,
        active: viewModel.selectedComment != nil
      ) {
        CellNotePresenter.presentComment(from: viewModel)
      }
    }
  }

  /// The groups that did not fit, as one menu at the end of the row.
  private func overflowMenu(fold: ToolbarFold) -> some View {
    ToolbarMenuButton(title: "More", showLabel: false, width: 24, style: .systemMenu) {
      if fold == .layoutDataAndInsert {
        Menu("Merge") {
          Button("Merge All") { viewModel.mergeSelection(axis: .all) }
            .disabled(!viewModel.canMergeSelection)
          Button("Unmerge") { viewModel.unmergeSelection() }
            .disabled(!viewModel.canUnmergeSelection)
        }
        Menu("Align") {
          Button("Align Left") { viewModel.setHorizontalAlign(.left) }
          Button("Align Center") { viewModel.setHorizontalAlign(.center) }
          Button("Align Right") { viewModel.setHorizontalAlign(.right) }
          Divider()
          Button("Wrap") { viewModel.setTextDisplay(.wrap) }
          Button("Overflow") { viewModel.setTextDisplay(.overflow) }
        }
        Menu("Freeze") { freezeItems }
        Divider()
      }
      if fold >= .dataAndInsert {
        Menu("Sort") { sortItems }
        Button(viewModel.filterState == nil ? "Create a Filter" : "Clear Filter") { toggleFilter() }
        Menu("AutoSum") { autoSumItems }
        Menu("Highlight") { highlightItems }
        Divider()
      }
      Button("Chart…") { viewModel.beginInsertChart() }
      Button(viewModel.selectedTableIndex == nil ? "Create Table" : "Remove Table") {
        toggleTable()
      }
      .disabled(viewModel.selectedTableIndex == nil && !viewModel.canCreateTable)
      Button(viewModel.selectedComment == nil ? "Comment…" : "Edit Comment…") {
        CellNotePresenter.presentComment(from: viewModel)
      }
    } label: {
      Image(systemName: "chevron.right.2")
        .font(.system(size: 12, weight: .semibold))
    }
    .help("More tools")
  }

  @ViewBuilder private var sortItems: some View {
    Button("Sort A to Z") { viewModel.quickSort(ascending: true) }
    Button("Sort Z to A") { viewModel.quickSort(ascending: false) }
    Divider()
    Button("Sort Range…") { SortRangePresenter.present(from: viewModel) }
  }

  @ViewBuilder private var autoSumItems: some View {
    ForEach(SpreadsheetViewModel.AutoSumFunction.allCases, id: \.self) { function in
      Button(function.title) { viewModel.autoSum(function) }
    }
  }

  @ViewBuilder private var highlightItems: some View {
    Button("Conditional Formatting…") { ConditionalFormattingPresenter.present(from: viewModel) }
    Divider()
    Button("Highlight Duplicates") { viewModel.highlightRepeats(unique: false) }
    Button("Highlight Unique Values") { viewModel.highlightRepeats(unique: true) }
    Divider()
    Button("Clear Rules from Selection") {
      viewModel.clearConditionalFormats(intersecting: viewModel.selectionRange)
    }
  }

  private func toggleFilter() {
    if viewModel.filterState == nil {
      viewModel.createFilter()
    } else {
      viewModel.clearFilter()
    }
  }

  private func toggleTable() {
    if let index = viewModel.selectedTableIndex {
      viewModel.removeTable(at: index)
    } else {
      viewModel.createTable()
    }
  }

  private var toolbarDivider: some View {
    Rectangle()
      .fill(SpreadsheetChrome.chromeDividerColor)
      .frame(width: SpreadsheetChrome.dividerHeight, height: dividerHeight)
  }

  private var fontFamilyBinding: Binding<String> {
    Binding(
      get: { viewModel.selectedFormat.fontFamily ?? CellFormatRenderer.defaultFontFamily },
      set: { viewModel.setFontFamily($0) }
    )
  }

  private var horizontalAlignIcon: String {
    switch viewModel.selectedFormat.horizontalAlign {
    case .center: return "text.aligncenter"
    case .right: return "text.alignright"
    default: return "text.alignleft"
    }
  }

  private func syncColorsFromSelection() {
    beginColorApplySuppress()
    let format = viewModel.selectedFormat
    if let text = format.textColor, let ns = CellFormatRenderer.nsColor(text) {
      textColor = Color(nsColor: ns)
    } else {
      textColor = Color(nsColor: .labelColor)
    }
    if let fill = format.fillColor, let ns = CellFormatRenderer.nsColor(fill) {
      fillColor = Color(nsColor: ns)
    } else {
      fillColor = .clear
    }
    if let border = viewModel.borderColor, let ns = CellFormatRenderer.nsColor(border) {
      borderColor = Color(nsColor: ns)
    } else if let edgeColor = format.borders.top?.color
      ?? format.borders.bottom?.color
      ?? format.borders.left?.color
      ?? format.borders.right?.color,
      let ns = CellFormatRenderer.nsColor(edgeColor)
    {
      borderColor = Color(nsColor: ns)
    } else {
      borderColor = Color(nsColor: .labelColor)
    }
    // ColorPicker can fire after the binding update; clear only after a short delay,
    // and only if no newer sync started.
    scheduleColorApplySuppressClear()
  }

  private func beginColorApplySuppress() {
    colorSyncGeneration &+= 1
    suppressColorApply = true
  }

  private func scheduleColorApplySuppressClear() {
    let generation = colorSyncGeneration
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      guard colorSyncGeneration == generation else { return }
      suppressColorApply = false
    }
  }

  private func syncFontSizeFromSelection() {
    let size = Int(viewModel.selectedFormat.fontSize ?? CellFormatRenderer.defaultFontSize)
    fontSizeText = "\(size)"
  }

  private func applyFillColor(_ color: Color) {
    guard !suppressColorApply else { return }
    if color == .clear {
      viewModel.setFillColor(nil)
    } else {
      viewModel.setFillColor(CellFormatRenderer.codableColor(from: NSColor(color)))
    }
  }

  private func applyFontSizeFromField() {
    guard let size = Double(fontSizeText) else {
      syncFontSizeFromSelection()
      return
    }
    viewModel.setFontSize(CGFloat(size))
    syncFontSizeFromSelection()
  }
}

/// Font size field that can be typed into, but won't steal focus on app launch.
private struct FontSizeTextField: NSViewRepresentable {
  @Binding var text: String
  var onSubmit: () -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(text: $text, onSubmit: onSubmit)
  }

  func makeNSView(context: Context) -> ClickToFocusTextField {
    let field = ClickToFocusTextField(string: text)
    field.delegate = context.coordinator
    field.isBordered = false
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .default
    field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    field.alignment = .center
    return field
  }

  func updateNSView(_ field: ClickToFocusTextField, context: Context) {
    context.coordinator.onSubmit = onSubmit
    if field.stringValue != text {
      field.stringValue = text
    }
    field.delegate = context.coordinator
  }

  final class Coordinator: NSObject, NSTextFieldDelegate {
    @Binding var text: String
    var onSubmit: () -> Void

    init(text: Binding<String>, onSubmit: @escaping () -> Void) {
      _text = text
      self.onSubmit = onSubmit
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      let filtered = field.stringValue.filter(\.isNumber)
      if filtered != field.stringValue {
        field.stringValue = filtered
      }
      text = filtered
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector)
      -> Bool
    {
      if commandSelector == #selector(NSResponder.insertNewline(_:)) {
        onSubmit()
        control.window?.makeFirstResponder(nil)
        return true
      }
      return false
    }
  }
}

private final class ClickToFocusTextField: NSTextField {
  private var allowsKeyboardFocus = false

  override var acceptsFirstResponder: Bool {
    allowsKeyboardFocus
  }

  override func mouseDown(with event: NSEvent) {
    allowsKeyboardFocus = true
    window?.makeFirstResponder(self)
    super.mouseDown(with: event)
  }
}

// MARK: - Toolbar controls

/// Text color: icon opens the color chart; custom color is secondary.
private struct ToolbarColorSwatch<Icon: View>: View {
  let title: String
  var showLabel = false
  @Environment(\.toolbarCaptions) private var captions
  private var shows: Bool { showLabel && captions }
  @Binding var selection: Color
  var suppressColorApply = false
  let onColorChange: (Color) -> Void
  @ViewBuilder var icon: () -> Icon

  private var controlHeight: CGFloat { shows ? 24 : 32 }
  private let swatchWidth: CGFloat = 30

  var body: some View {
    VStack(spacing: 2) {
      ToolbarColorChartButton(
        selection: $selection,
        suppressColorApply: suppressColorApply,
        onColorChange: onColorChange,
        width: swatchWidth,
        height: controlHeight
      ) {
        icon()
      }
      .overlay(
        RoundedRectangle(cornerRadius: 5)
          .strokeBorder(SpreadsheetChrome.chromeBorderColor, lineWidth: 0.5)
      )

      if shows {
        Text(title)
          .font(.system(size: 9))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
    }
    .frame(minWidth: 40)
    .help(title)
    .accessibilityLabel(title)
  }
}

/// Fill / Borders: split control — chart + disclosure (layout flips for Borders).
private struct ToolbarSwatchDisclosure<Icon: View, PopoverContent: View>: View {
  let title: String
  var showLabel = false
  @Environment(\.toolbarCaptions) private var captions
  private var shows: Bool { showLabel && captions }
  @Binding var selection: Color
  @Binding var isPopoverPresented: Bool
  var suppressColorApply = false
  /// Fill: icon = chart, chevron = extras. Borders: icon = extras, chevron = chart.
  var chartOnLeading = true
  let onColorChange: (Color) -> Void
  @ViewBuilder var icon: () -> Icon
  @ViewBuilder var popoverContent: () -> PopoverContent

  private var controlHeight: CGFloat { shows ? 24 : 32 }
  private let swatchWidth: CGFloat = 30
  private let chevronWidth: CGFloat = 14

  var body: some View {
    VStack(spacing: 2) {
      HStack(spacing: 0) {
        if chartOnLeading {
          chartSegment
          segmentDivider
          optionsSegment
        } else {
          optionsSegment
          segmentDivider
          chartSegment
        }
      }
      .frame(width: swatchWidth + 1 + chevronWidth, height: controlHeight)
      .overlay(
        RoundedRectangle(cornerRadius: 5)
          .strokeBorder(SpreadsheetChrome.chromeBorderColor, lineWidth: 0.5)
      )
      .clipShape(RoundedRectangle(cornerRadius: 5))
      .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
        popoverContent()
          .padding(12)
          .frame(minWidth: 220)
          .background(SparkStyle.window)
      }

      if shows {
        Text(title)
          .font(.system(size: 9))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
    }
    .frame(minWidth: 48)
    .help(title)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
  }

  private var chartSegment: some View {
    Group {
      if chartOnLeading {
        ToolbarColorChartButton(
          selection: $selection,
          suppressColorApply: suppressColorApply,
          onColorChange: onColorChange,
          width: swatchWidth,
          height: controlHeight
        ) {
          icon()
        }
      } else {
        ToolbarColorChartButton(
          selection: $selection,
          suppressColorApply: suppressColorApply,
          onColorChange: onColorChange,
          width: chevronWidth,
          height: controlHeight,
          showsChevronLabel: true
        ) {
          EmptyView()
        }
      }
    }
  }

  private var optionsSegment: some View {
    Group {
      if chartOnLeading {
        Button {
          isPopoverPresented.toggle()
        } label: {
          Image(systemName: "chevron.down")
            .font(.system(size: 7, weight: .bold))
            .foregroundStyle(.secondary)
            .frame(width: chevronWidth, height: controlHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(title) options")
      } else {
        Button {
          isPopoverPresented.toggle()
        } label: {
          icon()
            .frame(width: swatchWidth, height: controlHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(title) styles")
      }
    }
  }

  private var segmentDivider: some View {
    Rectangle()
      .fill(SpreadsheetChrome.chromeBorderColor)
      .frame(width: 1, height: controlHeight - 8)
  }
}

private struct ToolbarColorChartButton<Label: View>: View {
  @Binding var selection: Color
  var suppressColorApply = false
  let onColorChange: (Color) -> Void
  var width: CGFloat
  var height: CGFloat
  var showsChevronLabel = false
  @ViewBuilder var label: () -> Label
  @State private var showChart = false

  var body: some View {
    Button {
      showChart = true
    } label: {
      Group {
        if showsChevronLabel {
          Image(systemName: "chevron.down")
            .font(.system(size: 7, weight: .bold))
            .foregroundStyle(.secondary)
        } else {
          label()
        }
      }
      .frame(width: width, height: height)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(suppressColorApply)
    .help(showsChevronLabel ? "Border color" : "Color")
    .popover(isPresented: $showChart, arrowEdge: .bottom) {
      ToolbarColorChartPopover(
        selection: $selection,
        onPick: { color in
          showChart = false
          if color == .clear {
            selection = .clear
          } else {
            selection = color
          }
          guard !suppressColorApply else { return }
          onColorChange(color)
        },
        onCustomColor: {
          showChart = false
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            ToolbarColorPanel.present(color: NSColor(selection)) { newColor in
              selection = Color(nsColor: newColor)
              guard !suppressColorApply else { return }
              onColorChange(Color(nsColor: newColor))
            }
          }
        }
      )
    }
  }
}

private struct ToolbarColorChartPopover: View {
  @Binding var selection: Color
  let onPick: (Color) -> Void
  let onCustomColor: () -> Void

  private let columns = Array(repeating: GridItem(.fixed(22), spacing: 5), count: 10)

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      LazyVGrid(columns: columns, spacing: 5) {
        Button {
          onPick(.clear)
        } label: {
          ToolbarNoColorSwatch()
        }
        .buttonStyle(.plain)
        .help("No color")

        ForEach(Array(ToolbarColorChart.swatches.enumerated()), id: \.offset) { _, swatch in
          Button {
            onPick(swatch)
          } label: {
            RoundedRectangle(cornerRadius: 3)
              .fill(swatch)
              .frame(width: 22, height: 22)
              .overlay {
                RoundedRectangle(cornerRadius: 3)
                  .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
              }
          }
          .buttonStyle(.plain)
        }
      }

      Button("Pick Custom Color…", action: onCustomColor)
        .buttonStyle(.link)
        .font(.caption)
        .frame(width: ToolbarColorChart.gridWidth, alignment: .center)
    }
    .padding(12)
    .frame(width: ToolbarColorChart.gridWidth + 24)
  }
}

private struct ToolbarNoColorSwatch: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 3)
        .fill(SparkStyle.canvas)
      RoundedRectangle(cornerRadius: 3)
        .strokeBorder(Color.primary.opacity(0.20), lineWidth: 0.5)
      GeometryReader { geo in
        Path { path in
          path.move(to: CGPoint(x: 3, y: geo.size.height - 3))
          path.addLine(to: CGPoint(x: geo.size.width - 3, y: 3))
        }
        .stroke(Color.red.opacity(0.85), lineWidth: 1.5)
      }
    }
    .frame(width: 22, height: 22)
  }
}

/// 7×10 grid: row 1 = no-color + 9 grays, rows 2–7 = spectrum.
private enum ToolbarColorChart {
  static let graySwatches: [Color] = [
    .white,
    Color(white: 0.9),
    Color(white: 0.8),
    Color(white: 0.7),
    Color(white: 0.6),
    Color(white: 0.5),
    Color(white: 0.4),
    Color(white: 0.28),
    .black,
  ]

  static let spectrum: [Color] = {
    let hues: [CGFloat] = [0, 0.04, 0.08, 0.15, 0.33, 0.55, 0.58, 0.66, 0.75, 0.83]
    let levels: [CGFloat] = [0.94, 0.80, 0.66, 0.52, 0.38, 0.26]
    var colors: [Color] = []
    colors.reserveCapacity(60)
    for level in levels {
      for hue in hues {
        colors.append(Color(hue: hue, saturation: 0.68, brightness: level))
      }
    }
    return colors
  }()

  static var swatches: [Color] {
    graySwatches + spectrum
  }

  static let gridWidth: CGFloat = CGFloat(10) * 22 + CGFloat(9) * 5
}

/// Full color panel for custom picks from the chart popover.
@MainActor
private enum ToolbarColorPanel {
  private static let coordinator = Coordinator()
  private static var onChange: ((NSColor) -> Void)?

  static func present(color: NSColor, onChange: @escaping (NSColor) -> Void) {
    self.onChange = onChange
    let panel = NSColorPanel.shared
    panel.setTarget(coordinator)
    panel.setAction(#selector(Coordinator.changed(_:)))
    panel.isContinuous = true
    panel.color = color
    panel.orderFront(nil)
  }

  private final class Coordinator: NSObject {
    @objc func changed(_ sender: Any?) {
      ToolbarColorPanel.onChange?(NSColorPanel.shared.color)
    }
  }
}

/// Fill's options (the chevron beside the paint bucket), in the app's look like the other toolbar
/// drop-downs: amber rows, Spark switch and swatches, not system buttons in macOS blue (Sam, Dec 3).
private struct FillToolbarPopoverContent: View {
  @Binding var bandHasHeader: Bool
  @Binding var bandColor: Color
  var onNoFill: () -> Void
  var onApplyBands: () -> Void

  private static let presets: [(name: String, color: Color)] = [
    ("Blue", Color(nsColor: .systemBlue).opacity(0.22)),
    (String(localized: "Gray"), Color(nsColor: .systemGray).opacity(0.22)),
    ("Green", Color(nsColor: .systemGreen).opacity(0.22)),
    (String(localized: "Amber"), Color(nsColor: .systemOrange).opacity(0.22)),
    (String(localized: "Purple"), Color(nsColor: .systemPurple).opacity(0.22)),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Button(action: onNoFill) {
        HStack(spacing: 8) {
          Image(systemName: "square.slash")
            .frame(width: 16)
            .foregroundStyle(SparkStyle.secondaryLabel)
          Text("No Fill")
        }
      }
      .buttonStyle(SparkMenuRowStyle())

      Rectangle().fill(SparkStyle.separator).frame(height: 1)

      Text("Alternating Row Colors")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(SparkStyle.secondaryLabel)

      SparkDialogGroup {
        SparkDialogRow(label: "First row is header") {
          Toggle("", isOn: $bandHasHeader)
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(SparkStyle.accent)
        }
        SparkDialogDivider()
        SparkDialogRow(label: "Band color") {
          HStack(spacing: 6) {
            ForEach(Self.presets, id: \.name) { preset in
              presetSwatch(preset.name, color: preset.color)
            }
            ColorPicker("", selection: $bandColor, supportsOpacity: false)
              .labelsHidden()
              .help("Another color")
          }
        }
      }

      HStack {
        Spacer()
        Button("Apply to Selection", action: onApplyBands)
          .buttonStyle(.borderedProminent)
          .tint(SparkStyle.accent)
          .controlSize(.small)
      }
    }
    .frame(width: 300, alignment: .leading)
  }

  private func presetSwatch(_ name: String, color: Color) -> some View {
    let selected =
      NSColor(color).usingColorSpace(.sRGB) == NSColor(bandColor).usingColorSpace(.sRGB)
    return Button {
      bandColor = color
    } label: {
      RoundedRectangle(cornerRadius: 4)
        .fill(SparkStyle.canvas)
        .overlay(RoundedRectangle(cornerRadius: 4).fill(color))
        .overlay(
          RoundedRectangle(cornerRadius: 4)
            .strokeBorder(
              selected ? SparkStyle.accent : SparkStyle.chromeBorder,
              lineWidth: selected ? 2 : 0.5)
        )
        .frame(width: 20, height: 20)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(name)
    .accessibilityLabel(name)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

private struct BorderPopoverContent: View {
  @Bindable var viewModel: SpreadsheetViewModel
  var borderColor: Color
  var onApplyPreset: (BorderPreset) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Line Style")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)

      VStack(spacing: 2) {
        ForEach(BorderStyle.allCases, id: \.self) { style in
          Button {
            viewModel.setBorderStyle(style)
          } label: {
            HStack(spacing: 8) {
              BorderStylePreview(style: style, color: borderColor)
                .frame(width: 56, height: 12)
              Text(style.title)
                .foregroundStyle(SparkStyle.label)
              Spacer(minLength: 0)
              if viewModel.borderStyle == style {
                Image(systemName: "checkmark")
                  .foregroundStyle(SparkStyle.accent)
              }
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
              viewModel.borderStyle == style
                ? SparkStyle.accent.opacity(0.12)
                : Color.clear,
              in: RoundedRectangle(cornerRadius: 4)
            )
          }
          .buttonStyle(.plain)
        }
      }

      Divider()

      Text("Borders")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)

      VStack(spacing: 2) {
        ForEach(BorderPreset.allCases, id: \.self) { preset in
          Button {
            onApplyPreset(preset)
          } label: {
            Label(preset.title, systemImage: preset.systemImage)
              .frame(maxWidth: .infinity, alignment: .leading)
              .contentShape(Rectangle())
              .padding(.horizontal, 6)
              .padding(.vertical, 5)
          }
          .buttonStyle(.plain)
        }
      }
    }
  }
}

private struct BorderStylePreview: View {
  var style: BorderStyle
  var color: Color

  var body: some View {
    Canvas { context, size in
      let stroke = color == .clear ? Color(nsColor: .labelColor) : color
      let y = size.height / 2
      var path = Path()

      switch style {
      case .thin, .medium, .thick:
        path.move(to: CGPoint(x: 0, y: y))
        path.addLine(to: CGPoint(x: size.width, y: y))
        context.stroke(
          path,
          with: .color(stroke),
          style: StrokeStyle(lineWidth: style == .thin ? 1 : (style == .medium ? 1.5 : 2.5))
        )
      case .dashed:
        path.move(to: CGPoint(x: 0, y: y))
        path.addLine(to: CGPoint(x: size.width, y: y))
        context.stroke(
          path,
          with: .color(stroke),
          style: StrokeStyle(lineWidth: 1.2, dash: [4, 2])
        )
      case .dotted:
        path.move(to: CGPoint(x: 0, y: y))
        path.addLine(to: CGPoint(x: size.width, y: y))
        context.stroke(
          path,
          with: .color(stroke),
          style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 2.5])
        )
      case .double:
        var top = Path()
        top.move(to: CGPoint(x: 0, y: y - 1.5))
        top.addLine(to: CGPoint(x: size.width, y: y - 1.5))
        var bottom = Path()
        bottom.move(to: CGPoint(x: 0, y: y + 1.5))
        bottom.addLine(to: CGPoint(x: size.width, y: y + 1.5))
        context.stroke(top, with: .color(stroke), lineWidth: 1)
        context.stroke(bottom, with: .color(stroke), lineWidth: 1)
      }
    }
  }
}

private struct ToolbarIconButton: View {
  let systemName: String
  let title: LocalizedStringKey
  var showLabel = false
  @Environment(\.toolbarCaptions) private var captions
  private var shows: Bool { showLabel && captions }
  var active = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: 2) {
        Image(systemName: systemName)
          .font(.system(size: 13, weight: active ? .semibold : .regular))
          .frame(width: 32, height: shows ? 24 : 32)
          .background(
            active ? SparkStyle.accent.opacity(0.22) : Color.clear,
            in: RoundedRectangle(cornerRadius: 4))

        if shows {
          Text(title)
            .font(.system(size: 9))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
      }
      .frame(minWidth: 40)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(title)
    .accessibilityLabel(Text(title))
  }
}

private struct ToolbarMenuButton<Label: View, MenuContent: View>: View {
  /// How the button's choices show.
  enum Style {
    /// A popover of rows in the app's look that closes after a choice (Sam, Nov 20: the
    /// toolbar's drop-downs were system menus that didn't match).
    case list
    /// A popover holding a panel of its own, which stays open while it is used.
    case panel
    /// A system menu, for the overflow menu's submenus.
    case systemMenu
  }

  let title: String
  var showLabel = false
  @Environment(\.toolbarCaptions) private var captions
  private var shows: Bool { showLabel && captions }
  var width: CGFloat = 32
  /// Wider than the icon when the caption is a word like "Overflow".
  var titleWidth: CGFloat? = nil
  var style: Style = .list
  @ViewBuilder var menuContent: () -> MenuContent
  @ViewBuilder var label: () -> Label
  @State private var showing = false

  var body: some View {
    Group {
      if style == .systemMenu {
        Menu {
          menuContent()
        } label: {
          face
        }
        .menuStyle(.borderlessButton)
      } else {
        Button {
          showing.toggle()
        } label: {
          face
        }
        .popover(isPresented: $showing, arrowEdge: .bottom) {
          if style == .list {
            ToolbarMenuList(close: { showing = false }) { menuContent() }
          } else {
            menuContent()
              .padding(12)
              .background(SparkStyle.window)
          }
        }
      }
    }
    .buttonStyle(.plain)
    .fixedSize(horizontal: true, vertical: false)
    .help(title)
    .accessibilityLabel(title)
  }

  private var face: some View {
    VStack(spacing: 2) {
      label()
        .frame(width: width, height: shows ? 24 : 32)

      if shows {
        Text(title)
          .font(.system(size: 9))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
          .frame(width: titleWidth ?? max(width, 40))
      }
    }
    .frame(minWidth: 40)
    .contentShape(Rectangle())
    .background(
      RoundedRectangle(cornerRadius: 6)
        .fill(showing ? SparkStyle.accent.opacity(0.14) : Color.clear)
    )
  }
}

/// The rows of a toolbar menu in a popover: buttons as hover-highlighted rows, dividers as
/// hairlines. A choice closes it.
private struct ToolbarMenuList<Content: View>: View {
  let close: () -> Void
  @ViewBuilder var content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      content()
    }
    .buttonStyle(SparkMenuRowStyle(after: close))
    .labelStyle(SparkMenuLabelStyle())
    .padding(6)
    .frame(minWidth: 200, alignment: .leading)
    .background(SparkStyle.window)
  }
}

/// A menu row: the whole width, highlighted in Spark amber under the pointer.
struct SparkMenuRowStyle: ButtonStyle {
  var after: () -> Void = {}

  func makeBody(configuration: Configuration) -> some View {
    Row(configuration: configuration, after: after)
  }

  private struct Row: View {
    let configuration: ButtonStyleConfiguration
    let after: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
      configuration.label
        .font(.system(size: 13))
        .foregroundStyle(isEnabled ? SparkStyle.label : SparkStyle.secondaryLabel.opacity(0.6))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
          RoundedRectangle(cornerRadius: 5)
            .fill(
              hovering && isEnabled
                ? SparkStyle.accent.opacity(configuration.isPressed ? 0.32 : 0.18) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onChange(of: configuration.isPressed) { _, pressed in
          // After the button's own action has run.
          if !pressed, isEnabled { DispatchQueue.main.async(execute: after) }
        }
    }
  }
}

/// A menu row's icon in a fixed column, so the titles line up.
private struct SparkMenuLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 8) {
      configuration.icon
        .frame(width: 16)
        .foregroundStyle(SparkStyle.secondaryLabel)
      configuration.title
    }
  }
}

/// Toolbar › Layout: alignment, wrapping and rotation as pictures rather than menu text, each
/// showing what it does (Sam, Nov 20: "text rotating needs some help visually").
private struct ToolbarLayoutPanel: View {
  @Bindable var viewModel: SpreadsheetViewModel

  private var format: CellFormat { viewModel.selectedFormat }

  private static let rotations: [(title: String, degrees: Int)] = [
    ("None", 0), ("Tilt Up", -45), ("Tilt Down", 45),
    ("Rotate Up", -90), ("Rotate Down", 90), ("Stacked", CellFormat.stackedTextRotation),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      section("Horizontal") {
        HStack(spacing: 6) {
          choice("text.alignleft", "Align Left", format.horizontalAlign == .left) {
            viewModel.setHorizontalAlign(.left)
          }
          choice("text.aligncenter", "Align Center", format.horizontalAlign == .center) {
            viewModel.setHorizontalAlign(.center)
          }
          choice("text.alignright", "Align Right", format.horizontalAlign == .right) {
            viewModel.setHorizontalAlign(.right)
          }
        }
      }
      section("Vertical") {
        HStack(spacing: 6) {
          choice("arrow.up.to.line", "Align Top", format.verticalAlign == .top) {
            viewModel.setVerticalAlign(.top)
          }
          choice("arrow.up.and.down", "Align Middle", format.verticalAlign == .middle) {
            viewModel.setVerticalAlign(.middle)
          }
          choice("arrow.down.to.line", "Align Bottom", format.verticalAlign == .bottom) {
            viewModel.setVerticalAlign(.bottom)
          }
        }
      }
      section("Text") {
        HStack(spacing: 6) {
          ForEach([CellFormat.TextDisplay.overflow, .wrap, .clip], id: \.self) { display in
            pill(display.toolbarTitle, viewModel.uniformTextDisplay == display) {
              viewModel.setTextDisplay(display)
            }
          }
        }
      }
      section(String(localized: "Rotation")) {
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6
        ) {
          ForEach(Self.rotations, id: \.degrees) { item in
            rotationTile(item.title, degrees: item.degrees)
          }
        }
      }
    }
    .frame(width: 252)
  }

  private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 5) {
      Text(title.localized.uppercased())
        .font(.system(size: 10, weight: .semibold))
        .tracking(0.4)
        .foregroundStyle(SparkStyle.secondaryLabel)
      content()
    }
  }

  private func choice(
    _ symbol: String, _ title: String, _ selected: Bool, _ action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14))
        .frame(maxWidth: .infinity)
        .frame(height: 28)
        .foregroundStyle(selected ? SparkStyle.label : SparkStyle.secondaryLabel)
        .background(tileBackground(selected))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(title.localized)
    .accessibilityLabel(title.localized)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func pill(_ title: String, _ selected: Bool, _ action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Text(title.localized)
        .font(.system(size: 12, weight: selected ? .semibold : .regular))
        .frame(maxWidth: .infinity)
        .frame(height: 26)
        .foregroundStyle(selected ? SparkStyle.label : SparkStyle.secondaryLabel)
        .background(tileBackground(selected))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  /// A tile showing "Ab" at the angle it sets.
  private func rotationTile(_ title: String, degrees: Int) -> some View {
    let selected = format.textRotation == degrees
    return Button {
      viewModel.setTextRotation(degrees)
    } label: {
      VStack(spacing: 3) {
        Group {
          if degrees == CellFormat.stackedTextRotation {
            VStack(spacing: -2) {
              Text("A")
              Text("b")
            }
          } else {
            Text("Ab").rotationEffect(.degrees(Double(degrees)))
          }
        }
        .font(.system(size: 13, weight: .semibold))
        .frame(height: 30)
        Text(title.localized)
          .font(.system(size: 10))
          .foregroundStyle(SparkStyle.secondaryLabel)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 5)
      .foregroundStyle(selected ? SparkStyle.label : SparkStyle.secondaryLabel)
      .background(tileBackground(selected))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func tileBackground(_ selected: Bool) -> some View {
    RoundedRectangle(cornerRadius: 6)
      .fill(selected ? SparkStyle.accent.opacity(0.16) : SparkStyle.chrome)
      .overlay(
        RoundedRectangle(cornerRadius: 6)
          .stroke(
            selected ? SparkStyle.accent : SparkStyle.separator, lineWidth: selected ? 1.5 : 1)
      )
  }
}

/// Hides toolbar captions in the narrow layouts, whatever Settings says.
private struct ToolbarCaptionsKey: EnvironmentKey {
  static let defaultValue = true
}

extension EnvironmentValues {
  fileprivate var toolbarCaptions: Bool {
    get { self[ToolbarCaptionsKey.self] }
    set { self[ToolbarCaptionsKey.self] = newValue }
  }
}

/// One layout of the toolbar's row, with or without captions.
private struct ToolbarRow<Content: View>: View {
  let labels: Bool
  @ViewBuilder var content: () -> Content

  var body: some View {
    HStack(spacing: 5) {
      content()
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .foregroundStyle(SparkStyle.label)
    .environment(\.toolbarCaptions, labels)
  }
}

/// Decimals as one control: fewer on the left half, more on the right, one caption.
private struct ToolbarDecimalPair: View {
  var showLabel = false
  let decrease: () -> Void
  let increase: () -> Void
  @Environment(\.toolbarCaptions) private var captions
  private var shows: Bool { showLabel && captions }

  var body: some View {
    VStack(spacing: 2) {
      HStack(spacing: 0) {
        half(left: true, action: decrease).help("Decrease decimals")
        half(left: false, action: increase).help("Increase decimals")
      }
      if shows {
        Text("Decimals")
          .font(.system(size: 9))
          .lineLimit(1)
      }
    }
    .frame(minWidth: 40)
  }

  private func half(left: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 1) {
        if left {
          Image(systemName: "chevron.left").font(.system(size: 7, weight: .bold))
        }
        // `,0` where the region writes decimals with a comma.
        Text(NumberMarks.display.decimal + "0")
          .font(.system(size: 11, weight: .semibold, design: .monospaced))
        if !left {
          Image(systemName: "chevron.right").font(.system(size: 7, weight: .bold))
        }
      }
      .frame(width: 26, height: shows ? 24 : 32)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
