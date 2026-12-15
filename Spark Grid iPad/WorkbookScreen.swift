import PhotosUI
import SparkGridCore
import SwiftUI
import UIKit

/// A workbook on iPad: the formula bar, the grid and the sheet tabs (iPad version, step 2,
/// Nov 23). Return in the formula bar types the entry and moves down, as on the Mac.
struct WorkbookScreen: View {
  @ObservedObject var document: WorkbookDocument
  var canEdit: Bool
  /// The file's name without its extension, for shared copies.
  var fileName: String? = nil
  /// The file's undo manager: its changes mark the file as edited, so it autosaves.
  var undoManager: UndoManager? = nil

  @Environment(\.openURL) private var openURL
  @State private var selection = CellAddress.origin
  /// Read so the screen redraws in a new accent at once.
  @AppStorage(iPadSettings.accentKey) private var accentChoice = iPadSettings.Accent.amber
  /// The other corner of a selected range; nil when one cell is selected.
  @State private var rangeEnd: CellAddress?
  /// Select Blank Cells: the blank ranges besides the one selected, while that one stays.
  @State private var blankSelection: BlankSelection?
  /// The sheet being renamed from its tab's menu, and the name being typed.
  @State private var renamingSheet: Int?
  @State private var renameText = ""
  /// The column whose filter list is open.
  @State private var filterColumn: Int?
  /// Unprotect Sheet: asking for the password, what's typed, and whether it was wrong.
  @State private var unprotecting = false
  @State private var password = ""
  @State private var wrongPassword = false
  /// The note being written for the selected cell.
  @State private var editingNote = false
  @State private var noteText = ""
  /// An entry a validation rule questions, waiting for the answer.
  @State private var validationQuestion: ValidationQuestion?
  @State private var goalSeeking = false
  /// A file made for Share, and the share sheet showing it.
  @State private var exportError: String?
  /// The font families Add Fonts… just loaded (empty when none of the files were fonts).
  @State private var fontsAdded: [String]?
  /// Why Select Blank Cells selected nothing.
  @State private var blankNotice: String?
  /// Find: shown, the text, the matches and which one is selected.
  @State private var finding = false
  @State private var findText = ""
  @State private var matches: [CellAddress] = []
  @State private var matchIndex = 0
  /// Replace: its row shown, the new text, the Mac's options, and the selection Find keeps to.
  @State private var replacing = false
  @State private var replaceText = ""
  @State private var findOptions = FindOptions()
  @State private var findInSelection = false
  @State private var findScopeRange: CellRange?
  /// "Replaced 4 cells" after Replace All, until the search changes or matches come back.
  @State private var replaceMessage: String?
  @FocusState private var findFocused: Bool
  @State private var entry = ""
  @FocusState private var editing: Bool
  /// The formula bar's caret, so Insert Function can put it between the parentheses.
  @State private var entrySelection: TextSelection?
  /// A typing suggestion on show: what was typed, and the entry offered (`TypingSuggestion`).
  @State private var suggestion: (typed: String, entry: String)?
  @State private var insertingFunction = false
  @State private var showingSettings = false
  @State private var protecting = false
  @State private var rangeLockRequest: RangeLockRequest?
  /// The pivot table whose fields are being chosen.
  @State private var editingPivot: SheetPivot?
  /// The pivot `editingPivot` holds when New PivotTable made it and it isn't in the workbook yet.
  @State private var newPivotID: UUID?
  /// The selection Insert › Sparklines… was chosen on.
  @State private var sparklineSelection: CellRange?
  /// The selection Cell Format… was chosen on.
  @State private var formattingCells: CellRange?
  /// The cell Formula Help was opened on.
  @State private var formulaHelpCell: CellAddress?
  @State private var editingDropdown = false
  @State private var editingCustomFormat = false
  /// Sort…: the block being sorted.
  @State private var sortingBlock: CellRange?
  @State private var editingConditionalFormats = false
  /// Insert › Chart…: the range for a new chart; or the chart being edited.
  @State private var chartDraft: ChartDraft?
  /// Format Painter: the format held, painted onto the next selection.
  @State private var paintFormat: CellFormat?
  @State private var goingTo = false
  @State private var splittingColumn: CellRange?
  @State private var removingDuplicates: CellRange?
  @State private var managingNames = false
  @State private var editingLink: CellRange?
  @State private var validating: CellRange?
  /// Insert › Picture: the Photos picker, and the photo chosen in it.
  @State private var pickingPhoto = false
  @State private var photoItem: PhotosPickerItem?
  @State private var pickingPictureFile = false
  @State private var goToText = ""

  struct ChartDraft: Identifiable {
    let id = UUID()
    var range: CellRange
    var existing: SheetChart?
  }
  /// Functions the file calls that Spark Grid can't calculate, for the note when it opens.
  @State private var uncalculated: [UnknownFunctions.Use] = []
  /// The grid has the keyboard: arrows, Tab and Return move, typing starts an entry.
  @FocusState private var gridFocused: Bool
  /// A key typed on the grid started an entry and the formula bar hasn't the keyboard yet;
  /// keys typed meanwhile still belong to the entry.
  @State private var typingStarted = false
  /// The entry began with a key typed on the grid, not in the formula bar.
  @State private var entryFromGrid = false
  /// Return finished a typed entry before the formula bar took the keyboard; when it does,
  /// the keyboard goes back to the grid.
  @State private var focusNoLongerWanted = false

  var body: some View {
    VStack(spacing: 0) {
      if finding {
        findBar
        Divider()
      }
      formulaBar
      Divider()
      if editing, let hint = FunctionPicker.hint(for: entryBeforeCaret) {
        Text(hint)
          .font(.system(.subheadline, design: .monospaced))
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.tail)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 14)
          .padding(.vertical, 6)
          .background(Color.accentColor.opacity(0.08))
          .accessibilityLabel("Arguments: \(hint)")
        Divider()
      }
      if let items = document.dropdownItems(at: selection), canEdit {
        dropdownStrip(items)
        Divider()
      } else if let prompt = document.validationPrompt(at: selection), !editing {
        Text(prompt)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 14)
          .padding(.vertical, 6)
          .background(Color.accentColor.opacity(0.08))
        Divider()
      }
      if let link = document.followableLink(at: selection), !editing {
        linkStrip(link)
        Divider()
      }
      if let note = document.note(at: selection), !editing {
        noteBanner(note)
        Divider()
      }
      if canEdit {
        formatBar
        Divider()
      }
      grid
        .focusable()
        .focusEffectDisabled()
        .focused($gridFocused)
        .onKeyPress(phases: .down) { press in handleKey(press) }
        .ignoresSafeArea(.container, edges: .bottom)
      Divider()
      HStack(spacing: 0) {
        sheetList
        sheetTabs
        numbersBar
      }
      .background(.bar)
    }
    // Find and Replace, ⌥⌘F as on the Mac; kept off the toolbar, where it took a slot.
    .background {
      Button("Find and Replace") { startFind(replace: true) }
        .keyboardShortcut("f", modifiers: [.command, .option])
        .opacity(0)
        .accessibilityHidden(true)
    }
    .onAppear {
      entry = document.editText(at: selection)
      gridFocused = true
    }
    .onChange(of: editing) { _, nowEditing in
      guard nowEditing else { return }
      typingStarted = false
      if focusNoLongerWanted {
        focusNoLongerWanted = false
        editing = false
        gridFocused = true
      }
    }
    // Starting a range from the cell being typed in enters the typing first, as a click does.
    .onChange(of: rangeEnd) { _, end in
      if end != nil { enterTyping() }
    }
    .onChange(of: rangeEnd) { _, _ in
      applyPaint()
      if blankSelection?.primary != selectedRange { blankSelection = nil }
    }
    .onChange(of: selection) { _, address in
      applyPaint()
      if blankSelection?.primary != selectedRange { blankSelection = nil }
      entry = document.editText(at: address)
    }
    .onChange(of: document.workbook.activeSheetIndex) { _, _ in
      // Find looks at the sheet in front: a new sheet is searched again.
      if finding { runFind() }
    }
    .onChange(of: document.revision) { _, _ in
      if !editing { entry = document.editText(at: selection) }
      // Any change (a replace, Undo, typing) can add or remove matches; the selection stays.
      if finding {
        refreshMatches()
        // After Undo the matches are back, and "Replaced 3 cells" no longer holds.
        if !matches.isEmpty { replaceMessage = nil }
      }
    }
    .alert(
      "Rename Sheet",
      isPresented: Binding(
        get: { renamingSheet != nil }, set: { if !$0 { renamingSheet = nil } })
    ) {
      TextField("Name", text: $renameText)
      Button("Cancel", role: .cancel) { renamingSheet = nil }
      Button("Rename") {
        if let index = renamingSheet {
          document.renameSheet(at: index, to: renameText, undoManager: undoManager)
        }
        renamingSheet = nil
      }
    }
    .sheet(
      isPresented: Binding(
        get: { filterColumn != nil }, set: { if !$0 { filterColumn = nil } })
    ) {
      if let col = filterColumn, let filter = document.filter {
        let header = document.displayText(at: CellAddress(row: filter.headerRow, col: col))
        FilterSheet(
          columnName: header.isEmpty
            ? String(localized: "Column \(A1Notation.columnLabel(for: col))") : header,
          values: document.filterValues(column: col),
          selected: filter.selectedValuesByColumn[col],
          onApply: { values in
            document.setFilterValues(column: col, values: values, undoManager: undoManager)
          },
          onSort: { ascending in
            let n = filter.range.normalized
            document.sort(
              CellRange(
                start: CellAddress(row: n.minRow, col: n.minCol),
                end: CellAddress(row: n.maxRow, col: n.maxCol)),
              byColumn: col, ascending: ascending, undoManager: undoManager)
          }
        )
        .presentationDetents([.medium, .large])
      }
    }
    .alert(
      "Can't Change This",
      isPresented: Binding(
        get: { document.notice != nil }, set: { if !$0 { document.notice = nil } })
    ) {
      if document.isSheetProtected {
        Button("Unprotect Sheet…") {
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { startUnprotect() }
        }
      }
      Button("OK", role: .cancel) {}
    } message: {
      Text(document.notice ?? "")
    }
    .sheet(isPresented: $editingNote) {
      NavigationStack {
        FocusedTextView(text: $noteText)
          .padding()
          .navigationBarBackButtonHidden(true)
          .navigationTitle("Note on \(selection.a1)")
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Cancel") { editingNote = false }
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") {
                document.setNote(noteText, at: selection, undoManager: undoManager)
                editingNote = false
              }
            }
            if document.note(at: selection) != nil {
              ToolbarItem(placement: .destructiveAction) {
                Button("Delete Note", role: .destructive) {
                  document.setNote("", at: selection, undoManager: undoManager)
                  editingNote = false
                }
              }
            }
          }
      }
      .presentationDetents([.medium])
    }
    .alert(
      validationQuestion?.title ?? "",
      isPresented: Binding(
        get: { validationQuestion != nil }, set: { if !$0 { validationQuestion = nil } }),
      presenting: validationQuestion
    ) { question in
      Button(question.keepTitle) {
        if question.cancelTitle == nil {
          // Stop: the entry is refused; the cell keeps what it had.
          entry = document.editText(at: question.address)
        } else {
          selection = question.address
          entry = question.entry
          commit(moveDown: question.moveDown, checked: true)
        }
        validationQuestion = nil
      }
      if let cancel = question.cancelTitle {
        Button(cancel, role: .cancel) {
          entry = document.editText(at: question.address)
          validationQuestion = nil
        }
      }
    } message: { question in
      Text(question.message)
    }
    .sheet(isPresented: $showingSettings) { SettingsView() }
    .alert("Go To", isPresented: $goingTo) {
      TextField("B12, A1:C9, Sales!B2 or a name", text: $goToText)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("Cancel", role: .cancel) {}
      Button("Go") { goTo(goToText) }
    }
    .modifier(ToolSheets(screen: self))
    .modifier(RatingPromptOnOpen(hasContent: !document.workbook.isEffectivelyEmpty))
    .sheet(isPresented: $editingCustomFormat) {
      let format = document.format(at: selection)
      CustomFormatView(
        currentCode: format.numberFormat == .general && format.formatCode == nil
          ? "" : format.viewerFormatCode,
        sample: document.value(at: selection)
      ) { code in
        // As the Mac's setFormatCode: empty or General goes back to General.
        document.updateFormat(
          selectedRanges, actionName: "Number Format", undoManager: undoManager
        ) { _, format in
          let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
          format.decimalPlaces = nil
          if trimmed.isEmpty || trimmed.caseInsensitiveCompare("General") == .orderedSame {
            format.numberFormat = .general
            format.formatCode = nil
          } else {
            format.formatCode = trimmed
            format.numberFormat = ExcelFormatCode.numberFormatKind(for: trimmed)
          }
        }
      }
    }
    .modifier(
      RangeLockSheets(document: document, request: $rangeLockRequest, undoManager: undoManager)
    )
    .sheet(isPresented: $protecting) {
      ProtectSheetView(sheetName: document.activeSheet.name) { password, allowing in
        document.protectSheet(password: password, allowing: allowing, undoManager: undoManager)
      }
    }
    .alert(
      "Formulas Spark Grid Can't Calculate",
      isPresented: Binding(get: { !uncalculated.isEmpty }, set: { if !$0 { uncalculated = [] } })
    ) {
      if let first = uncalculated.first {
        Button("Show \(first.address.a1)") { showUse(first) }
      }
      Button("Don't Tell Me Again") { iPadSettings.warnsAboutUncalculatedFormulas = false }
      Button("OK", role: .cancel) {}
    } message: {
      Text(uncalculatedMessage)
    }
    .task { await checkForUncalculatedFormulas() }
    .sheet(isPresented: $insertingFunction) {
      FunctionPicker { name in insertFunction(name) }
    }
    .sheet(isPresented: $goalSeeking) {
      GoalSeekView(
        document: document, undoManager: undoManager, onKeep: { place in show(place) },
        setCell: selection.a1
      )
      .presentationDetents([.medium, .large])
    }
    .alert(
      "Couldn't Make the File",
      isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(exportError ?? "")
    }
    .modifier(FontsAddedAlert(families: $fontsAdded))
    .modifier(MessageAlert(title: "No Blank Cells Selected", message: $blankNotice))
    .alert("Unprotect Sheet", isPresented: $unprotecting) {
      SecureField("Password", text: $password).sheetPasswordField()
      Button("Cancel", role: .cancel) {}
      Button("Unprotect") {
        if !document.unprotectSheet(password: password, undoManager: undoManager) {
          wrongPassword = true
        }
      }
    } message: {
      Text("Type the password the sheet was protected with.")
    }
    .alert("That password isn't right", isPresented: $wrongPassword) {
      // After this alert has gone: presented while it was closing, the password prompt didn't
      // take the keyboard and typing went to the formula bar.
      Button("Try Again") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { startUnprotect() }
      }
      Button("Cancel", role: .cancel) {}
    }
    .toolbar {
      // The Mac's menu bar, as named menus across the empty top of the screen (Sam, Nov 24:
      // "We have the whole area up there to use").
      ToolbarItemGroup(placement: .secondaryAction) {
        if canEdit {
          editMenu
          insertMenu
          dataMenu
          sheetMenu
        }
      }
      ToolbarItemGroup(placement: .primaryAction) {
        if document.isSheetProtected {
          Button("Unprotect Sheet", systemImage: "lock.fill") { startUnprotect() }
        }
        // Tapped again, it closes Find, as a toggle (Sam, Nov 24).
        Button("Find", systemImage: "magnifyingglass") {
          if finding { endFind() } else { startFind() }
        }
        .keyboardShortcut("f", modifiers: .command)
        .foregroundStyle(finding ? SparkColors.amberOnLight : Color.primary)
        shareMenu
        Button("Settings", systemImage: "gearshape") { showingSettings = true }
          .keyboardShortcut(",", modifiers: .command)
        Button("Undo", systemImage: "arrow.uturn.backward") { undoManager?.undo() }
          .keyboardShortcut("z", modifiers: .command)
          .disabled(!(undoManager?.canUndo ?? false))
        Button("Redo", systemImage: "arrow.uturn.forward") { undoManager?.redo() }
          .keyboardShortcut("z", modifiers: [.command, .shift])
          .disabled(!(undoManager?.canRedo ?? false))
      }
    }
  }

  private func chartMenu(_ id: Int) -> UIMenu? {
    guard canEdit, let found = document.nativeChart(placementID: id) else { return nil }
    let edit = UIAction(title: "Edit Chart…", image: UIImage(systemName: "slider.horizontal.3")) {
      _ in
      chartDraft = ChartDraft(range: found.chart.dataRange, existing: found.chart)
    }
    let delete = UIAction(
      title: "Delete Chart", image: UIImage(systemName: "trash"), attributes: .destructive
    ) { _ in
      document.removeChart(id: found.chart.id, undoManager: undoManager)
    }
    return UIMenu(children: [edit, delete])
  }

  /// Format Painter: the held format goes onto the cells just selected, once.
  private func applyPaint() {
    guard let format = paintFormat else { return }
    // Wait for a drag to finish choosing its range before painting it.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
      guard paintFormat != nil else { return }
      paintFormat = nil
      document.updateFormat(selectedRange, actionName: "Format Painter", undoManager: undoManager) {
        cellFormat in
        let locked = cellFormat.locked
        cellFormat = format
        cellFormat.locked = locked
      }
    }
  }

  /// As the Mac's Edit menu.
  private var editMenu: some View {
    Menu {
      Button("Select All", systemImage: "selection.pin.in.out") {
        enterTyping()
        let bounds = document.activeSheet.populatedBounds?.normalized
        selection = .origin
        rangeEnd = CellAddress(row: max(bounds?.maxRow ?? 0, 0), col: max(bounds?.maxCol ?? 0, 0))
      }
      .keyboardShortcut("a", modifiers: .command)
      Button("Select Blank Cells", systemImage: "square.dashed") {
        enterTyping()
        selectBlankCells()
      }
      Button("Go To…", systemImage: "arrow.right.circle") {
        enterTyping()
        goToText = ""
        goingTo = true
      }
      .keyboardShortcut("g", modifiers: [.command, .control])
      Divider()
      Button("Convert to Values", systemImage: "number") {
        enterTyping()
        document.convertToValues(selectedRange, undoManager: undoManager)
      }
      Menu("Clear", systemImage: "eraser") {
        Button("Clear Contents") { perform(.clear) }
        Button("Clear Formats") {
          enterTyping()
          document.clearFormats(selectedRanges, undoManager: undoManager)
        }
        Button("Clear All", role: .destructive) {
          enterTyping()
          document.clearAll(selectedRanges, undoManager: undoManager)
        }
      }
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "pencil.and.list.clipboard")
        Text("Edit")
      }
      .fixedSize()
    }
  }

  /// As the Mac's Edit › Select Blank Cells: the blank cells in the selection, or in the part
  /// of the sheet in use when one cell is selected. The first is the active cell, so typing
  /// fills it; Clear, formats and Delete Rows reach them all.
  private func selectBlankCells() {
    let result = BlankCells.find(in: selectedRanges, of: document.activeSheet)
    guard case .ranges(let ranges) = result, let first = ranges.first?.normalized else {
      blankNotice = result.message
      return
    }
    selection = CellAddress(row: first.minRow, col: first.minCol)
    let end = CellAddress(row: first.maxRow, col: first.maxCol)
    rangeEnd = end == selection ? nil : end
    blankSelection = BlankSelection(
      primary: CellRange(start: selection, end: rangeEnd ?? selection),
      others: Array(ranges.dropFirst()))
  }

  private func goTo(_ text: String) {
    guard let target = document.goToTarget(text) else {
      document.notice = String(localized: "There's no cell, range or name called \(text).")
      return
    }
    if target.sheet != document.workbook.activeSheetIndex { showSheet(target.sheet) }
    let n = target.range.normalized
    selection = CellAddress(row: n.minRow, col: n.minCol)
    rangeEnd =
      n.minRow == n.maxRow && n.minCol == n.maxCol ? nil : CellAddress(row: n.maxRow, col: n.maxCol)
  }

  private func pictureMenu(_ id: UUID) -> UIMenu? {
    guard canEdit else { return nil }
    return UIMenu(children: [
      UIAction(
        title: String(localized: "Bigger"), image: UIImage(systemName: "plus.magnifyingglass")
      ) { _ in
        document.resizePicture(id, by: 1.25, undoManager: undoManager)
      },
      UIAction(
        title: String(localized: "Smaller"), image: UIImage(systemName: "minus.magnifyingglass")
      ) { _ in
        document.resizePicture(id, by: 0.8, undoManager: undoManager)
      },
      UIAction(
        title: "Delete Picture", image: UIImage(systemName: "trash"), attributes: .destructive
      ) { _ in
        document.deletePicture(id, undoManager: undoManager)
      },
    ])
  }

  private func startChart() {
    enterTyping()
    let range =
      rangeEnd == nil
      ? document.contiguousRegion(around: selection) ?? selectedRange : selectedRange
    guard range.start != range.end else {
      document.notice = String(
        localized: "Select the cells to plot, with their labels, then choose Chart.")
      return
    }
    chartDraft = ChartDraft(range: range, existing: nil)
  }

  private func startSort() {
    enterTyping()
    sortingBlock = document.sortBlock(selectedRange)
  }

  private func endFind() {
    finding = false
    replacing = false
    gridFocused = true
  }

  /// The grid, wired to the selection (kept apart so the body type-checks in time).
  private var grid: some View {
    GridView(
      document: document, selection: tapSelection, rangeEnd: $rangeEnd, otherRanges: otherRanges,
      onEdit: { if canEdit { editing = true } },
      onTap: { if !editing { gridFocused = true } },
      onMenu: { action in perform(action) },
      canEdit: canEdit,
      onResize: { isColumn, index, size, final in
        document.beginLayoutDrag()
        if isColumn {
          document.setColumnWidth(index, to: size, final: final, undoManager: undoManager)
        } else {
          document.setRowHeight(index, to: size, final: final, undoManager: undoManager)
        }
      },
      onFilterButton: { col in filterColumn = col },
      onUnhideRun: { isColumn, index in
        guard canEdit else { return }
        enterTyping()
        document.unhideRun(isColumn ? .columns : .rows, containing: index, undoManager: undoManager)
      },
      onToggleGroup: { isColumn, index in
        guard canEdit else { return }
        enterTyping()
        let axis: WorkbookDocument.HideAxis = isColumn ? .columns : .rows
        if let group = document.outlineButtons(axis)[index] {
          document.toggle(group, axis, undoManager: undoManager)
        }
      },
      onFill: { source, end in
        guard canEdit else { return }
        enterTyping()
        if let filled = document.fillSeries(source, to: end, undoManager: undoManager) {
          let n = filled.normalized
          selection = CellAddress(row: n.minRow, col: n.minCol)
          rangeEnd = CellAddress(row: n.maxRow, col: n.maxCol)
        }
      },
      chartMenu: { id in chartMenu(id) },
      pictureMenu: { id in pictureMenu(id) },
      onMovePicture: { id, cell, offset in
        document.movePicture(id, to: cell, offset: offset, undoManager: undoManager)
      }
    )
  }

  /// The format bar, wired to the selection (kept apart so the body type-checks in time).
  private var formatBar: some View {
    formatBarContent
      .sheet(isPresented: $editingConditionalFormats) {
        ConditionalFormatView(range: selectedRange, rules: document.activeSheet.conditionalFormats)
        { rules, name in
          document.setConditionalFormats(rules, actionName: name, undoManager: undoManager)
        }
      }
  }

  private var formatBarContent: some View {
    FormatBar(
      format: document.format(at: selection),
      apply: { name, mutate in
        enterTyping()
        document.updateFormat(selectedRanges, actionName: name, undoManager: undoManager) {
          mutate(&$1)
        }
      },
      applyBorders: { preset in
        enterTyping()
        document.applyBorders(preset, to: selectedRange, undoManager: undoManager)
      },
      isMerged: document.hasMerge(in: selectedRange),
      canMerge: rangeEnd != nil,
      merge: { merging in
        enterTyping()
        if merging {
          document.merge(selectedRange, undoManager: undoManager)
        } else {
          document.unmerge(selectedRange, undoManager: undoManager)
        }
      },
      filterOn: document.filter != nil,
      perform: { action in perform(action) },
      autoSum: { function in
        enterTyping()
        if let place = document.autoSum(function, over: selectedRange, undoManager: undoManager) {
          show(place)
        }
      },
      customFormat: {
        enterTyping()
        editingCustomFormat = true
      },
      mergeAxis: { axis in
        enterTyping()
        document.merge(selectedRange, axis: axis, undoManager: undoManager)
      },
      painting: paintFormat != nil,
      formatPainter: {
        enterTyping()
        paintFormat = paintFormat == nil ? document.format(at: selection) : nil
      },
      conditionalFormatting: {
        enterTyping()
        editingConditionalFormats = true
      },
      clearFormats: {
        enterTyping()
        document.updateFormat(selectedRanges, actionName: "Clear Formats", undoManager: undoManager)
        { _, format in
          // Keeps whether the cells are locked, which protection uses.
          let locked = format.locked
          format = CellFormat()
          format.locked = locked
        }
      },
      formatCells: {
        enterTyping()
        formattingCells = selectedRange
      },
      addFonts: {
        // Files through UIKit: SwiftUI's importer here never opened beside the picture one.
        FilesPicker.present(types: [.font], multiple: true) { urls in
          fontsAdded = ImportedFonts.add(urls)
        }
      })
  }

  /// As the Mac's Insert menu.
  private var insertMenu: some View {
    Menu {
      Button("Function…", systemImage: "function") { insertingFunction = true }
      Button("Formula Help…", systemImage: "sparkles") {
        enterTyping()
        formulaHelpCell = selection
      }
      Menu("AutoSum", systemImage: "sum") {
        ForEach(WorkbookDocument.AutoSumFunction.allCases, id: \.self) { function in
          Button(function.title) {
            enterTyping()
            if let place = document.autoSum(
              function, over: selectedRange, undoManager: undoManager)
            {
              show(place)
            }
          }
        }
      }
      Button(
        document.note(at: selection) == nil ? "Note" : "Edit Note", systemImage: "note.text"
      ) {
        perform(.note)
      }
      Button("Chart…", systemImage: "chart.bar.xaxis") { startChart() }
      Button("Sparklines…", systemImage: "chart.line.uptrend.xyaxis") {
        enterTyping()
        sparklineSelection = selectedRange
      }
      if document.hasSparklines(in: selectedRange) {
        Button("Clear Sparklines", systemImage: "xmark.square") {
          document.clearSparklines(in: selectedRange, undoManager: undoManager)
        }
      }
      Menu("Picture", systemImage: "photo") {
        Button("From Photos…", systemImage: "photo.on.rectangle") {
          enterTyping()
          pickingPhoto = true
        }
        Button("From Files…", systemImage: "folder") {
          enterTyping()
          pickingPictureFile = true
        }
      }
      Button(
        document.hyperlink(at: selection) == nil ? "Link…" : "Edit Link…", systemImage: "link"
      ) {
        enterTyping()
        editingLink = selectedRange
      }
      .keyboardShortcut("k", modifiers: .command)
      Button("Names…", systemImage: "character.textbox") {
        enterTyping()
        managingNames = true
      }
      tableMenu
      Divider()
      Button("Rows Above", systemImage: "arrow.up.to.line") { perform(.insertRows) }
      Button("Columns Left", systemImage: "arrow.left.to.line") { perform(.insertColumns) }
      Button("Sheet", systemImage: "plus.rectangle.on.rectangle") {
        document.addSheet(undoManager: undoManager)
        selection = .origin
      }
    } label: {
      // Icon and name: the toolbar shows a plain Label as its icon only.
      HStack(spacing: 6) {
        Image(systemName: "plus.square")
        Text("Insert")
      }
      .fixedSize()
    }
  }

  /// Create Table, or the table's style and Remove Table; and banded rows without a table.
  @ViewBuilder private var tableMenu: some View {
    if let index = document.tableIndex(containing: selection) {
      Menu("Table", systemImage: "tablecells") {
        Picker(
          "Table Style",
          selection: Binding(
            get: { document.tableStyleName(at: index) ?? "" },
            set: { document.setTableStyle($0, at: index, undoManager: undoManager) })
        ) {
          ForEach(SheetTables.styles, id: \.name) { style in Text(style.title).tag(style.name) }
        }
        Button("Remove Table", systemImage: "tablecells.badge.ellipsis", role: .destructive) {
          document.removeTable(at: index, undoManager: undoManager)
        }
      }
    } else {
      Button("Table", systemImage: "tablecells") {
        enterTyping()
        if !document.createTable(selectedRange, undoManager: undoManager) {
          document.notice =
            String(
              localized:
                "Select a block with a header row and at least one row under it, outside other tables."
            )
        }
      }
      Menu("Alternating Row Colors", systemImage: "rectangle.grid.1x2") {
        ForEach(Self.bandColors, id: \.name) { band in
          Button("\(band.name) (with header)") {
            enterTyping()
            document.alternateRows(
              selectedRange, color: band.color, header: true, undoManager: undoManager)
          }
          Button("\(band.name) (no header)") {
            enterTyping()
            document.alternateRows(
              selectedRange, color: band.color, header: false, undoManager: undoManager)
          }
        }
      }
    }
  }

  /// The Mac's banding colors.
  static let bandColors: [(name: String, color: CodableColor)] = [
    ("Light Blue", CodableColor(red: 0.84, green: 0.9, blue: 1, alpha: 1)),
    ("Light Gray", CodableColor(red: 0.93, green: 0.93, blue: 0.94, alpha: 1)),
  ]

  /// As the Mac's Data menu.
  private var dataMenu: some View {
    Menu {
      Button("Sort A to Z", systemImage: "arrow.up") { perform(.sortAscending) }
      Button("Sort Z to A", systemImage: "arrow.down") { perform(.sortDescending) }
      Button("Sort…", systemImage: "arrow.up.arrow.down") { startSort() }
      if document.filter == nil {
        Button("Create a Filter", systemImage: "line.3.horizontal.decrease") {
          perform(.createFilter)
        }
      } else {
        Button("Clear Filter", systemImage: "line.3.horizontal.decrease") {
          perform(.removeFilter)
        }
      }
      Divider()
      Button(
        document.dropdownSource(at: selection) == nil
          ? "Dropdown List…" : "Edit Dropdown List…",
        systemImage: "list.bullet.rectangle"
      ) {
        enterTyping()
        editingDropdown = true
      }
      Button("Data Validation…", systemImage: "checkmark.shield") {
        enterTyping()
        validating = selectedRange
      }
      Button("Text to Columns…", systemImage: "rectangle.split.3x1") {
        enterTyping()
        if let source = document.textToColumnsSource(selectedRange) {
          splittingColumn = source
        } else {
          document.notice = String(localized: "Select one column of text to split.")
        }
      }
      Button("Remove Duplicates…", systemImage: "square.on.square.dashed") {
        enterTyping()
        removingDuplicates = document.sortBlock(selectedRange)
      }
      Button("Goal Seek…", systemImage: "scope") {
        enterTyping()
        goalSeeking = true
      }
      pivotItems
    } label: {
      // Icon and name: the toolbar shows a plain Label as its icon only.
      HStack(spacing: 6) {
        Image(systemName: "tablecells")
        Text("Data")
      }
      .fixedSize()
    }
  }

  /// As the Mac's Sheet menu: freeze panes and protection.
  private var sheetMenu: some View {
    Menu {
      Menu("Freeze", systemImage: "snowflake") {
        Button("Freeze Panes at \(selection.a1)") {
          document.freeze(at: selection, undoManager: undoManager)
        }
        .disabled(selection == .origin)
        Button("Freeze Top Row") {
          document.freeze(at: CellAddress(row: 1, col: 0), undoManager: undoManager)
        }
        Button("Freeze First Column") {
          document.freeze(at: CellAddress(row: 0, col: 1), undoManager: undoManager)
        }
        Button("Unfreeze") { document.freeze(at: .origin, undoManager: undoManager) }
          .disabled(
            document.activeSheet.frozenRows == 0 && document.activeSheet.frozenColumns == 0)
      }
      Toggle(
        "Gridlines",
        systemImage: "grid",
        isOn: Binding(
          get: { !document.activeSheet.fileExtras.hidesGridlines },
          set: { _ in document.toggleGridlines(undoManager: undoManager) }))
      groupMenu
      pageLayoutMenu
      protectionMenu
    } label: {
      // Icon and name: the toolbar shows a plain Label as its icon only.
      HStack(spacing: 6) {
        Image(systemName: "rectangle.split.3x3")
        Text("Sheet")
      }
      .fixedSize()
    }
  }

  /// Print area and page breaks, as the Mac's File › Print Area and Sheet › page breaks; Print
  /// and PDF follow them, and other apps print the same pages.
  private var pageLayoutMenu: some View {
    Menu("Page Layout", systemImage: "doc.text") {
      Button("Set Print Area to \(selectionName)") {
        document.setPrintArea(selectedRange, undoManager: undoManager)
      }
      Button("Clear Print Area") { document.clearPrintArea(undoManager: undoManager) }
        .disabled(document.printArea == nil)
      Divider()
      Button(rowsToRepeatTitle) {
        document.setRowsToRepeat(selectedRange, undoManager: undoManager)
      }
      Button("Clear Rows to Repeat") { document.clearRowsToRepeat(undoManager: undoManager) }
        .disabled(document.printTitleRows == nil)
      Divider()
      Button("Insert Page Break") {
        document.insertPageBreak(selectedRange, undoManager: undoManager)
      }
      .disabled(!document.canInsertPageBreak(selectedRange))
      Button("Remove Page Break") {
        document.removePageBreak(at: selection, undoManager: undoManager)
      }
      .disabled(!document.canRemovePageBreak(at: selection))
      Button("Reset All Page Breaks") { document.resetAllPageBreaks(undoManager: undoManager) }
        .disabled(!document.hasPageBreaks)
    }
    .disabled(!canEdit)
  }

  /// "Repeat Rows 1–2 on Each Page", for the selected rows.
  private var rowsToRepeatTitle: String {
    let n = selectedRange.normalized
    if n.minRow == n.maxRow { return String(localized: "Repeat Row \(n.minRow + 1) on Each Page") }
    return String(localized: "Repeat Rows \(n.minRow + 1)–\(n.maxRow + 1) on Each Page")
  }

  /// PivotTable items, as the Mac's Data menu has them.
  @ViewBuilder
  private var pivotItems: some View {
    Section {
      Button("New PivotTable…", systemImage: "tablecells.badge.ellipsis") { startPivot() }
      if document.hasPivots {
        if !document.activeSheet.fileExtras.sparkPivots.isEmpty {
          Button("Edit PivotTable…", systemImage: "slider.horizontal.3") {
            enterTyping()
            editingPivot = document.pivot(at: selection)
          }
        }
        Button("Refresh PivotTables", systemImage: "arrow.clockwise") {
          enterTyping()
          let skipped = document.refreshPivots(undoManager: undoManager)
          if !skipped.isEmpty {
            document.notice =
              String(
                localized:
                  "Spark Grid left \(skipped.count == 1 ? String(localized: "this pivot table") : String(localized: "these pivot tables")) as the file drew \(skipped.count == 1 ? String(localized: "it") : String(localized: "them")), because "
              )
              + skipped.joined(separator: "; ") + "."
          }
        }
        if let pivot = document.pivot(at: selection), let range = document.pivotChartRange(pivot) {
          Button("PivotChart…", systemImage: "chart.bar") {
            enterTyping()
            chartDraft = ChartDraft(range: range, existing: nil)
          }
        }
      }
    }
    .disabled(!canEdit)
  }

  private func startPivot() {
    enterTyping()
    guard let source = document.newPivotSource(selectedRange) else {
      document.notice =
        String(
          localized:
            "Select the data to summarize, with a header row and at least one row under it, then choose New PivotTable."
        )
      return
    }
    let pivot = document.newPivot(from: source)
    newPivotID = pivot.id
    editingPivot = pivot
  }

  /// Sheet › Group, as the Mac's: group the selected rows or columns, fold the group at the
  /// selection, and the level buttons. The +/− buttons in the headers fold one group.
  private var groupMenu: some View {
    Menu("Group", systemImage: "list.bullet.indent") {
      Button("Group Rows") { document.group(.rows, selectedRange, undoManager: undoManager) }
        .disabled(!canEdit || !document.canGroup(.rows, selectedRange))
      Button("Group Columns") { document.group(.columns, selectedRange, undoManager: undoManager) }
        .disabled(!canEdit || !document.canGroup(.columns, selectedRange))
      Button("Ungroup Rows") { document.ungroup(.rows, selectedRange, undoManager: undoManager) }
        .disabled(!canEdit || !document.canUngroup(.rows, selectedRange))
      Button("Ungroup Columns") {
        document.ungroup(.columns, selectedRange, undoManager: undoManager)
      }
      .disabled(!canEdit || !document.canUngroup(.columns, selectedRange))
      groupLevels(.rows)
      groupLevels(.columns)
    }
  }

  @ViewBuilder
  private func groupLevels(_ axis: WorkbookDocument.HideAxis) -> some View {
    let depth = document.outlineDepth(axis)
    if depth > 0 {
      Section(axis == .rows ? "Row Groups" : "Column Groups") {
        if let group = document.outlineGroup(at: selection, axis) {
          Button(document.isCollapsed(group, axis) ? "Expand Group" : "Collapse Group") {
            document.toggle(group, axis, undoManager: undoManager)
          }
        }
        ForEach(1...(depth + 1), id: \.self) { level in
          Button(level > depth ? "Show All" : "Show Level \(level)") {
            document.showOutlineLevel(level, axis, undoManager: undoManager)
          }
        }
      }
      .disabled(!canEdit)
    }
  }

  private var shareMenu: some View {
    Menu("Share a Copy", systemImage: "square.and.arrow.up") {
      Section {
        Button("Print This Sheet…", systemImage: "printer") {
          enterTyping()
          WorkbookPrinting.print(document, name: shareName, wholeWorkbook: false)
        }
        .keyboardShortcut("p", modifiers: .command)
        Button("Print Workbook…", systemImage: "printer.filled.and.paper") {
          enterTyping()
          WorkbookPrinting.print(document, name: shareName, wholeWorkbook: true)
        }
      }
      Section {
        Button("PDF, This Sheet", systemImage: "doc.richtext") { sharePDF(wholeWorkbook: false) }
        Button("PDF, Workbook", systemImage: "doc.richtext") { sharePDF(wholeWorkbook: true) }
      }
      Section("A Copy As") {
        ForEach(WorkbookDocument.ExportKind.allCases) { kind in
          Button(kind.title) { share(kind) }
        }
      }
    }
  }

  // MARK: - Functions it can't calculate (the Mac's note, Nov 20)

  /// Looks for them off the main thread once the file is open, as the Mac does.
  private func checkForUncalculatedFormulas() async {
    guard iPadSettings.warnsAboutUncalculatedFormulas else { return }
    let workbook = document.workbook
    let uses = await Task.detached(priority: .utility) { UnknownFunctions.uses(in: workbook) }.value
    uncalculated = uses
  }

  private var uncalculatedMessage: String {
    let names = uncalculated.prefix(6).map { use in
      use.cells == 1 ? use.name : String(localized: "\(use.name) (\(use.cells) cells)")
    }
    let more =
      uncalculated.count > 6 ? String(localized: ", and \(uncalculated.count - 6) more") : ""
    return String(localized: "This file uses ") + names.joined(separator: ", ") + more
      + String(
        localized:
          ". Those cells keep the results saved in the file, and saving keeps their formulas for the app that made it."
      )
  }

  private func showUse(_ use: UnknownFunctions.Use) {
    if let index = document.workbook.sheets.firstIndex(where: { $0.name == use.sheet }),
      index != document.workbook.activeSheetIndex
    {
      showSheet(index)
    }
    show(use.address)
  }

  /// Protect or unprotect the sheet, and lock or unlock the selected cells (which a protected
  /// sheet then keeps or lets typing into), as the Mac's Sheet and Format menus.
  private var protectionMenu: some View {
    Menu("Protection", systemImage: "lock") {
      if document.isSheetProtected {
        Button("Unprotect Sheet…", systemImage: "lock.open") { startUnprotect() }
      } else {
        Button("Protect Sheet…", systemImage: "lock") {
          enterTyping()
          protecting = true
        }
        let locked = document.locked(in: selectedRange)
        if locked != false {
          Button("Unlock Selected Cells", systemImage: "lock.open") { setLocked(false) }
        }
        if locked != true {
          Button("Lock Selected Cells", systemImage: "lock") { setLocked(true) }
        }
      }
      rangeProtectionItems
    }
  }

  /// Range locks and edit ranges, as the Mac's Sheet menu has them.
  @ViewBuilder
  private var rangeProtectionItems: some View {
    let locks = document.rangeLocks(touching: selectedRange)
    let editRanges = document.editRanges(touching: selectedRange)
    Section {
      if locks.isEmpty {
        Button("Lock Range \(selectionName)…", systemImage: "lock.rectangle") {
          enterTyping()
          rangeLockRequest = .lock(selectedRange)
        }
      }
      ForEach(locks) { lock in
        Button("Remove Range Lock \(lock.name)…", systemImage: "lock.open") {
          enterTyping()
          rangeLockRequest = .removeLock(lock)
        }
      }
    }
    Section {
      if document.isSheetProtected {
        ForEach(editRanges.filter { !document.isOpen($0) }, id: \.name) { range in
          Button("Unlock Edit Range \(range.name)…", systemImage: "key") {
            enterTyping()
            rangeLockRequest = .unlockEditRange(range)
          }
        }
      } else {
        Button("Allow Edit Range \(selectionName)…", systemImage: "pencil.and.outline") {
          enterTyping()
          rangeLockRequest = .editRange(selectedRange)
        }
        ForEach(editRanges, id: \.name) { range in
          Button("Remove Edit Range \(range.name)", systemImage: "minus.circle") {
            document.removeEditRange(named: range.name, undoManager: undoManager)
          }
        }
      }
    }
  }

  private func setLocked(_ locked: Bool) {
    enterTyping()
    document.updateFormat(
      selectedRange, actionName: locked ? "Lock Cells" : "Unlock Cells", undoManager: undoManager
    ) { $0.locked = locked }
  }

  /// The formula bar's text up to the caret, for the arguments hint. The caret can still be from
  /// the text before an entry was made (it crashed reading past the end, Nov 23), so it counts
  /// only while it lies inside the text now.
  private var entryBeforeCaret: String {
    guard let selection = entrySelection, case .selection(let range) = selection.indices,
      range.lowerBound <= entry.endIndex
    else { return entry }
    return String(entry[..<range.lowerBound])
  }

  /// Puts `=NAME()` in the formula bar with the caret between the parentheses, as the Mac's
  /// Insert Function does; the arguments show under the bar while it's typed.
  private func insertFunction(_ name: String) {
    guard canEdit, let insertion = FormulaFunctionCatalog.insertion(for: name) else { return }
    entry = insertion.text
    entryFromGrid = false
    typingStarted = true
    Task { @MainActor in
      // The picker's sheet has to be gone before the formula bar can take the keyboard.
      try? await Task.sleep(for: .milliseconds(450))
      editing = true
      try? await Task.sleep(for: .milliseconds(50))
      let caret =
        entry.utf16.count >= insertion.caretUTF16
        ? String.Index(utf16Offset: insertion.caretUTF16, in: entry) : entry.endIndex
      entrySelection = TextSelection(insertionPoint: caret)
    }
  }

  /// After Hide, the selection moves to the next row and column that show, so typing doesn't go
  /// into a hidden cell.
  private func moveSelectionOffHidden() {
    let sheet = document.activeSheet
    let start = selectedRange.normalized
    var row = start.minRow
    var col = start.minCol
    while sheet.isRowHidden(row), row < 1_048_575 { row += 1 }
    while sheet.isColumnHidden(col), col < 16_383 { col += 1 }
    let moved = CellAddress(row: row, col: col)
    guard moved != selection || rangeEnd != nil else { return }
    selection = moved
    rangeEnd = nil
  }

  private func share(_ kind: WorkbookDocument.ExportKind) {
    enterTyping()
    do {
      let file = try document.exportFile(kind, name: shareName)
      ShareSheet.present(file)
    } catch {
      exportError = error.localizedDescription
    }
  }

  private func sharePDF(wholeWorkbook: Bool) {
    enterTyping()
    guard let file = WorkbookPrinting.pdf(document, name: shareName, wholeWorkbook: wholeWorkbook)
    else {
      exportError = String(localized: "The PDF couldn't be made.")
      return
    }
    ShareSheet.present(file)
  }

  /// The workbook's name for a shared copy: its first sheet's, until the file's name is known.
  private var shareName: String {
    fileName ?? document.workbook.sheets.first?.name ?? "Workbook"
  }

  private func startUnprotect() {
    password = ""
    if SheetProtection.hasPassword(document.activeSheet.fileExtras.protectionXML) {
      unprotecting = true
    } else {
      document.unprotectSheet(password: "", undoManager: undoManager)
    }
  }

  /// A cell with a dropdown list: its choices under the formula bar, a tap enters one.
  private func dropdownStrip(_ items: [String]) -> some View {
    let current = document.displayText(at: selection)
    return ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        Image(systemName: "list.bullet").foregroundStyle(.secondary)
        ForEach(items, id: \.self) { item in
          let chosen = item.caseInsensitiveCompare(current) == .orderedSame
          Button(item) {
            entry = item
            commit(moveDown: false, checked: true)
          }
          .font(.subheadline.weight(chosen ? .semibold : .regular))
          .foregroundStyle(chosen ? SparkColors.amberOnLight : Color.primary)
          .padding(.horizontal, 10)
          .padding(.vertical, 4)
          .background(
            chosen ? AnyShapeStyle(SparkColors.amber.opacity(0.2)) : AnyShapeStyle(.quaternary),
            in: Capsule())
        }
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
    }
    .accessibilityLabel("Choices for \(selection.a1)")
  }

  /// The selected cell's link: where it goes, and Open, which follows it as ⌘-click does on the
  /// Mac (a web or mail address opens; a place in the workbook is selected).
  private func linkStrip(_ link: CellHyperlink) -> some View {
    HStack(spacing: 8) {
      Image(systemName: link.outsideTarget == nil ? "arrow.turn.down.right" : "link")
        .foregroundStyle(.blue)
      Text(WorkbookDocument.linkLabel(link))
        .font(.subheadline)
        .lineLimit(1)
        .truncationMode(.middle)
      Spacer(minLength: 8)
      Button("Open") { follow(link) }
        .font(.subheadline.weight(.semibold))
        .disabled(
          WorkbookDocument.openableURL(link) == nil && document.linkPlace(link) == nil)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 6)
    .background(Color.blue.opacity(0.06))
  }

  private func follow(_ link: CellHyperlink) {
    if let url = WorkbookDocument.openableURL(link) {
      openURL(url)
      return
    }
    guard let place = document.linkPlace(link) else { return }
    if place.sheet != document.workbook.activeSheetIndex { document.selectSheet(place.sheet) }
    let n = place.range.normalized
    selection = CellAddress(row: n.minRow, col: n.minCol)
    let end = CellAddress(row: n.maxRow, col: n.maxCol)
    rangeEnd = end == selection ? nil : end
  }

  /// The selected cell's note, under the formula bar; a tap edits it.
  private func noteBanner(_ note: CellComment) -> some View {
    Button {
      noteText = note.text
      editingNote = canEdit
    } label: {
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: "text.bubble.fill").foregroundStyle(.yellow)
        Text(note.author.isEmpty ? note.text : "\(note.author): \(note.text)")
          .font(.subheadline)
          .foregroundStyle(.primary)
          .multilineTextAlignment(.leading)
          .lineLimit(3)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.yellow.opacity(0.12))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Note: \(note.text)")
  }

  // MARK: - Find

  private var findBar: some View {
    VStack(spacing: 8) {
      HStack(spacing: 10) {
        Button(
          replacing ? "Hide Replace" : "Show Replace",
          systemImage: replacing ? "chevron.down" : "chevron.right"
        ) {
          withAnimation(.snappy) { replacing.toggle() }
        }
        .labelStyle(.iconOnly)
        .disabled(!canEdit)
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(
          findInSelection ? "Find in selection" : "Find in \(document.activeSheet.name)",
          text: $findText
        )
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .focused($findFocused)
        .submitLabel(.search)
        .onSubmit { step(1) }
        .onChange(of: findText) { _, _ in runFind() }
        Text(findStatus)
          .font(.subheadline.monospacedDigit())
          .foregroundStyle(
            FindReplace.patternIsInvalid(findText, findOptions) ? Color.red : .secondary)
        Button("Previous", systemImage: "chevron.up") { step(-1) }
          .labelStyle(.iconOnly)
          .disabled(matches.isEmpty)
        Button("Next", systemImage: "chevron.down") { step(1) }
          .labelStyle(.iconOnly)
          .disabled(matches.isEmpty)
        findOptionsMenu
        Button("Done") { endFind() }
      }
      if replacing, canEdit {
        HStack(spacing: 10) {
          // Lines the field up under the Find field.
          Image(systemName: "chevron.right").hidden()
          Image(systemName: "arrow.2.squarepath").foregroundStyle(.secondary)
          TextField("Replace with", text: $replaceText)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit { replaceCurrent() }
          Button("Replace") { replaceCurrent() }
            .disabled(matches.isEmpty)
          Button("Replace All") { replaceAll() }
            .disabled(matches.isEmpty)
        }
        .buttonStyle(.bordered)
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .background(.bar)
  }

  /// Match Case, Entire Cell, Regular Expression and where to look, as the Mac's find bar has.
  private var findOptionsMenu: some View {
    Menu("Options", systemImage: "ellipsis.circle") {
      Toggle("Match Case", isOn: $findOptions.matchCase)
      Toggle("Entire Cell", isOn: $findOptions.entireCell)
      Toggle("Regular Expression", isOn: $findOptions.regularExpression)
      Picker("Look In", selection: $findInSelection) {
        Text("Sheet").tag(false)
        Text("Selection").tag(true)
      }
    }
    .labelStyle(.iconOnly)
    .onChange(of: findOptions) { _, _ in runFind() }
    .onChange(of: findInSelection) { _, inSelection in
      findScopeRange = inSelection ? selectedRange : nil
      runFind()
    }
  }

  private var findStatus: String {
    if FindReplace.patternIsInvalid(findText, findOptions) {
      return String(localized: "Pattern not finished")
    }
    if let replaceMessage { return replaceMessage }
    if matches.isEmpty { return findText.isEmpty ? "" : String(localized: "No matches") }
    return "\(matchIndex + 1) of \(matches.count)"
  }

  private func startFind(replace: Bool = false) {
    if editing { commit(moveDown: false) }
    finding = true
    if replace, canEdit { replacing = true }
    findFocused = true
    if findInSelection { findScopeRange = selectedRange }
    runFind()
  }

  private func runFind() {
    replaceMessage = nil
    matches = document.find(findText, options: findOptions, in: findScopeRange)
    // Start from the first match at or after the selection, as Find Next does on the Mac.
    matchIndex =
      matches.firstIndex { ($0.row, $0.col) >= (selection.row, selection.col) } ?? 0
    if !matches.isEmpty { show(matches[matchIndex]) }
  }

  private func step(_ delta: Int) {
    guard !matches.isEmpty else { return }
    replaceMessage = nil
    matchIndex = (matchIndex + delta + matches.count) % matches.count
    show(matches[matchIndex])
  }

  /// The matches again after the sheet changed, keeping the place in them and the selection.
  private func refreshMatches() {
    matches = document.find(findText, options: findOptions, in: findScopeRange)
    if let index = matches.firstIndex(of: selection) {
      matchIndex = index
    } else {
      matchIndex = min(matchIndex, max(matches.count - 1, 0))
    }
  }

  /// Replaces the selected match and moves to the next, as the Mac's Replace.
  private func replaceCurrent() {
    guard matches.indices.contains(matchIndex) else { return }
    let index = matchIndex
    document.replace(
      findText, with: replaceText, options: findOptions, at: [matches[index]],
      undoManager: undoManager)
    refreshMatches()
    guard !matches.isEmpty else { return }
    matchIndex = min(index, matches.count - 1)
    show(matches[matchIndex])
  }

  private func replaceAll() {
    let count = document.replace(
      findText, with: replaceText, options: findOptions, at: matches, undoManager: undoManager)
    refreshMatches()
    replaceMessage =
      count == 1
      ? String(localized: "Replaced 1 cell") : String(localized: "Replaced \(count) cells")
  }

  private func show(_ address: CellAddress) {
    selection = address
    rangeEnd = nil
  }

  // MARK: - The selection's numbers

  /// Sum, average and count of a range, at the bottom right, as on the Mac.
  @ViewBuilder private var numbersBar: some View {
    if rangeEnd != nil {
      let stats = document.numbers(in: selectedRange)
      // The longest that fits, so the sheet tabs keep their room in portrait.
      ViewThatFits(in: .horizontal) {
        statsRow(stats, average: true, count: true)
        statsRow(stats, average: false, count: true)
        statsRow(stats, average: false, count: false)
      }
      .frame(maxWidth: 340, alignment: .trailing)
    }
  }

  private func statsRow(_ stats: WorkbookDocument.SelectionNumbers, average: Bool, count: Bool)
    -> some View
  {
    HStack(spacing: 14) {
      if let mean = stats.average {
        Text("Sum \(Self.statText(stats.sum))")
        if average { Text("Average \(Self.statText(mean))") }
      }
      if count || stats.average == nil { Text("Count \(stats.count)") }
    }
    .font(.subheadline.monospacedDigit())
    .foregroundStyle(.secondary)
    .lineLimit(1)
    .fixedSize()
    .padding(.horizontal, 14)
  }

  /// Up to two decimals, as the Mac's status bar shows them.
  static func statText(_ value: Double) -> String {
    RegionalNumbers.shown(value, decimals: 0...2)
  }

  private var selectedRange: CellRange {
    CellRange(start: selection, end: rangeEnd ?? selection)
  }

  /// The blank ranges Select Blank Cells picked besides the selected one.
  private var otherRanges: [CellRange] {
    blankSelection?.primary == selectedRange ? blankSelection?.others ?? [] : []
  }

  /// Every range selected: the one with the active cell first.
  private var selectedRanges: [CellRange] { [selectedRange] + otherRanges }

  /// "B2", or "B2:D9" for a range.
  private var selectionName: String {
    guard let rangeEnd, rangeEnd != selection else { return selection.a1 }
    let n = selectedRange.normalized
    return CellAddress(row: n.minRow, col: n.minCol).a1 + ":"
      + CellAddress(row: n.maxRow, col: n.maxCol).a1
  }

  // MARK: - Clipboard

  private func perform(_ action: GridMenuAction) {
    if editing { commit(moveDown: false) }
    switch action {
    case .copy:
      copySelection()
    case .cut:
      guard canEdit else { return }
      copySelection()
      document.clear(selectedRange, undoManager: undoManager)
      undoManager?.setActionName(String(localized: "Cut"))
    case .paste:
      guard canEdit else { return }
      pasteClipboard()
    case .clear:
      guard canEdit else { return }
      document.clear(selectedRanges, undoManager: undoManager)
    case .insertRows, .deleteRows, .insertColumns, .deleteColumns:
      guard canEdit else { return }
      let n = selectedRange.normalized
      switch action {
      case .insertRows:
        document.insertRows(at: n.minRow, count: n.maxRow - n.minRow + 1, undoManager: undoManager)
      case .deleteRows:
        document.deleteRows(BlankCells.rowRuns(selectedRanges), undoManager: undoManager)
        blankSelection = nil
        rangeEnd = nil
      case .insertColumns:
        document.insertColumns(
          at: n.minCol, count: n.maxCol - n.minCol + 1, undoManager: undoManager)
      default:
        document.deleteColumns(
          at: n.minCol, count: n.maxCol - n.minCol + 1, undoManager: undoManager)
        rangeEnd = nil
      }
    case .pasteValues, .pasteFormats, .pasteFormulas, .pasteTransposed:
      guard canEdit else { return }
      pasteSpecial(action)
    case .fillDown, .fillRight:
      guard canEdit else { return }
      enterTyping()
      if let filled = document.fill(
        action == .fillDown ? .down : .right, selectedRange, undoManager: undoManager)
      {
        selection = filled.start
        rangeEnd = filled.end == filled.start ? nil : filled.end
      }
    case .hideRows, .hideColumns:
      guard canEdit else { return }
      document.hide(action == .hideRows ? .rows : .columns, selectedRange, undoManager: undoManager)
      moveSelectionOffHidden()
    case .unhideRows, .unhideColumns:
      guard canEdit else { return }
      document.unhide(
        action == .unhideRows ? .rows : .columns, around: selectedRange, undoManager: undoManager)
    case .note:
      noteText = document.note(at: selection)?.text ?? ""
      editingNote = true
    case .createFilter:
      guard canEdit else { return }
      document.createFilter(over: selectedRange, undoManager: undoManager)
    case .removeFilter:
      guard canEdit else { return }
      document.removeFilter(undoManager: undoManager)
    case .sortCustom:
      guard canEdit else { return }
      startSort()
    case .sortAscending, .sortDescending:
      guard canEdit else { return }
      document.sort(
        selectedRange, byColumn: selection.col, ascending: action == .sortAscending,
        undoManager: undoManager)
    }
  }

  /// Text for other apps, and the Mac's own types so a paste in Spark Grid, here or on a Mac,
  /// keeps formats and moves formulas by how far it lands from the copy.
  private func copySelection() {
    let text = document.copyText(selectedRange)
    let cells = document.copiedCells(selectedRange)
    let grid = CopiedCells.FormulaGrid(
      originRow: cells.originRow, originCol: cells.originCol,
      grid: cells.rows.map { $0.map(\.raw) })
    var item: [String: Any] = ["public.utf8-plain-text": text]
    // Apps that paste tables read this; Spark Grid's own paste reads the text and cells (P1).
    if let html = document.copiedTable(selectedRange) { item["public.html"] = html }
    if let data = try? JSONEncoder().encode(cells) { item[CopiedCells.cellsType] = data }
    if let data = try? JSONEncoder().encode(grid) { item[CopiedCells.formulaGridType] = data }
    UIPasteboard.general.setItems([item])
  }

  /// Paste Values, Formats or Transposed, from cells copied in Spark Grid. Values also takes
  /// plain text from another app, which has no formulas or formats to drop.
  private func pasteSpecial(_ kind: GridMenuAction) {
    enterTyping()
    let board = UIPasteboard.general
    let n = selectedRange.normalized
    let anchor = CellAddress(row: n.minRow, col: n.minCol)
    let cells = board.data(forPasteboardType: CopiedCells.cellsType).flatMap {
      try? JSONDecoder().decode(CopiedCells.self, from: $0)
    }
    var pasted: CellRange?
    switch kind {
    case .pasteValues:
      if let cells, !cells.rows.isEmpty {
        pasted = document.pasteValues(cells, at: anchor, undoManager: undoManager)
      } else if let text = board.string {
        pasted = document.paste(text, at: anchor, copiedFrom: nil, undoManager: undoManager)
        undoManager?.setActionName(String(localized: "Paste Values"))
      }
    case .pasteFormulas:
      // Formulas (moved by how far the paste lands) and values, without formats.
      guard let cells, !cells.rows.isEmpty else { return }
      let text = cells.rows.map { $0.map(\.raw).joined(separator: "\t") }.joined(separator: "\n")
      pasted = document.paste(
        text, at: anchor, copiedFrom: CellAddress(row: cells.originRow, col: cells.originCol),
        undoManager: undoManager)
      undoManager?.setActionName(String(localized: "Paste Formulas"))
    case .pasteFormats:
      guard let cells else { return }
      document.pasteFormats(cells, into: selectedRange, undoManager: undoManager)
    case .pasteTransposed:
      guard let cells else { return }
      pasted = document.pasteTransposed(cells, at: anchor, undoManager: undoManager)
    default:
      return
    }
    if let pasted {
      selection = pasted.start
      rangeEnd = pasted.end == pasted.start ? nil : pasted.end
    }
  }

  private func pasteClipboard() {
    let board = UIPasteboard.general
    let n = selectedRange.normalized
    let anchor = CellAddress(row: n.minRow, col: n.minCol)
    var pasted: CellRange?
    if let data = board.data(forPasteboardType: CopiedCells.cellsType),
      let cells = try? JSONDecoder().decode(CopiedCells.self, from: data), !cells.rows.isEmpty
    {
      let text = cells.rows.map { $0.map(\.raw).joined(separator: "\t") }.joined(separator: "\n")
      pasted = document.paste(
        text, at: anchor, copiedFrom: CellAddress(row: cells.originRow, col: cells.originCol),
        formats: cells.rows.map { $0.map(\.format) }, undoManager: undoManager)
    } else if let text = board.string {
      pasted = document.paste(text, at: anchor, copiedFrom: nil, undoManager: undoManager)
    }
    if let pasted {
      selection = pasted.start
      rangeEnd = pasted.end == pasted.start ? nil : pasted.end
    }
  }

  /// A tap on another cell finishes the entry being typed first, as a click does on the Mac.
  private var tapSelection: Binding<CellAddress> {
    Binding(
      get: { selection },
      set: { address in
        guard address != selection else { return }
        if editing { commit(moveDown: false) }
        selection = address
      })
  }

  private var formulaBar: some View {
    HStack(spacing: 10) {
      Text(selectionName)
        .font(.system(.subheadline, design: .monospaced).weight(.medium))
        .foregroundStyle(.secondary)
        .frame(minWidth: 56, alignment: .leading)
        .accessibilityLabel("Selection \(selectionName)")
      Divider().frame(height: 20)
      TextField(
        canEdit ? "Type a value or a formula" : "Read only", text: $entry,
        selection: $entrySelection
      )
      .font(.system(.body, design: .monospaced))
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      .focused($editing)
      .disabled(!canEdit)
      .submitLabel(.next)
      .onSubmit { commit(moveDown: true) }
      .onChange(of: entry) { old, new in suggest(old: old, new: new) }
      if editing {
        Button("Cancel", systemImage: "xmark.circle.fill") {
          entry = document.editText(at: selection)
          editing = false
          gridFocused = true
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(.secondary)
        Button("Enter", systemImage: "checkmark.circle.fill") { commit(moveDown: false) }
          .labelStyle(.iconOnly)
          .foregroundStyle(SparkColors.amber)
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .background(.bar)
  }

  private func showSheet(_ index: Int) {
    commit(moveDown: false)
    document.selectSheet(index)
    selection = .origin
    rangeEnd = nil
  }

  /// Every sheet in a list, for workbooks with more tabs than fit on screen.
  private var sheetList: some View {
    Menu {
      ForEach(Array(document.workbook.sheets.enumerated()), id: \.element.id) { index, sheet in
        if !sheet.isHidden {
          Button {
            showSheet(index)
          } label: {
            if index == document.workbook.activeSheetIndex {
              Label(sheet.name, systemImage: "checkmark")
            } else {
              Text(sheet.name)
            }
          }
        }
      }
    } label: {
      Image(systemName: "list.bullet")
        .font(.body.weight(.medium))
        .frame(width: 40, height: 32)
    }
    .menuOrder(.fixed)
    .accessibilityLabel("All Sheets")
    .padding(.leading, 6)
  }

  private var sheetTabs: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 4) {
          ForEach(Array(document.workbook.sheets.enumerated()), id: \.element.id) { index, sheet in
            if !sheet.isHidden {
              let active = index == document.workbook.activeSheetIndex
              let tint = sheet.fileExtras.tabColorHex.flatMap(Self.color(hex:))
              Button(sheet.name) { showSheet(index) }
                .id(index)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? SparkColors.amberOnLight : .secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                  active ? AnyShapeStyle(.background) : AnyShapeStyle(.clear),
                  in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                // A colored tab has a bar of its color along the bottom, as on the Mac.
                .overlay(alignment: .bottom) {
                  if let tint {
                    Capsule().fill(tint).frame(height: 3).padding(.horizontal, 6)
                  }
                }
                .contextMenu {
                  if canEdit {
                    Button("Rename…", systemImage: "pencil") {
                      renameText = sheet.name
                      renamingSheet = index
                    }
                    Menu("Tab Color", systemImage: "paintpalette") {
                      ForEach(Self.tabColors, id: \.hex) { choice in
                        Button {
                          document.setTabColor(choice.hex, at: index, undoManager: undoManager)
                        } label: {
                          Label {
                            Text(choice.name)
                          } icon: {
                            Image(
                              uiImage: FormatBar.swatch(
                                Self.codable(hex: choice.hex),
                                checked: sheet.fileExtras.tabColorHex == choice.hex))
                          }
                        }
                      }
                      Divider()
                      Button("No Color") {
                        document.setTabColor(nil, at: index, undoManager: undoManager)
                      }
                      .disabled(sheet.fileExtras.tabColorHex == nil)
                    }
                    Button("Hide Sheet", systemImage: "eye.slash") {
                      document.setSheetHidden(true, at: index, undoManager: undoManager)
                      selection = .origin
                      rangeEnd = nil
                    }
                    .disabled(document.workbook.sheets.filter { !$0.isHidden }.count < 2)
                    if !document.hiddenSheets.isEmpty {
                      Menu("Unhide Sheet", systemImage: "eye") {
                        ForEach(document.hiddenSheets, id: \.index) { hidden in
                          Button(hidden.name) {
                            document.setSheetHidden(
                              false, at: hidden.index, undoManager: undoManager)
                            selection = .origin
                            rangeEnd = nil
                          }
                        }
                      }
                    }
                    Button("Delete Sheet", systemImage: "trash", role: .destructive) {
                      document.deleteSheet(at: index, undoManager: undoManager)
                      selection = .origin
                      rangeEnd = nil
                    }
                    .disabled(document.workbook.sheets.count < 2)
                  }
                }
            }
          }
          if canEdit {
            Button("Add Sheet", systemImage: "plus") {
              document.addSheet(undoManager: undoManager)
              selection = .origin
            }
            .labelStyle(.iconOnly)
            .padding(.horizontal, 8)
          }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
      }
      .onChange(of: document.workbook.activeSheetIndex) { _, index in
        withAnimation { proxy.scrollTo(index, anchor: .center) }
      }
    }
    .background(.bar)
  }

  /// The Mac's tab colors (`SheetTabsView.tabColors`).
  static let tabColors: [(name: String, hex: String)] = [
    (String(localized: "Red"), "E5484D"), (String(localized: "Orange"), "F08A24"),
    (String(localized: "Yellow"), "F2C94C"), (String(localized: "Green"), "34A853"),
    (String(localized: "Teal"), "14B8A6"), (String(localized: "Blue"), "4472C4"),
    (String(localized: "Purple"), "8B5CF6"), (String(localized: "Pink"), "EC4899"),
    (String(localized: "Gray"), "8E8E93"),
  ]

  static func codable(hex: String) -> CodableColor {
    let value = Int(hex, radix: 16) ?? 0x8E8E93
    return CodableColor(
      red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
      blue: Double(value & 0xFF) / 255, alpha: 1)
  }

  static func color(hex: String) -> Color? {
    guard hex.count == 6, Int(hex, radix: 16) != nil else { return nil }
    let c = codable(hex: hex)
    return Color(red: c.red, green: c.green, blue: c.blue)
  }

  /// Enters what's being typed, if anything, without moving.
  private func enterTyping() {
    if editing || typingStarted { commit(moveDown: false) }
  }

  /// As on the Mac: typing the start of text already in the column shows the rest selected after
  /// it. Return takes it; typing on replaces it; Delete removes it and offers nothing more.
  private func suggest(old: String, new: String) {
    // Our own change, putting the rest in.
    if let shown = suggestion, new == shown.typed + shown.entry.dropFirst(shown.typed.count) {
      return
    }
    // More typed at the end (over the rest, if one was on show); anything else, such as a
    // Delete, ends the suggestion.
    let typedBefore = suggestion?.typed ?? old
    suggestion = nil
    guard editing, canEdit, TypingSuggestion.isOn, new.count > typedBefore.count,
      new.hasPrefix(typedBefore),
      let offered = TypingSuggestion.completion(
        for: new, at: selection, in: document.activeSheet)
    else { return }
    let rest = String(offered.dropFirst(new.count))
    guard !rest.isEmpty else { return }
    // After the field has taken this key: changing its text while it does loses keys.
    DispatchQueue.main.async {
      guard entry == new, editing else { return }
      let full = new + rest
      suggestion = (new, offered)
      entry = full
      let start = full.index(full.startIndex, offsetBy: new.count)
      entrySelection = TextSelection(range: start..<full.endIndex)
      // The field moves its caret to the end of new text; select the rest again after that.
      DispatchQueue.main.async {
        // Only for this suggestion; one for an earlier key may have the same text.
        guard entry == full, suggestion?.typed == new else { return }
        entrySelection = TextSelection(range: start..<full.endIndex)
      }
    }
  }

  private func commit(moveDown: Bool, checked: Bool = false) {
    guard canEdit else { return }
    // A validation rule on the cell: ask, as its alert style says, before entering.
    if !checked, entry != document.editText(at: selection),
      let rule = document.brokenValidationRule(for: entry, at: selection)
    {
      validationQuestion = ValidationQuestion(
        parts: rule.parts, entry: entry, address: selection, moveDown: moveDown)
      editing = false
      return
    }
    // A suggestion taken keeps the entry's own capitals: "we" taken as West is stored as West.
    if let offered = suggestion?.entry, entry.caseInsensitiveCompare(offered) == .orderedSame {
      entry = offered
    }
    suggestion = nil
    document.setCell(entry, at: selection, undoManager: undoManager)
    if document.notice != nil {
      // Refused (a protected cell): the cell keeps what it had and the selection stays.
      entry = document.editText(at: selection)
      entryFromGrid = false
      typingStarted = false
      editing = false
      return
    }
    let backToGrid = entryFromGrid
    entryFromGrid = false
    typingStarted = false
    if moveDown {
      selection = CellAddress(row: selection.row + 1, col: selection.col)
      if backToGrid {
        // Typed on the grid with a keyboard: Return moves on and the grid keeps the keys, as
        // on the Mac.
        editing = false
        gridFocused = true
      } else {
        // Typed in the formula bar: submitting ends focus; take it back so the next entry can
        // be typed straight away with the on-screen keyboard.
        DispatchQueue.main.async { editing = true }
      }
    } else {
      editing = false
      gridFocused = true
    }
  }

  /// Keys on the grid, as on the Mac: arrows, Tab and Return move; Delete clears the cell; a
  /// character starts a new entry with it.
  private func handleKey(_ press: KeyPress) -> KeyPress.Result {
    if press.modifiers.contains(.command) {
      return handleCommand(press)
    }
    if press.modifiers.contains(.control) {
      return .ignored
    }
    if typingStarted {
      return continueTyping(press)
    }
    let shift = press.modifiers.contains(.shift)
    func move(_ rows: Int, _ cols: Int) {
      selection = CellAddress(
        row: max(0, selection.row + rows), col: max(0, selection.col + cols))
      rangeEnd = nil
    }
    /// Shift and an arrow grow or shrink the range from the active cell, as on the Mac.
    func extend(_ rows: Int, _ cols: Int) {
      let end = rangeEnd ?? selection
      let moved = CellAddress(row: max(0, end.row + rows), col: max(0, end.col + cols))
      rangeEnd = moved == selection ? nil : moved
    }
    switch press.key {
    case .upArrow: shift ? extend(-1, 0) : move(-1, 0)
    case .downArrow: shift ? extend(1, 0) : move(1, 0)
    case .leftArrow: shift ? extend(0, -1) : move(0, -1)
    case .rightArrow: shift ? extend(0, 1) : move(0, 1)
    case .tab: move(0, shift ? -1 : 1)
    case .return: move(shift ? -1 : 1, 0)
    case .delete, .deleteForward:
      guard canEdit else { return .ignored }
      document.clear(selectedRange, undoManager: undoManager)
    default:
      let text = Self.typed(press)
      guard canEdit, !text.isEmpty,
        text.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 && $0.value < 0xF700 })
      else { return .ignored }
      entry = text
      focusNoLongerWanted = false
      typingStarted = true
      entryFromGrid = true
      editing = true
    }
    return .handled
  }

  /// ⌘C, ⌘X, ⌘V, ⌘A, ⌘B, ⌘I and ⌘U on the grid. Undo and Redo come from the document.
  private func handleCommand(_ press: KeyPress) -> KeyPress.Result {
    switch press.characters.lowercased() {
    case "c": perform(.copy)
    case "x": perform(.cut)
    case "v":
      // ⇧⌥⌘V pastes values, as on the Mac.
      perform(
        press.modifiers.contains(.option) && press.modifiers.contains(.shift)
          ? .pasteValues : .paste)
    case "d": perform(.fillDown)
    case "r": perform(.fillRight)
    case "a":
      selection = .origin
      let sheet = document.activeSheet
      rangeEnd = CellAddress(
        row: max(sheet.maxPopulatedRow, 0), col: max(sheet.maxPopulatedColumn, 0))
    case "b":
      guard canEdit else { return .ignored }
      let bold = !document.format(at: selection).bold
      document.updateFormat(selectedRange, actionName: "Bold", undoManager: undoManager) {
        $0.bold = bold
      }
    case "i":
      guard canEdit else { return .ignored }
      let italic = !document.format(at: selection).italic
      document.updateFormat(selectedRange, actionName: "Italic", undoManager: undoManager) {
        $0.italic = italic
      }
    case "u":
      guard canEdit else { return .ignored }
      let underline = !document.format(at: selection).underline
      document.updateFormat(selectedRange, actionName: "Underline", undoManager: undoManager) {
        $0.underline = underline
      }
    default:
      return .ignored
    }
    return .handled
  }

  /// The character a key press types. With Shift held, key presses on the grid can arrive
  /// unshifted ("a" for A, "8" for *); this applies Shift as a US keyboard does. A keyboard that
  /// already sends the shifted character is left as it is.
  static func typed(_ press: KeyPress) -> String {
    let text = press.characters
    guard press.modifiers.contains(.shift), text.count == 1 else { return text }
    let shifted: [Character: Character] = [
      "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(",
      "0": ")", "-": "_", "=": "+", "[": "{", "]": "}", "\\": "|", ";": ":", "'": "\"", ",": "<",
      ".": ">", "/": "?", "`": "~",
    ]
    if let character = text.first, let mapped = shifted[character] { return String(mapped) }
    return text.uppercased()
  }

  /// Keys that reach the grid before the formula bar has the keyboard.
  private func continueTyping(_ press: KeyPress) -> KeyPress.Result {
    switch press.key {
    case .return:
      // Only a focus change already on its way; a later tap on the formula bar still edits.
      focusNoLongerWanted = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { focusNoLongerWanted = false }
      commit(moveDown: true)
    case .delete:
      if !entry.isEmpty { entry.removeLast() }
    case .escape:
      typingStarted = false
      entry = document.editText(at: selection)
      editing = false
      gridFocused = true
    default:
      let text = Self.typed(press)
      guard !text.isEmpty else { return .ignored }
      entry += text
    }
    return .handled
  }
}

/// A text view that takes the keyboard as soon as it's on screen. SwiftUI's TextEditor in a sheet
/// over the document wouldn't, however long it waited (iPad, Nov 23).
struct FocusedTextView: UIViewRepresentable {
  @Binding var text: String

  func makeUIView(context: Context) -> UITextView {
    let view = Claiming()
    view.font = .preferredFont(forTextStyle: .body)
    view.backgroundColor = .clear
    view.delegate = context.coordinator
    view.text = text
    return view
  }

  func updateUIView(_ view: UITextView, context: Context) {
    if view.text != text { view.text = text }
  }

  func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

  final class Coordinator: NSObject, UITextViewDelegate {
    var text: Binding<String>
    init(text: Binding<String>) { self.text = text }
    func textViewDidChange(_ view: UITextView) { text.wrappedValue = view.text }
  }

  private final class Claiming: UITextView {
    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard window != nil else { return }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.becomeFirstResponder()
        self.selectedRange = NSRange(location: (self.text as NSString).length, length: 0)
      }
    }
  }
}

/// The system share sheet, for a file made by Share a Copy. Shown from UIKit, after the Tools menu
/// has closed: a SwiftUI sheet opened from a menu item made it and never showed it (Nov 23).
enum ShareSheet {
  static func present(_ file: URL) {
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(350))
      guard
        let scene = UIApplication.shared.connectedScenes
          .compactMap({ $0 as? UIWindowScene })
          .first(where: { $0.activationState == .foregroundActive }),
        var top = scene.keyWindow?.rootViewController
      else { return }
      while let next = top.presentedViewController { top = next }
      let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
      if let popover = controller.popoverPresentationController {
        // Under the Tools button, at the top right.
        let bounds = top.view.bounds
        popover.sourceView = top.view
        popover.sourceRect = CGRect(
          x: bounds.maxX - 250, y: top.view.safeAreaInsets.top + 20, width: 1, height: 1)
        popover.permittedArrowDirections = .up
      }
      top.present(controller, animated: true)
    }
  }
}

/// Sort… and Dropdown List…, kept out of the screen's body so it type-checks in time.
private struct ToolSheets: ViewModifier {
  let screen: WorkbookScreen
  func body(content: Content) -> some View {
    screen.toolSheets(content)
  }
}

extension WorkbookScreen {
  fileprivate func toolSheets(_ content: some View) -> some View {
    content
      .sheet(item: $formulaHelpCell) { cell in
        FormulaHelpView(document: document, cell: cell, undoManager: undoManager)
      }
      .sheet(item: $formattingCells) { range in
        FormatCellsView(
          format: document.format(at: selection), sample: document.value(at: selection),
          raw: document.activeSheet.cell(at: selection).raw, range: range
        ) { code in
          // As the Mac's setFormatCode: nil goes back to General.
          document.updateFormat(range, actionName: "Number Format", undoManager: undoManager) {
            format in
            format.decimalPlaces = nil
            if let code {
              format.formatCode = code
              format.numberFormat = ExcelFormatCode.numberFormatKind(for: code)
            } else {
              format.numberFormat = .general
              format.formatCode = nil
            }
          }
        }
      }
      .sheet(item: $sparklineSelection) { range in
        SparklinesView(document: document, selection: range, undoManager: undoManager)
      }
      .sheet(item: $editingPivot, onDismiss: { newPivotID = nil }) { pivot in
        PivotFieldsView(
          document: document, pivot: pivot, undoManager: undoManager,
          isNew: pivot.id == newPivotID,
          onAdded: {
            selection = pivot.anchor
            rangeEnd = nil
          })
      }
      .sheet(item: $sortingBlock) { block in
        SortView(
          block: block, startColumn: selection.col, header: document.guessesHeader(block),
          columnName: { col, header in
            let name = CellAddress(row: 0, col: col).a1.filter(\.isLetter)
            guard header else { return String(localized: "Column \(name)") }
            let title = document.displayText(
              at: CellAddress(row: block.normalized.minRow, col: col))
            return title.isEmpty ? String(localized: "Column \(name)") : "\(title) (\(name))"
          }
        ) { levels, header in
          document.sort(block, levels: levels, header: header, undoManager: undoManager)
        }
      }
      .sheet(item: $chartDraft) { draft in
        ChartEditorView(document: document, existing: draft.existing, range: draft.range) { chart in
          if draft.existing == nil {
            document.insertChart(chart, undoManager: undoManager)
          } else {
            document.updateChart(chart, undoManager: undoManager)
          }
        }
      }
      .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
      .onChange(of: photoItem) { _, item in
        guard let item else { return }
        photoItem = nil
        Task {
          if let data = try? await item.loadTransferable(type: Data.self) {
            document.insertPicture(data, at: selection, undoManager: undoManager)
          }
        }
      }
      .fileImporter(isPresented: $pickingPictureFile, allowedContentTypes: [.image]) { result in
        guard case .success(let url) = result else { return }
        let reading = url.startAccessingSecurityScopedResource()
        defer { if reading { url.stopAccessingSecurityScopedResource() } }
        if let data = try? Data(contentsOf: url) {
          document.insertPicture(data, at: selection, undoManager: undoManager)
        }
      }
      .sheet(item: $validating) { range in
        let current = document.validationRule(at: range.start).map(\.parts)
        DataValidationView(range: range, current: current?.kind == .list ? nil : current) {
          parts in
          document.setValidation(parts, on: range, undoManager: undoManager)
        }
      }
      .sheet(isPresented: $managingNames) {
        NameManagerView(document: document, selection: selectedRange, undoManager: undoManager) {
          name in
          if let target = document.goToTarget(name.name) {
            if target.sheet != document.workbook.activeSheetIndex { showSheet(target.sheet) }
            let n = target.range.normalized
            selection = CellAddress(row: n.minRow, col: n.minCol)
            rangeEnd =
              n.minRow == n.maxRow && n.minCol == n.maxCol
              ? nil : CellAddress(row: n.maxRow, col: n.maxCol)
          }
        }
      }
      .sheet(item: $editingLink) { range in
        let existing = document.hyperlink(at: range.start)
        LinkEditorView(
          range: range, currentText: document.editText(at: range.start), existing: existing,
          onSave: { web, place, text in
            document.setLink(
              web: web, place: place, text: text, range: range, undoManager: undoManager)
          },
          onRemove: existing == nil
            ? nil : { document.removeLinks(in: range, undoManager: undoManager) })
      }
      .sheet(item: $splittingColumn) { source in
        TextToColumnsView(document: document, source: source) { options in
          if let done = document.applyTextToColumns(
            source, options: options, undoManager: undoManager)
          {
            selection = done.start
            rangeEnd = done.end == done.start ? nil : done.end
          }
        }
      }
      .confirmationDialog(
        "Remove Duplicates",
        isPresented: Binding(
          get: { removingDuplicates != nil }, set: { if !$0 { removingDuplicates = nil } }),
        titleVisibility: .visible
      ) {
        if let block = removingDuplicates {
          let header = document.guessesHeader(block)
          let count = document.duplicateRows(in: block, header: header).count
          if count > 0 {
            Button(
              count == 1
                ? String(localized: "Remove 1 Repeated Row")
                : String(localized: "Remove \(count) Repeated Rows"), role: .destructive
            ) {
              document.removeDuplicates(in: block, header: header, undoManager: undoManager)
            }
          }
        }
      } message: {
        if let block = removingDuplicates {
          let header = document.guessesHeader(block)
          let count = document.duplicateRows(in: block, header: header).count
          Text(
            count == 0
              ? String(localized: "No row in \(block.a1Label) repeats an earlier one.")
              : header
                ? String(
                  localized:
                    "Rows in \(block.a1Label) that match an earlier row in every column go; the first stays, and the header row is kept."
                )
                : String(
                  localized:
                    "Rows in \(block.a1Label) that match an earlier row in every column go; the first stays."
                )
          )
        }
      }
      .sheet(isPresented: $editingDropdown) {
        DropdownListView(
          rangeLabel: selectedRange.a1Label, current: document.dropdownSource(at: selection)
        ) { source in
          document.setDropdown(source, on: selectedRange, undoManager: undoManager)
        }
      }
  }
}

/// What Select Blank Cells picked: the range with the active cell, and the rest.
private struct BlankSelection: Equatable {
  var primary: CellRange
  var others: [CellRange]
}
