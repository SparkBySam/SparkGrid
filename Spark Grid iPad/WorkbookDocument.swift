import Combine
import SparkGridCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One open workbook on iPad: the file, the formula engine that shows its values, and the edits.
/// The same engine and file code as the Mac app (iPad version, step 2, Nov 23). A workbook saves
/// as .xlsx; a CSV, Numbers or OpenDocument file opens read-only, so it is never written over
/// with a workbook.
final class WorkbookDocument: ReferenceFileDocument {
  typealias Snapshot = SaveSnapshot

  struct SaveSnapshot: Sendable {
    var workbook: Workbook
    var stamp: FormulaSaveStamp
  }

  static var readableContentTypes: [UTType] { SpreadsheetDocument.readableContentTypes }
  static var writableContentTypes: [UTType] { [.spreadsheetML] }

  @Published private(set) var workbook: Workbook
  /// Bumped on every change the grid has to draw.
  @Published private(set) var revision = 0
  let engine = FormulaEngine()
  /// Set while spills are being laid out, so laying them out doesn't start again.
  var isSyncingSpills = false
  let commands = WorkbookSession()

  init() {
    workbook = Workbook()
    engine.rebuild(workbook: workbook)
    listenForBackgroundValues()
  }

  /// A new workbook from a template, from the start screen.
  init(workbook: Workbook) {
    self.workbook = workbook
    engine.rebuild(workbook: workbook)
    listenForBackgroundValues()
  }

  /// A file opened from the start screen or Files, read as `type`.
  init(file: FileWrapper, type: UTType) throws {
    let name = (file.filename as NSString?)?.deletingPathExtension ?? "Sheet1"
    workbook = try Self.read(file, name: name, type: type)
    engine.rebuild(workbook: workbook)
    listenForBackgroundValues()
  }

  /// The workbook as an .xlsx file, with results written as the Mac writes them.
  func xlsxData() throws -> Data {
    let prepared = FormulaCacheWriter.prepare(workbook, stamp: engine.formulaSaveStamp())
    return try XLSXCodec.exportWorkbook(prepared, includeFormulaCaches: true)
  }

  init(configuration: ReadConfiguration) throws {
    let file = configuration.file
    let name = (file.filename as NSString?)?.deletingPathExtension ?? "Sheet1"
    workbook = try Self.read(file, name: name, type: configuration.contentType)
    engine.rebuild(workbook: workbook)
    listenForBackgroundValues()
  }

  /// Formulas an edit reaches through ranges and other sheets finish in the background; the
  /// grid draws them when they land, as the Mac's does.
  /// Puts the active sheet with its spills laid out, outside Undo (`syncSpills`).
  func replaceForSpill(_ sheet: Sheet, changed: [CellAddress]) {
    var copy = workbook
    copy.activeSheet = sheet
    workbook = copy
    engine.adoptWorkbook(copy)
    if !changed.isEmpty { engine.cellsDidChange(changed, sheet: sheet) }
    revision &+= 1
  }

  private func listenForBackgroundValues() {
    engine.onExternalValues = { [weak self] _ in
      DispatchQueue.main.async {
        guard let self else { return }
        self.revision &+= 1
        // An array formula's inputs may have changed: its spill is laid out again.
        self.syncSpills()
      }
    }
    // The opened sheet's spills, once the document is set up.
    DispatchQueue.main.async { [weak self] in self?.syncSpills() }
    // Readable text on filled cells turned on or off: every open workbook draws again.
    themeObserver = NotificationCenter.default.addObserver(
      forName: SparkTheme.didChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.revision &+= 1 }
    }
  }

  private var themeObserver: NSObjectProtocol?

  /// The workbook in a file, as the Mac's `SpreadsheetDocumentStore.readDocument` reads it.
  private static func read(_ file: FileWrapper, name: String, type: UTType) throws -> Workbook {
    if type.conforms(to: .numbersDocument) || type.conforms(to: .numbersPackage)
      || type.conforms(to: .openDocumentSpreadsheet)
    {
      // Both importers read from a file; a Numbers document can be a package folder.
      let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let url = folder.appendingPathComponent(file.filename ?? "Workbook")
      try file.write(to: url, options: [], originalContentsURL: nil)
      if type.conforms(to: .openDocumentSpreadsheet) {
        return try ODSImporter.importWorkbook(from: url)
      }
      return try NumbersImporter.importWorkbook(from: url)
    }
    guard let data = file.regularFileContents else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return try SpreadsheetDocument.workbook(
      from: data, sheetName: name.isEmpty ? "Sheet1" : name, contentType: type)
  }

  func snapshot(contentType: UTType) throws -> SaveSnapshot {
    SaveSnapshot(workbook: workbook, stamp: engine.formulaSaveStamp())
  }

  func fileWrapper(snapshot: SaveSnapshot, configuration: WriteConfiguration) throws -> FileWrapper
  {
    let prepared = FormulaCacheWriter.prepare(snapshot.workbook, stamp: snapshot.stamp)
    let data = try XLSXCodec.exportWorkbook(prepared, includeFormulaCaches: true)
    return FileWrapper(regularFileWithContents: data)
  }

  // MARK: - Reading

  var activeSheet: Sheet { workbook.activeSheet }

  /// What a cell shows: its formatted value, or a formula's result.
  func displayText(at address: CellAddress) -> String {
    let sheet = workbook.activeSheet
    return engine.displayString(at: address, sheet: sheet, format: sheet.cell(at: address).format)
  }

  /// A cell's value: a number, text, an error, or a formula's result.
  func value(at address: CellAddress) -> CellValue {
    engine.sheetDisplayValue(at: address, sheet: workbook.activeSheet)
  }

  /// A cell's format with its table style under it and conditional formatting over it, plus any
  /// data bar or icon, worked out as the Mac's `resolvedPaint` does. Cached until the next change.
  func paint(at address: CellAddress) -> ConditionalPaint {
    let sheet = workbook.activeSheet
    let base = sheet.formatWithTableStyle(at: address)
    let rules = sheet.conditionalFormats
    guard !rules.isEmpty else { return ConditionalPaint(format: base) }
    let readableText = SparkTheme.readableTextOnFills
    if paintCacheRevision != revision || paintCacheSheet != sheet.id
      || paintCacheReadableText != readableText
    {
      paintCacheReadableText = readableText
      paintCache.removeAll(keepingCapacity: true)
      rangeNumbers.removeAll(keepingCapacity: true)
      paintCacheRevision = revision
      paintCacheSheet = sheet.id
    }
    if let cached = paintCache[address] { return cached }
    let resolved = ConditionalFormatEvaluator.resolvedPaint(
      at: address, base: base, rules: rules, value: value(at: address),
      displayString: displayText(at: address),
      numberFormat: sheet.cell(at: address).format?.numberFormat,
      numericValuesInRange: { [weak self] range in self?.numbers(inRule: range) ?? [] },
      evaluateFormula: { [weak self] raw, at, origin in
        guard let self else { return .blank }
        return self.engine.evaluateConditionalFormula(
          raw, at: at, relativeTo: origin, sheet: self.workbook.activeSheet)
      }, readableText: readableText)
    paintCache[address] = resolved
    return resolved
  }

  private var paintCache: [CellAddress: ConditionalPaint] = [:]
  private var paintCacheRevision = -1
  private var paintCacheSheet: UUID?
  private var paintCacheReadableText = SparkTheme.readableTextOnFills
  /// A color scale or data bar needs every number in its range; read each range once.
  private var rangeNumbers: [String: [Double]] = [:]

  private func numbers(inRule range: CellRange) -> [Double] {
    let n = range.normalized
    let key = "\(n.minRow),\(n.minCol),\(n.maxRow),\(n.maxCol)"
    if let cached = rangeNumbers[key] { return cached }
    var values: [Double] = []
    for (address, _) in workbook.activeSheet.cells
    where address.row >= n.minRow && address.row <= n.maxRow && address.col >= n.minCol
      && address.col <= n.maxCol
    {
      if let number = value(at: address).asNumber { values.append(number) }
    }
    rangeNumbers[key] = values
    return values
  }

  /// The numbers a sparkline draws, from its sheet, blanks and text as gaps, as on the Mac
  /// (at most 500 points).
  func sparklineValues(_ line: SparklineGroup.Sparkline) -> [Double?] {
    let n = line.data.normalized
    let active = workbook.activeSheet.name
    let sheet = line.dataSheet.flatMap {
      $0.caseInsensitiveCompare(active) == .orderedSame ? nil : $0
    }
    var values: [Double?] = []
    for row in n.minRow...n.maxRow {
      for col in n.minCol...n.maxCol {
        let address = CellAddress(row: row, col: col)
        let value = sheet.map { engine.value(onSheet: $0, at: address) } ?? value(at: address)
        values.append(value.asNumber)
        if values.count >= 500 { return values }
      }
    }
    return values
  }

  // MARK: - Charts from files

  /// A chart the file placed on the active sheet, read from its chart part.
  struct ChartPlacement: Identifiable {
    let id: Int
    let chart: ImportedChart
    let from: DrawingMarker
    let to: DrawingMarker?
    /// Width and height in points, for a chart anchored at one cell.
    let size: CGSize?
  }

  /// Charts made in Spark Grid (on a Mac or here) have ids from this up, by their place in
  /// `sheet.charts`; charts from other apps' files count from 0.
  static let nativeChartBase = 100_000

  var chartPlacements: [ChartPlacement] { chartPlacements(on: workbook.activeSheet) }

  /// The charts on `sheet`, for printing a sheet that isn't in front too.
  func chartPlacements(on sheet: Sheet) -> [ChartPlacement] {
    let foreign = sheet.fileExtras.foreignCharts.enumerated().compactMap {
      index, part -> ChartPlacement? in
      guard let from = part.from, let chart = readChart(part.chartXML) else { return nil }
      return ChartPlacement(
        id: index, chart: chart, from: from, to: part.to,
        size: part.to == nil ? ChartSeriesBuilder.oneCellAnchorSize(part.anchorXML) : nil)
    }
    // Spark Grid's own charts didn't show on iPad before (Nov 24): they're drawn from the chart
    // part the file save writes for them, so they look as other apps show them.
    let native = sheet.charts.enumerated().compactMap { index, chart -> ChartPlacement? in
      let xml = Data(XLSXCodec.chartPartXML(chart, sheetName: sheet.name).utf8)
      guard let drawn = readChart(xml) else { return nil }
      return ChartPlacement(
        id: Self.nativeChartBase + index, chart: drawn,
        from: DrawingMarker(
          col: chart.anchorCol, colOffset: Int(chart.originXOffset * 12_700), row: chart.anchorRow,
          rowOffset: Int(chart.originYOffset * 12_700)),
        to: DrawingMarker(
          col: chart.anchorCol + chart.colSpan, colOffset: Int(chart.endXOffset * 12_700),
          row: chart.anchorRow + chart.rowSpan, rowOffset: Int(chart.endYOffset * 12_700)),
        size: nil)
    }
    return foreign + native
  }

  private var chartCache: [Data: ImportedChart?] = [:]

  private func readChart(_ xml: Data) -> ImportedChart? {
    if let cached = chartCache[xml] { return cached }
    let chart = ImportedChartReader.read(xml)
    chartCache[xml] = .some(chart)
    return chart
  }

  /// A chart's series from the cells it names, as the Mac reads them.
  func chartSeries(_ chart: ImportedChart) -> [ChartSeriesData] {
    ChartSeriesBuilder.series(
      chart,
      number: { sheet, address in
        guard let value = self.chartValue(sheet, address) else { return nil }
        if case .bool = value { return nil }
        return value.asNumber
      },
      text: { sheet, address in
        guard let source = self.chartSheet(sheet), let value = self.chartValue(sheet, address)
        else { return "" }
        let cell = source.cell(at: address)
        return CellFormatRenderer.displayText(
          for: value, format: cell.format, fallbackRaw: cell.raw
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
      },
      style: { sheet, address in
        guard let address, let format = self.chartSheet(sheet)?.cell(at: address).format else {
          return .plain
        }
        switch format.numberFormat {
        case .percent: return .percent
        case .currency:
          return .currency(CurrencyChoice.detect(in: format.formatCode ?? "") ?? .dollar)
        default: return .plain
        }
      })
  }

  private func chartSheet(_ name: String?) -> Sheet? {
    guard let name else { return workbook.activeSheet }
    return workbook.sheets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
  }

  private func chartValue(_ sheetName: String?, _ address: CellAddress) -> CellValue? {
    guard let sheet = chartSheet(sheetName) else { return nil }
    let value =
      sheet.id == workbook.activeSheet.id
      ? engine.sheetDisplayValue(at: address, sheet: sheet)
      : engine.value(onSheet: sheet.name, at: address)
    if case .error = value { return nil }
    return value
  }

  /// What editing a cell starts with: its formula, or its value as typed.
  func editText(at address: CellAddress) -> String {
    workbook.activeSheet.cell(at: address).shownEditableText
  }

  // MARK: - Changes

  func selectSheet(_ index: Int) {
    guard workbook.sheets.indices.contains(index), index != workbook.activeSheetIndex else {
      return
    }
    workbook.activeSheetIndex = index
    engine.activateSheet(workbook)
    revision &+= 1
    syncSpills()
  }

  /// Types `raw` into a cell, as Return does on the Mac. Undo puts the cell back.
  @discardableResult
  func setCell(_ typed: String, at address: CellAddress, undoManager: UndoManager?) -> Bool {
    let cell = workbook.activeSheet.cell(at: address)
    guard typed != cell.editableText, typed != cell.shownEditableText else { return false }
    // `1 234,50` typed on an iPad set to France is stored as 1234.5 (`NumberMarks`).
    let raw = NumberMarks.display.standardizedEntry(typed)
    guard raw != cell.editableText else { return false }
    guard refusal([single(address)]) == nil else { return false }
    let done = run(
      "cell.set",
      ["sheet": workbook.activeSheet.name, "address": address.a1, "raw": raw],
      changed: [address], actionName: "Typing", undoManager: undoManager)
    if done { refreshFilteredRows() }
    return done
  }

  /// Empties the cells in a range and keeps their formats, as Clear Contents does on the Mac.
  func clear(_ range: CellRange, undoManager: UndoManager?) {
    clear([range], undoManager: undoManager)
  }

  /// Clear Contents on several ranges (Select Blank Cells), in one step for Undo.
  func clear(_ ranges: [CellRange], undoManager: UndoManager?) {
    guard refusal(ranges) == nil else { return }
    var copy = workbook
    var sheet = copy.activeSheet
    var changed: [CellAddress] = []
    for range in ranges {
      for address in Self.populatedAddresses(in: range, of: sheet) {
        var cell = sheet.cell(at: address)
        guard !cell.raw.isEmpty else { continue }
        cell.raw = ""
        cell.importedFormulaResult = nil
        cell.importedFormulaValueType = nil
        cell.isText = nil
        sheet.setCell(cell, at: address)
        changed.append(address)
      }
    }
    guard !changed.isEmpty else { return }
    copy.activeSheet = sheet
    replace(with: copy, changed: changed, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Clear"))
  }

  /// Pastes tab-separated rows with their top-left at `anchor`. Text copied in Spark Grid keeps
  /// its formulas, moved by how far the paste is from the copy, as on the Mac; text from another
  /// app is read as typing reads it (dates, money, fractions).
  func paste(
    _ text: String, at anchor: CellAddress, copiedFrom origin: CellAddress?,
    formats: [[CellFormat?]]? = nil, undoManager: UndoManager?
  ) -> CellRange? {
    let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
    var trimmed = normalized
    while trimmed.hasSuffix("\n") { trimmed.removeLast() }
    guard !trimmed.isEmpty else { return nil }
    let rows = trimmed.split(separator: "\n", omittingEmptySubsequences: false)
    let cols =
      rows.map { $0.split(separator: "\t", omittingEmptySubsequences: false).count }
      .max() ?? 1
    let target = CellRange(
      start: anchor, end: CellAddress(row: anchor.row + rows.count - 1, col: anchor.col + cols - 1))
    guard refusal([target]) == nil else { return nil }
    var arguments = [
      "sheet": workbook.activeSheet.name, "anchor": anchor.a1, "text": trimmed,
    ]
    if let origin {
      arguments["rowDelta"] = String(anchor.row - origin.row)
      arguments["colDelta"] = String(anchor.col - origin.col)
    } else {
      arguments["typed"] = "1"
    }
    var changed: [CellAddress] = []
    for row in 0..<rows.count {
      for col in 0..<cols {
        changed.append(CellAddress(row: anchor.row + row, col: anchor.col + col))
      }
    }
    var copy = workbook
    guard commands.apply(id: "edit.paste", arguments: arguments, to: &copy).ok else { return nil }
    // Copied in Spark Grid: the cells keep their formats, as on the Mac.
    if let formats {
      var sheet = copy.activeSheet
      for (r, row) in formats.enumerated() {
        for (c, format) in row.enumerated() {
          let address = CellAddress(row: anchor.row + r, col: anchor.col + c)
          var cell = sheet.cell(at: address)
          cell.format = format
          sheet.setCell(cell, at: address)
        }
      }
      copy.activeSheet = sheet
    }
    replace(with: copy, changed: changed, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Paste"))
    return CellRange(
      start: anchor,
      end: CellAddress(row: anchor.row + rows.count - 1, col: anchor.col + cols - 1))
  }

  /// The cells in a range as tab-separated rows of what was typed (formulas as formulas), as the
  /// Mac copies them. A whole row or column copies only the part in use.
  func copyText(_ range: CellRange) -> String {
    let sheet = workbook.activeSheet
    let n = clippedForCopy(range)
    var lines: [String] = []
    for row in n.minRow...n.maxRow {
      var fields: [String] = []
      for col in n.minCol...n.maxCol {
        let raw = sheet.cell(at: CellAddress(row: row, col: col)).raw
        // A field with a tab, line break or quote is quoted, as spreadsheet apps write it.
        if raw.contains("\t") || raw.contains("\n") || raw.contains("\"") {
          fields.append("\"" + raw.replacingOccurrences(of: "\"", with: "\"\"") + "\"")
        } else {
          fields.append(raw)
        }
      }
      lines.append(fields.joined(separator: "\t"))
    }
    return lines.joined(separator: "\n")
  }

  /// The copied cells as an HTML table of what they show, so Mail, Notes, Pages and Keynote
  /// paste a table, as on the Mac (1.10 bug hunt round two, P1). Nil for a huge copy.
  func copiedTable(_ range: CellRange) -> String? {
    let n = clippedForCopy(range)
    guard (n.maxRow - n.minRow + 1) * (n.maxCol - n.minCol + 1) <= HTMLExporter.clipboardMaxCells
    else { return nil }
    let sheet = workbook.activeSheet
    var results: [CellAddress: CellValue] = [:]
    for row in n.minRow...n.maxRow {
      for col in n.minCol...n.maxCol {
        let address = CellAddress(row: row, col: col)
        guard let cell = sheet.cells[address], FormulaSyntax.isFormula(cell.raw) else { continue }
        results[address] = value(at: address)
      }
    }
    let filtered = sheet.fileExtras.filteredRows
    return HTMLExporter.clipboardTable(
      workbook, sheet: workbook.activeSheetIndex,
      range: CellRange(
        start: CellAddress(row: n.minRow, col: n.minCol),
        end: CellAddress(row: n.maxRow, col: n.maxCol)),
      results: results, skippingRow: { filtered.contains($0) })
  }

  /// The copied block for Spark Grid's own pasteboard types, the same as the Mac's
  /// (`SpreadsheetClipboard.CellsPayload`), so cells copy between the two apps with formats.
  func copiedCells(_ range: CellRange) -> CopiedCells {
    let sheet = workbook.activeSheet
    let n = clippedForCopy(range)
    var rows: [[CopiedCells.Cell]] = []
    for row in n.minRow...n.maxRow {
      var cells: [CopiedCells.Cell] = []
      for col in n.minCol...n.maxCol {
        let address = CellAddress(row: row, col: col)
        let cell = sheet.cell(at: address)
        // The result as the Mac copies it: what was typed, or a formula's plain result (not as
        // formatted, so Paste Values of $1,234.50 gives 1234.5).
        let literal =
          FormulaSyntax.isFormula(cell.raw) ? Self.literal(value(at: address)) : cell.raw
        cells.append(CopiedCells.Cell(raw: cell.raw, value: literal, format: cell.format))
      }
      rows.append(cells)
    }
    return CopiedCells(
      originRow: n.minRow, originCol: n.minCol, rows: rows, sourceRows: Array(n.minRow...n.maxRow))
  }

  /// A whole row or column copies only the part in use.
  private func clippedForCopy(_ range: CellRange) -> (
    minRow: Int, maxRow: Int, minCol: Int, maxCol: Int
  ) {
    let n = range.normalized
    guard let used = workbook.activeSheet.populatedBounds?.normalized else { return n }
    return (
      n.minRow, min(n.maxRow, max(used.maxRow, n.minRow)),
      n.minCol, min(n.maxCol, max(used.maxCol, n.minCol))
    )
  }

  /// Changes the format of every cell in a range, in one step for Undo.
  func updateFormat(
    _ range: CellRange, actionName: String, undoManager: UndoManager?,
    _ mutate: (inout CellFormat) -> Void
  ) {
    updateFormat(range, actionName: actionName, undoManager: undoManager) { _, format in
      mutate(&format)
    }
  }

  /// Borders on a range, as the Mac's border presets apply them (thin black lines; Thick
  /// Outside a thick one).
  func applyBorders(_ preset: BorderPreset, to range: CellRange, undoManager: UndoManager?) {
    let n = range.normalized
    let edge = BorderEdge.thin()
    let thick = BorderEdge(style: .thick, color: nil)
    updateFormat(range, actionName: "Borders", undoManager: undoManager) { address, format in
      var b = format.borders
      let top = address.row == n.minRow
      let bottom = address.row == n.maxRow
      let left = address.col == n.minCol
      let right = address.col == n.maxCol
      switch preset {
      case .none: b = .none
      case .all: b = CellBorders(top: edge, bottom: edge, left: edge, right: edge)
      case .outside:
        if top { b.top = edge }
        if bottom { b.bottom = edge }
        if left { b.left = edge }
        if right { b.right = edge }
      case .inside:
        if !top { b.top = edge }
        if !bottom { b.bottom = edge }
        if !left { b.left = edge }
        if !right { b.right = edge }
      case .top: if top { b.top = edge }
      case .bottom: if bottom { b.bottom = edge }
      case .left: if left { b.left = edge }
      case .right: if right { b.right = edge }
      case .thickOutside:
        if top { b.top = thick }
        if bottom { b.bottom = thick }
        if left { b.left = thick }
        if right { b.right = thick }
      }
      format.borders = b
    }
  }

  /// Merges a range into one cell, keeping the top-left cell's contents and emptying the rest,
  /// as on the Mac. Merges it overlaps are replaced.
  /// How Merge joins a range: all into one, or each row (Across) or column (Vertically) apart,
  /// as the Mac's Merge menu.
  enum MergeAxis { case all, across, vertically }

  func merge(_ range: CellRange, axis: MergeAxis = .all, undoManager: UndoManager?) {
    guard refusal([range], structural: true) == nil else { return }
    let n = range.normalized
    guard n.minRow != n.maxRow || n.minCol != n.maxCol else { return }
    var pieces: [CellRange] = []
    switch axis {
    case .all:
      pieces = [
        CellRange(
          start: CellAddress(row: n.minRow, col: n.minCol),
          end: CellAddress(row: n.maxRow, col: n.maxCol))
      ]
    case .across:
      guard n.minCol != n.maxCol else { return }
      pieces = (n.minRow...n.maxRow).map {
        CellRange(
          start: CellAddress(row: $0, col: n.minCol), end: CellAddress(row: $0, col: n.maxCol))
      }
    case .vertically:
      guard n.minRow != n.maxRow else { return }
      pieces = (n.minCol...n.maxCol).map {
        CellRange(
          start: CellAddress(row: n.minRow, col: $0), end: CellAddress(row: n.maxRow, col: $0))
      }
    }
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.mergedRanges.removeAll { Self.overlaps($0, n) }
    sheet.mergedRanges.append(contentsOf: pieces)
    // Only each piece's top-left cell keeps what it holds.
    for piece in pieces {
      let p = piece.normalized
      for (address, var cell) in sheet.cells
      where address.row >= p.minRow && address.row <= p.maxRow && address.col >= p.minCol
        && address.col <= p.maxCol && !(address.row == p.minRow && address.col == p.minCol)
        && !cell.raw.isEmpty
      {
        cell.raw = ""
        cell.importedFormulaResult = nil
        cell.importedFormulaValueType = nil
        sheet.setCell(cell, at: address)
      }
    }
    copy.activeSheet = sheet
    replace(with: copy, changed: nil, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Merge Cells"))
  }

  /// Formulas in the range become the values they show; one Undo step.
  func convertToValues(_ range: CellRange, undoManager: UndoManager?) {
    guard refusal([range]) == nil else { return }
    let n = range.normalized
    var copy = workbook
    var sheet = copy.activeSheet
    var changed: [CellAddress] = []
    for (address, var cell) in sheet.cells
    where address.row >= n.minRow && address.row <= n.maxRow && address.col >= n.minCol
      && address.col <= n.maxCol && FormulaSyntax.isFormula(cell.raw)
    {
      cell.raw = Self.literal(value(at: address))
      cell.importedFormulaResult = nil
      cell.importedFormulaValueType = nil
      sheet.setCell(cell, at: address)
      changed.append(address)
    }
    guard !changed.isEmpty else { return }
    copy.activeSheet = sheet
    replace(with: copy, changed: changed, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Convert to Values"))
  }

  /// Clear All: contents and formats; Clear Formats: formats only (keeps whether cells are
  /// locked). Clear Contents is `clear`.
  func clearFormats(_ ranges: [CellRange], undoManager: UndoManager?) {
    updateFormat(ranges, actionName: "Clear Formats", undoManager: undoManager) { _, format in
      let locked = format.locked
      format = CellFormat()
      format.locked = locked
    }
  }

  func clearAll(_ ranges: [CellRange], undoManager: UndoManager?) {
    undoManager?.beginUndoGrouping()
    clear(ranges, undoManager: undoManager)
    clearFormats(ranges, undoManager: undoManager)
    undoManager?.endUndoGrouping()
    undoManager?.setActionName(String(localized: "Clear All"))
  }

  /// A cell, range or name typed into Go To: `B12`, `A1:C9`, `Sales!B2`, or a defined name.
  func goToTarget(_ text: String) -> (sheet: Int, range: CellRange)? {
    var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("=") { trimmed.removeFirst() }
    guard !trimmed.isEmpty else { return nil }
    if let name = workbook.namedRanges.values.first(where: {
      $0.name.caseInsensitiveCompare(trimmed) == .orderedSame && $0.resolvesToRange
    }), let index = workbook.sheets.firstIndex(where: { $0.name == name.sheetName }) {
      return (index, name.range)
    }
    var sheetIndex = workbook.activeSheetIndex
    var reference = trimmed
    if let bang = trimmed.lastIndex(of: "!") {
      let sheetName = trimmed[..<bang].trimmingCharacters(in: CharacterSet(charactersIn: "'"))
      guard
        let index = workbook.sheets.firstIndex(where: {
          $0.name.caseInsensitiveCompare(sheetName) == .orderedSame
        })
      else { return nil }
      sheetIndex = index
      reference = String(trimmed[trimmed.index(after: bang)...])
    }
    reference = reference.replacingOccurrences(of: "$", with: "")
    if let parts = A1Reference.parseRange(reference) {
      return (sheetIndex, CellRange(start: parts.0, end: parts.1))
    }
    if let cell = A1Reference.parseAddress(reference) {
      let address = CellAddress(row: cell.row, col: cell.col)
      return (sheetIndex, CellRange(start: address, end: address))
    }
    return nil
  }

  func unmerge(_ range: CellRange, undoManager: UndoManager?) {
    guard refusal([range], structural: true) == nil else { return }
    let n = range.normalized
    var copy = workbook
    var sheet = copy.activeSheet
    let before = sheet.mergedRanges.count
    sheet.mergedRanges.removeAll { Self.overlaps($0, n) }
    guard sheet.mergedRanges.count != before else { return }
    copy.activeSheet = sheet
    replace(with: copy, changed: nil, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Unmerge Cells"))
  }

  /// Whether any merge touches a range.
  func hasMerge(in range: CellRange) -> Bool {
    let n = range.normalized
    return workbook.activeSheet.mergedRanges.contains { Self.overlaps($0, n) }
  }

  private static func overlaps(
    _ merge: CellRange, _ n: (minRow: Int, maxRow: Int, minCol: Int, maxCol: Int)
  ) -> Bool {
    let m = merge.normalized
    return n.minRow <= m.maxRow && n.maxRow >= m.minRow && n.minCol <= m.maxCol
      && n.maxCol >= m.minCol
  }

  /// Changes each cell's format knowing where it is, in one step for Undo.
  func updateFormat(
    _ range: CellRange, actionName: String, undoManager: UndoManager?,
    _ mutate: (CellAddress, inout CellFormat) -> Void
  ) {
    updateFormat([range], actionName: actionName, undoManager: undoManager, mutate)
  }

  /// The format change on several ranges (Select Blank Cells), in one step for Undo.
  func updateFormat(
    _ ranges: [CellRange], actionName: String, undoManager: UndoManager?,
    _ mutate: (CellAddress, inout CellFormat) -> Void
  ) {
    guard refusal(ranges, structural: true, permission: .formatCells) == nil else { return }
    var copy = workbook
    var sheet = copy.activeSheet
    var changed: [CellAddress] = []
    for range in ranges {
      for address in Self.formattableAddresses(in: range, of: sheet) {
        var cell = sheet.cell(at: address)
        var format = cell.format ?? CellFormat()
        mutate(address, &format)
        let newFormat: CellFormat? = format == CellFormat() ? nil : format
        guard newFormat != cell.format else { continue }
        cell.format = newFormat
        sheet.setCell(cell, at: address)
        changed.append(address)
      }
    }
    guard !changed.isEmpty else { return }
    copy.activeSheet = sheet
    replace(with: copy, changed: changed, undoManager: undoManager)
    undoManager?.setActionName(actionName)
  }

  /// The format shared by the top-left cell of a range, for the format bar's state.
  func format(at address: CellAddress) -> CellFormat {
    workbook.activeSheet.cell(at: address).format ?? CellFormat()
  }

  /// Cells with something in them inside a range, without walking a whole column cell by cell.
  private static func populatedAddresses(in range: CellRange, of sheet: Sheet) -> [CellAddress] {
    let n = range.normalized
    let area = (n.maxRow - n.minRow + 1) * (n.maxCol - n.minCol + 1)
    if area > sheet.cells.count {
      return sheet.cells.keys.filter {
        $0.row >= n.minRow && $0.row <= n.maxRow && $0.col >= n.minCol && $0.col <= n.maxCol
      }
    }
    var addresses: [CellAddress] = []
    for row in n.minRow...n.maxRow {
      for col in n.minCol...n.maxCol where sheet.cells[CellAddress(row: row, col: col)] != nil {
        addresses.append(CellAddress(row: row, col: col))
      }
    }
    return addresses
  }

  /// Every cell a format change reaches: the whole range when it's a block, and only the rows
  /// and columns in use (plus the range's first cell) for a whole row, column or sheet.
  private static func formattableAddresses(in range: CellRange, of sheet: Sheet) -> [CellAddress] {
    var n = range.normalized
    let area = (n.maxRow - n.minRow + 1) * (n.maxCol - n.minCol + 1)
    if area > 100_000 {
      let used = sheet.populatedBounds?.normalized
      n =
        CellRange(
          start: CellAddress(row: n.minRow, col: n.minCol),
          end: CellAddress(
            row: min(n.maxRow, max(used?.maxRow ?? n.minRow, n.minRow)),
            col: min(n.maxCol, max(used?.maxCol ?? n.minCol, n.minCol)))
        ).normalized
    }
    var addresses: [CellAddress] = []
    for row in n.minRow...n.maxRow {
      for col in n.minCol...n.maxCol { addresses.append(CellAddress(row: row, col: col)) }
    }
    return addresses
  }

  // MARK: - Sizes, freezing, find and the selection's numbers

  /// Sets a column's width (24 to 600 points, as on the Mac). `final` records it for Undo;
  /// while a finger drags the edge, only the drawing follows.
  func setColumnWidth(_ col: Int, to width: CGFloat, final: Bool, undoManager: UndoManager?) {
    guard
      !isSheetProtected
        || SheetProtection.allows(.formatColumns, in: activeSheet.fileExtras.protectionXML)
    else {
      if final { _ = refusal([], structural: true, permission: .formatColumns) }
      return
    }
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.columnWidths[col] = min(max(width, 24), 600)
    copy.activeSheet = sheet
    if final {
      replaceLayout(with: copy, actionName: "Resize Column", undoManager: undoManager)
    } else {
      workbook = copy
      revision &+= 1
    }
  }

  /// Sets a row's height (16 to 400 points, as on the Mac).
  func setRowHeight(_ row: Int, to height: CGFloat, final: Bool, undoManager: UndoManager?) {
    guard
      !isSheetProtected
        || SheetProtection.allows(.formatRows, in: activeSheet.fileExtras.protectionXML)
    else {
      if final { _ = refusal([], structural: true, permission: .formatRows) }
      return
    }
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.rowHeights[row] = min(max(height, 16), 400)
    copy.activeSheet = sheet
    if final {
      replaceLayout(with: copy, actionName: "Resize Row", undoManager: undoManager)
    } else {
      workbook = copy
      revision &+= 1
    }
  }

  /// Freezes the rows above and the columns left of a cell; A1 unfreezes.
  func freeze(at address: CellAddress, undoManager: UndoManager?) {
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.frozenRows = address.row
    sheet.frozenColumns = address.col
    copy.activeSheet = sheet
    replaceLayout(
      with: copy, actionName: address == .origin ? "Unfreeze" : "Freeze Panes",
      undoManager: undoManager)
  }

  /// Shows or hides the sheet's gridlines, as the Mac's View > Gridlines; saved with the sheet
  /// (1.10 bug hunt round two, X2).
  func toggleGridlines(undoManager: UndoManager?) {
    var copy = workbook
    let hides = !copy.activeSheet.fileExtras.hidesGridlines
    copy.sheets[copy.activeSheetIndex].fileExtras.hidesGridlines = hides
    replaceLayout(
      with: copy, actionName: hides ? "Hide Gridlines" : "Show Gridlines",
      undoManager: undoManager)
  }

  /// A change to sizes or freezing: no value changes, so nothing is worked out again. Undo
  /// puts back the layout from before the gesture started, not each step of a drag.
  private var layoutBeforeDrag: Workbook?

  func beginLayoutDrag() {
    if layoutBeforeDrag == nil { layoutBeforeDrag = workbook }
  }

  private func replaceLayout(with new: Workbook, actionName: String, undoManager: UndoManager?) {
    let old = layoutBeforeDrag ?? workbook
    layoutBeforeDrag = nil
    workbook = new
    engine.adoptWorkbook(new)
    revision &+= 1
    undoManager?.registerUndo(withTarget: self) { document in
      document.layoutBeforeDrag = nil
      document.replaceLayout(with: old, actionName: actionName, undoManager: undoManager)
    }
    undoManager?.setActionName(actionName)
  }

  /// Cells found by Find, in reading order (row by row), with the Mac's rules (the engine's
  /// `FindReplace`): a cell is found by the text it shows. `range` limits it to a selection; rows a
  /// filter leaves out are skipped, as on the Mac.
  func find(_ query: String, options: FindOptions, in range: CellRange? = nil) -> [CellAddress] {
    guard !query.isEmpty else { return [] }
    let sheet = workbook.activeSheet
    let limit = range?.normalized
    var found: [CellAddress] = []
    for (address, cell) in sheet.cells where cell.hasContent {
      if let limit,
        !(limit.minRow...limit.maxRow).contains(address.row)
          || !(limit.minCol...limit.maxCol).contains(address.col)
      {
        continue
      }
      if sheet.fileExtras.filteredRows.contains(address.row) { continue }
      if FindReplace.matches(displayText(at: address), query: query, options: options) {
        found.append(address)
      }
    }
    return found.sorted { ($0.row, $0.col) < ($1.row, $1.col) }
  }

  /// Replaces what was found in each cell, as the Mac's Replace and Replace All: one Undo step
  /// and one recalculation for them all. Locked cells on a protected sheet are left. Returns how
  /// many cells changed.
  @discardableResult
  func replace(
    _ query: String, with replacement: String, options: FindOptions, at addresses: [CellAddress],
    undoManager: UndoManager?
  ) -> Int {
    let sheet = workbook.activeSheet
    var copy = workbook
    var changed: [CellAddress] = []
    for address in addresses {
      let cell = sheet.cell(at: address)
      guard
        let entry = FindReplace.newEntry(
          raw: cell.raw, display: displayText(at: address), query: query,
          replacement: replacement, options: options,
          plainAmount: cell.format?.showsPlainAmount ?? true),
        entry != cell.editableText,
        refusal([single(address)]) == nil,
        commands.apply(
          id: "cell.set", arguments: ["sheet": sheet.name, "address": address.a1, "raw": entry],
          to: &copy
        ).ok
      else { continue }
      changed.append(address)
    }
    guard !changed.isEmpty else { return 0 }
    replace(with: copy, changed: changed, undoManager: undoManager)
    undoManager?.setActionName(addresses.count == 1 ? "Replace" : "Replace All")
    refreshFilteredRows()
    return changed.count
  }

  /// Sum, average and count of the numbers in a range, as the Mac's status bar shows them.
  /// Dates are counted as cells, not added.
  struct SelectionNumbers: Equatable {
    var sum = 0.0
    var count = 0
    var numbers = 0
    var average: Double? { numbers > 0 ? sum / Double(numbers) : nil }
  }

  func numbers(in range: CellRange) -> SelectionNumbers {
    let sheet = workbook.activeSheet
    let n = range.normalized
    var result = SelectionNumbers()
    for (address, cell) in sheet.cells where cell.hasContent {
      guard address.row >= n.minRow, address.row <= n.maxRow, address.col >= n.minCol,
        address.col <= n.maxCol
      else { continue }
      result.count += 1
      // A date is a number underneath, but adding dates means nothing (1.10 bug hunt).
      if case .number(let number) = value(at: address), !(cell.isText ?? false),
        !(cell.format?.showsDate ?? false)
      {
        result.sum += number
        result.numbers += 1
      }
    }
    return result
  }

  // MARK: - Protection (as the Mac checks it)

  /// Why the last change was refused, for the screen to show; nil when nothing was.
  @Published var notice: String?

  /// Edit ranges opened with their password, until the file is closed ("sheet id|name").
  @Published var unlockedEditRanges: Set<String> = []

  var isSheetProtected: Bool { SheetProtection.isOn(activeSheet.fileExtras.protectionXML) }

  /// Nil when the change may go ahead; otherwise the reason, also put in `notice`. A range lock
  /// refuses any change; a protected sheet refuses changes to locked cells, and changes to its
  /// rows, columns and formatting unless the file allows that kind of change.
  func refusal(
    _ ranges: [CellRange], structural: Bool = false,
    permission: SheetProtection.Permission? = nil
  ) -> String? {
    let extras = activeSheet.fileExtras
    for range in ranges {
      if let lock = extras.rangeLocks.first(where: { $0.intersects(range) }) {
        return refuse(
          String(
            localized:
              "\(lock.name) is locked. To change it, choose Sheet > Protection > Remove Range Lock."
          ))
      }
    }
    guard isSheetProtected else { return nil }
    if let permission, SheetProtection.allows(permission, in: extras.protectionXML) {
      return nil
    }
    if !structural {
      var checked = 0
      var allUnlocked = true
      var needsPassword: EditableRange?
      outer: for range in ranges {
        for address in range.allAddresses() {
          checked += 1
          if checked > 200_000 {
            allUnlocked = false
            break outer
          }
          if activeSheet.cell(at: address).format?.locked == false { continue }
          // Allow Edit Ranges: open without a password, or once its password is given.
          if let editable = extras.editableRanges.first(where: { $0.covers(address) }) {
            if isOpen(editable) { continue }
            needsPassword = needsPassword ?? editable
          }
          allUnlocked = false
          break outer
        }
      }
      if allUnlocked { return nil }
      if let needsPassword {
        return refuse(
          String(
            localized:
              "\(needsPassword.name) needs its password. Choose Sheet > Protection > Unlock Edit Range."
          )
        )
      }
      return refuse(
        String(localized: "The cell is on a protected sheet. To change it, unprotect the sheet."))
    }
    return refuse(
      String(
        localized:
          "The sheet is protected. To change its rows, columns or formatting, unprotect the sheet.")
    )
  }

  private func refuse(_ message: String) -> String {
    notice = message
    return message
  }

  /// Protect Sheet, as on the Mac: locked cells, and the kinds of change not in `allowing`, are
  /// refused until it's unprotected. One Undo step (the Mac clears its undo history instead).
  func protectSheet(
    password: String?, allowing: Set<SheetProtection.Permission>, undoManager: UndoManager?
  ) {
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.fileExtras.protectionXML = SheetProtection.element(
      password: password, allowing: allowing)
    copy.activeSheet = sheet
    replace(with: copy, changed: [], undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Protect Sheet"))
  }

  /// Whether the cells in `range` are locked (the default for every cell); nil when mixed.
  func locked(in range: CellRange) -> Bool? {
    var seen: Bool?
    var count = 0
    for address in range.allAddresses() {
      count += 1
      if count > 10_000 { return seen }
      let locked = activeSheet.cell(at: address).format?.locked ?? true
      if let previous = seen, previous != locked { return nil }
      seen = locked
    }
    return seen ?? true
  }

  /// Turns protection off when the password matches (or there is none). False otherwise.
  @discardableResult
  func unprotectSheet(password: String, undoManager: UndoManager?) -> Bool {
    let xml = activeSheet.fileExtras.protectionXML
    guard SheetProtection.isOn(xml) else { return true }
    if SheetProtection.hasPassword(xml), !SheetProtection.verify(password, against: xml) {
      return false
    }
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.fileExtras.protectionXML = nil
    copy.activeSheet = sheet
    replace(with: copy, changed: [], undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Unprotect Sheet"))
    return true
  }

  private func single(_ address: CellAddress) -> CellRange {
    CellRange(start: address, end: address)
  }

  // MARK: - Notes (cell comments, as on the Mac)

  func note(at address: CellAddress) -> CellComment? {
    let comments = activeSheet.fileExtras.comments
    guard !comments.isEmpty else { return nil }
    let anchor = activeSheet.mergeAnchor(for: address)
    return comments.first { $0.address == anchor }
  }

  /// Adds or replaces a cell's note; empty text removes it. The author is the device's owner
  /// name, as far as iPadOS gives one.
  func setNote(_ text: String, at address: CellAddress, undoManager: UndoManager?) {
    let anchor = activeSheet.mergeAnchor(for: address)
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard refusal([single(anchor)]) == nil else { return }
    var copy = workbook
    var sheet = copy.activeSheet
    let existing = sheet.fileExtras.comments.firstIndex { $0.address == anchor }
    if trimmed.isEmpty {
      guard let existing else { return }
      sheet.fileExtras.comments.remove(at: existing)
    } else if let existing {
      guard sheet.fileExtras.comments[existing].text != trimmed else { return }
      sheet.fileExtras.comments[existing].text = trimmed
    } else {
      sheet.fileExtras.comments.append(
        CellComment(address: anchor, author: Self.noteAuthor, text: trimmed))
    }
    copy.activeSheet = sheet
    replace(with: copy, changed: [], undoManager: undoManager)
    undoManager?.setActionName(trimmed.isEmpty ? "Delete Note" : "Note")
  }

  private static var noteAuthor: String {
    let name = UIDevice.current.name
    // A device named for its owner ("Sam's iPad") gives a name; a plain "iPad" gives none.
    if let range = name.range(of: "’s ") ?? name.range(of: "'s ") {
      return String(name[..<range.lowerBound])
    }
    return ""
  }

  // MARK: - Filters (the sheet's AutoFilter, as on the Mac)

  var filter: SheetFilterState? { workbook.activeSheet.autoFilter }

  /// Turns on a filter over the block around a cell, or a selected range; its first row is the
  /// header. Nil when there's no row of data under a header.
  @discardableResult
  func createFilter(over range: CellRange, undoManager: UndoManager?) -> Bool {
    let sheet = workbook.activeSheet
    var n = range.normalized
    if range.start == range.end {
      guard let used = sheet.populatedBounds?.normalized else { return false }
      n = used
    }
    guard n.maxRow > n.minRow else { return false }
    let block = CellRange(
      start: CellAddress(row: n.minRow, col: n.minCol),
      end: CellAddress(row: n.maxRow, col: n.maxCol))
    setFilter(SheetFilterState(range: block), actionName: "Create Filter", undoManager: undoManager)
    return true
  }

  func removeFilter(undoManager: UndoManager?) {
    setFilter(nil, actionName: "Remove Filter", undoManager: undoManager)
  }

  /// The values a column's filter list offers: what its cells show, under the other columns'
  /// filters, as the Mac lists them.
  func filterValues(column: Int) -> [String] {
    guard let filter else { return [] }
    return filter.uniqueValues(
      forColumn: column, sheet: workbook.activeSheet, displayString: { self.displayText(at: $0) })
  }

  /// Shows only rows whose cell in `column` is one of `values`; nil shows them all.
  func setFilterValues(column: Int, values: Set<String>?, undoManager: UndoManager?) {
    guard var state = filter else { return }
    state.excludedColumns.remove(column)
    state.rulesByColumn.removeValue(forKey: column)
    if let values {
      state.selectedValuesByColumn[column] = values
    } else {
      state.selectedValuesByColumn.removeValue(forKey: column)
    }
    setFilter(state, actionName: "Filter", undoManager: undoManager)
  }

  /// Stores the filter on the sheet and hides the rows it leaves out. SUBTOTAL and AGGREGATE
  /// then count only the rows that show, as on the Mac.
  private func setFilter(
    _ state: SheetFilterState?, actionName: String, undoManager: UndoManager?
  ) {
    guard state != filter else { return }
    guard refusal([], structural: true, permission: .autoFilter) == nil else { return }
    var copy = workbook
    var sheet = copy.activeSheet
    sheet.autoFilter = state
    sheet.fileExtras.filteredRows = hiddenRows(for: state, in: sheet)
    copy.activeSheet = sheet
    replace(with: copy, changed: Self.subtotalReaders(in: sheet), undoManager: undoManager)
    undoManager?.setActionName(actionName)
  }

  private func hiddenRows(for state: SheetFilterState?, in sheet: Sheet) -> Set<Int> {
    guard let state, state.hasCriteria else { return [] }
    let n = state.range.normalized
    guard n.maxRow > n.minRow else { return [] }
    let shown: (CellAddress) -> String = { self.displayText(at: $0) }
    let cutoffs = state.cutoffs(sheet: sheet, displayString: shown)
    var hidden = Set<Int>()
    for row in (n.minRow + 1)...n.maxRow
    where state.isRowHidden(row, sheet: sheet, displayString: shown, cutoffs: cutoffs) {
      hidden.insert(row)
    }
    return hidden
  }

  static func subtotalReaders(in sheet: Sheet) -> [CellAddress] {
    sheet.cells.compactMap { address, cell in
      let upper = cell.raw.uppercased()
      return upper.hasPrefix("=") && (upper.contains("SUBTOTAL(") || upper.contains("AGGREGATE("))
        ? address : nil
    }
  }

  // MARK: - Fill and Paste Special (the Mac's `+FillClear` and `+PasteSpecial`)

  static func literal(_ value: CellValue) -> String {
    switch value {
    case .blank: ""
    case .error(let error): error.displayCode
    case .bool(let flag): flag ? "TRUE" : "FALSE"
    case .number, .string: value.displayString
    }
  }

  enum FillDirection { case down, right }

  /// Fill Down: several rows copy the top row down; one row copies the row above into it.
  /// Fill Right does the same with columns. Formulas move as they go. Returns the filled range.
  @discardableResult
  func fill(_ direction: FillDirection, _ range: CellRange, undoManager: UndoManager?)
    -> CellRange?
  {
    let n = range.normalized
    let source: CellRange
    let bottomRight = CellAddress(row: n.maxRow, col: n.maxCol)
    var target = CellRange(start: CellAddress(row: n.minRow, col: n.minCol), end: bottomRight)
    switch direction {
    case .down:
      if n.maxRow > n.minRow {
        source = CellRange(
          start: CellAddress(row: n.minRow, col: n.minCol),
          end: CellAddress(row: n.minRow, col: n.maxCol))
      } else {
        guard n.minRow > 0 else { return nil }
        source = CellRange(
          start: CellAddress(row: n.minRow - 1, col: n.minCol),
          end: CellAddress(row: n.minRow - 1, col: n.maxCol))
        target = CellRange(start: source.start, end: bottomRight)
      }
    case .right:
      if n.maxCol > n.minCol {
        source = CellRange(
          start: CellAddress(row: n.minRow, col: n.minCol),
          end: CellAddress(row: n.maxRow, col: n.minCol))
      } else {
        guard n.minCol > 0 else { return nil }
        source = CellRange(
          start: CellAddress(row: n.minRow, col: n.minCol - 1),
          end: CellAddress(row: n.maxRow, col: n.minCol - 1))
        target = CellRange(start: source.start, end: bottomRight)
      }
    }
    let t = target.normalized
    guard (t.maxRow - t.minRow + 1) * (t.maxCol - t.minCol + 1) <= 1_000_000,
      refusal([range]) == nil
    else { return nil }
    var copy = workbook
    guard
      commands.apply(
        id: "edit.fill",
        arguments: [
          "sheet": copy.activeSheet.name, "source": source.a1Label,
          "end": CellAddress(row: t.maxRow, col: t.maxCol).a1, "series": "0",
        ], to: &copy
      ).ok
    else { return nil }
    var changed: [CellAddress] = []
    for row in n.minRow...n.maxRow {
      for col in n.minCol...n.maxCol { changed.append(CellAddress(row: row, col: col)) }
    }
    replace(with: copy, changed: changed, undoManager: undoManager)
    undoManager?.setActionName(direction == .down ? "Fill Down" : "Fill Right")
    return target
  }

  /// The fill handle, as the Mac's: `source` carried on to `end`, down or across. Series go on
  /// (Jan, Feb…; 1, 2…; Q1, Q2…), anything else is copied, and formulas move. One Undo step.
  @discardableResult
  func fillSeries(_ source: CellRange, to end: CellAddress, undoManager: UndoManager?)
    -> CellRange?
  {
    let n = source.normalized
    let target = CellRange(start: CellAddress(row: n.minRow, col: n.minCol), end: end)
    let t = target.normalized
    guard (t.maxRow - t.minRow + 1) * (t.maxCol - t.minCol + 1) <= 1_000_000,
      refusal([target]) == nil
    else { return nil }
    var copy = workbook
    guard
      commands.apply(
        id: "edit.fill",
        arguments: ["sheet": copy.activeSheet.name, "source": source.a1Label, "end": end.a1],
        to: &copy
      ).ok
    else { return nil }
    var changed: [CellAddress] = []
    for row in t.minRow...t.maxRow {
      for col in t.minCol...t.maxCol { changed.append(CellAddress(row: row, col: col)) }
    }
    replace(with: copy, changed: changed, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Fill"))
    return target
  }

  /// Paste Values: results only, no formulas or formats.
  func pasteValues(_ cells: CopiedCells, at anchor: CellAddress, undoManager: UndoManager?)
    -> CellRange?
  {
    let text = cells.rows.map { $0.map { Self.tsvField($0.value) }.joined(separator: "\t") }
      .joined(separator: "\n")
    let pasted = paste(text, at: anchor, copiedFrom: nil, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Paste Values"))
    return pasted
  }

  /// Paste Formats: each copied format on the cell at the same place from the anchor, repeated
  /// across a selection bigger than the copy; values stay.
  func pasteFormats(_ cells: CopiedCells, into range: CellRange, undoManager: UndoManager?) {
    let block = cells.rows.map { $0.map(\.format) }
    let height = block.count
    let width = block.map(\.count).max() ?? 0
    guard height > 0, width > 0 else { return }
    let n = range.normalized
    let target: CellRange
    if n.maxRow - n.minRow + 1 >= height, n.maxCol - n.minCol + 1 >= width,
      range.start != range.end
    {
      target = range
    } else {
      target = CellRange(
        start: CellAddress(row: n.minRow, col: n.minCol),
        end: CellAddress(row: n.minRow + height - 1, col: n.minCol + width - 1))
    }
    let t = target.normalized
    updateFormat(target, actionName: "Paste Formats", undoManager: undoManager) { address, format in
      let r = (address.row - t.minRow) % height
      let c = (address.col - t.minCol) % width
      guard c < block[r].count else { return }
      format = block[r][c] ?? CellFormat()
    }
  }

  /// Paste Transposed: rows become columns; formulas move with their cells; formats come along.
  func pasteTransposed(_ cells: CopiedCells, at anchor: CellAddress, undoManager: UndoManager?)
    -> CellRange?
  {
    let height = cells.rows.count
    let width = cells.rows.map(\.count).max() ?? 0
    guard height > 0, width > 0 else { return nil }
    var grid = Array(repeating: Array(repeating: "", count: height), count: width)
    var formats: [[CellFormat?]] = Array(
      repeating: Array(repeating: nil, count: height), count: width)
    for (r, row) in cells.rows.enumerated() {
      for (c, cell) in row.enumerated() {
        let sourceRow = r < cells.sourceRows.count ? cells.sourceRows[r] : cells.originRow + r
        let rowDelta = (anchor.row + c) - sourceRow
        let colDelta = (anchor.col + r) - (cells.originCol + c)
        grid[c][r] =
          FormulaSyntax.isFormula(cell.raw)
          ? FormulaRewriter.adjust(cell.raw, rowDelta: rowDelta, colDelta: colDelta) : cell.raw
        formats[c][r] = cell.format
      }
    }
    let text = grid.map { $0.map(Self.tsvField).joined(separator: "\t") }.joined(separator: "\n")
    // Already moved, so pasted where it lands with no further shift.
    let pasted = paste(
      text, at: anchor, copiedFrom: anchor, formats: formats, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Paste Transposed"))
    return pasted
  }

  private static func tsvField(_ text: String) -> String {
    text.contains("\t") || text.contains("\n") || text.contains("\"")
      ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
  }

  // MARK: - Hide and Unhide (the Mac's `SpreadsheetViewModel+Hidden`)

  enum HideAxis {
    case rows, columns
  }

  private func hidden(_ axis: HideAxis, in sheet: Sheet) -> Set<Int> {
    axis == .rows ? sheet.fileExtras.hiddenRows : sheet.fileExtras.hiddenColumns
  }

  /// Whether rows or columns hidden inside `range`, or just next to it, can be shown.
  func canUnhide(_ axis: HideAxis, around range: CellRange) -> Bool {
    let set = hidden(axis, in: activeSheet)
    guard !set.isEmpty else { return false }
    let n = range.normalized
    let low = axis == .rows ? n.minRow : n.minCol
    let high = axis == .rows ? n.maxRow : n.maxCol
    return set.contains { $0 >= low - 1 && $0 <= high + 1 }
  }

  /// Hides the rows or columns `range` covers, keeping at least one showing.
  func hide(_ axis: HideAxis, _ range: CellRange, undoManager: UndoManager?) {
    let n = range.normalized
    let low = axis == .rows ? n.minRow : n.minCol
    let high = axis == .rows ? n.maxRow : n.maxCol
    // A whole column selected covers every row; one past the filled part is enough to hide.
    guard high >= low, high - low <= 100_000 else { return }
    let sheet = activeSheet
    let total = axis == .rows ? sheet.effectiveRowCount : sheet.effectiveColumnCount
    guard (high - low + 1) + hidden(axis, in: sheet).count < max(total, 2) else { return }
    updateHidden(axis, actionName: axis == .rows ? "Hide Rows" : "Hide Columns", undoManager) {
      $0.formUnion(low...high)
    }
  }

  /// Shows the hidden rows or columns inside `range` and the hidden runs touching it.
  func unhide(_ axis: HideAxis, around range: CellRange, undoManager: UndoManager?) {
    let n = range.normalized
    let low = axis == .rows ? n.minRow : n.minCol
    let high = axis == .rows ? n.maxRow : n.maxCol
    updateHidden(axis, actionName: axis == .rows ? "Unhide Rows" : "Unhide Columns", undoManager) {
      hidden in
      var lower = low - 1
      while hidden.contains(lower) { lower -= 1 }
      var upper = high + 1
      while hidden.contains(upper) { upper += 1 }
      hidden = hidden.filter { $0 <= lower || $0 >= upper }
    }
  }

  /// Shows the run of hidden rows or columns that includes `index`, as the marks in the headers
  /// do.
  func unhideRun(_ axis: HideAxis, containing index: Int, undoManager: UndoManager?) {
    updateHidden(axis, actionName: axis == .rows ? "Unhide Rows" : "Unhide Columns", undoManager) {
      hidden in
      guard hidden.contains(index) else { return }
      var lower = index
      while hidden.contains(lower - 1) { lower -= 1 }
      var upper = index
      while hidden.contains(upper + 1) { upper += 1 }
      hidden = hidden.filter { $0 < lower || $0 > upper }
    }
  }

  /// SUBTOTAL(10x) and AGGREGATE skip hidden rows, so they are worked out again.
  private func updateHidden(
    _ axis: HideAxis, actionName: String, _ undoManager: UndoManager?,
    _ change: (inout Set<Int>) -> Void
  ) {
    guard
      refusal(
        [], structural: true, permission: axis == .rows ? .formatRows : .formatColumns) == nil
    else { return }
    var copy = workbook
    var sheet = copy.activeSheet
    let before = sheet.fileExtras
    switch axis {
    case .rows: change(&sheet.fileExtras.hiddenRows)
    case .columns: change(&sheet.fileExtras.hiddenColumns)
    }
    guard sheet.fileExtras != before else { return }
    copy.activeSheet = sheet
    replace(with: copy, changed: Self.subtotalReaders(in: sheet), undoManager: undoManager)
    undoManager?.setActionName(actionName)
  }

  /// After a typed change, a filtered list hides or shows the edited rows again.
  private func refreshFilteredRows() {
    guard let state = filter, state.hasCriteria else { return }
    let sheet = workbook.activeSheet
    let hidden = hiddenRows(for: state, in: sheet)
    guard hidden != sheet.fileExtras.filteredRows else { return }
    var copy = workbook
    var updated = copy.activeSheet
    updated.fileExtras.filteredRows = hidden
    copy.activeSheet = updated
    workbook = copy
    engine.adoptWorkbook(copy)
    engine.cellsDidChange(Self.subtotalReaders(in: updated), sheet: updated)
    revision &+= 1
  }

  // MARK: - Rows, columns, sort and sheets (the engine's commands, as on the Mac)

  func insertRows(at index: Int, count: Int, undoManager: UndoManager?) {
    structural("sheet.insertRows", index: index, count: count, name: "Insert Rows", undoManager)
  }

  func deleteRows(at index: Int, count: Int, undoManager: UndoManager?) {
    structural("sheet.deleteRows", index: index, count: count, name: "Delete Rows", undoManager)
  }

  /// Delete Rows for rows apart (Select Blank Cells): the lowest first, so the rest stay put,
  /// in one step for Undo.
  func deleteRows(_ runs: [ClosedRange<Int>], undoManager: UndoManager?) {
    guard runs.count > 1 else {
      if let run = runs.first {
        deleteRows(at: run.lowerBound, count: run.count, undoManager: undoManager)
      }
      return
    }
    undoManager?.beginUndoGrouping()
    for run in runs.sorted(by: { $0.lowerBound > $1.lowerBound }) {
      deleteRows(at: run.lowerBound, count: run.count, undoManager: undoManager)
    }
    undoManager?.endUndoGrouping()
    undoManager?.setActionName(String(localized: "Delete Rows"))
  }

  func insertColumns(at index: Int, count: Int, undoManager: UndoManager?) {
    structural(
      "sheet.insertColumns", index: index, count: count, name: "Insert Columns", undoManager)
  }

  func deleteColumns(at index: Int, count: Int, undoManager: UndoManager?) {
    structural(
      "sheet.deleteColumns", index: index, count: count, name: "Delete Columns", undoManager)
  }

  private func structural(
    _ id: String, index: Int, count: Int, name: String, _ undoManager: UndoManager?
  ) {
    let permission: SheetProtection.Permission =
      switch id {
      case "sheet.insertRows": .insertRows
      case "sheet.deleteRows": .deleteRows
      case "sheet.insertColumns": .insertColumns
      default: .deleteColumns
      }
    guard refusal([], structural: true, permission: permission) == nil else { return }
    _ = run(
      id,
      ["sheet": workbook.activeSheet.name, "index": String(index), "count": String(count)],
      changed: nil, actionName: name, undoManager: undoManager)
  }

  /// Sorts the rows of a range by one of its columns. One cell selected sorts the block in use;
  /// a whole column sorts only the rows in use. A first row with no numbers is a header and
  /// stays put, as on the Mac (`rangeLooksLikeItHasHeader`).
  func sort(_ range: CellRange, byColumn column: Int, ascending: Bool, undoManager: UndoManager?) {
    guard let block = sortBlock(range) else { return }
    sort(
      block, levels: [SortLevel(column: column, ascending: ascending)],
      header: guessesHeader(block), undoManager: undoManager)
  }

  /// One key of a sort: a column, and which way.
  struct SortLevel: Equatable, Identifiable {
    var id = UUID()
    var column: Int
    var ascending: Bool
  }

  /// What a sort or a new table works on: the selection, cut to the cells in use, or the block
  /// of filled cells around one selected cell, as the Mac does (a blank row ends it).
  func sortBlock(_ range: CellRange) -> CellRange? {
    guard let used = activeSheet.populatedBounds?.normalized else { return nil }
    var n = range.normalized
    if range.start == range.end {
      guard let region = contiguousRegion(around: range.start) else { return nil }
      n = region.normalized
    } else {
      n = (n.minRow, min(n.maxRow, used.maxRow), n.minCol, min(n.maxCol, used.maxCol))
    }
    guard n.maxRow > n.minRow, n.maxCol >= n.minCol else { return nil }
    return CellRange(
      start: CellAddress(row: n.minRow, col: n.minCol),
      end: CellAddress(row: n.maxRow, col: n.maxCol))
  }

  /// The filled block around a cell, growing while a neighbouring row or column has something in
  /// it (the Mac's `contiguousRegion`); an empty cell gives the cells in use when it's inside them.
  func contiguousRegion(around seed: CellAddress) -> CellRange? {
    let sheet = activeSheet
    func filled(_ row: Int, _ col: Int) -> Bool {
      !sheet.cell(at: CellAddress(row: row, col: col)).raw.isEmpty
    }
    guard filled(seed.row, seed.col) else {
      if let bounds = sheet.populatedBounds, bounds.contains(seed) { return bounds }
      return nil
    }
    var minRow = seed.row
    var maxRow = seed.row
    var minCol = seed.col
    var maxCol = seed.col
    let rowLimit = sheet.effectiveRowCount - 1
    let colLimit = sheet.effectiveColumnCount - 1
    var grew = true
    while grew {
      grew = false
      while minRow > 0, (minCol...maxCol).contains(where: { filled(minRow - 1, $0) }) {
        minRow -= 1
        grew = true
      }
      while maxRow < rowLimit, (minCol...maxCol).contains(where: { filled(maxRow + 1, $0) }) {
        maxRow += 1
        grew = true
      }
      while minCol > 0, (minRow...maxRow).contains(where: { filled($0, minCol - 1) }) {
        minCol -= 1
        grew = true
      }
      while maxCol < colLimit, (minRow...maxRow).contains(where: { filled($0, maxCol + 1) }) {
        maxCol += 1
        grew = true
      }
    }
    return CellRange(
      start: CellAddress(row: minRow, col: minCol), end: CellAddress(row: maxRow, col: maxCol))
  }

  /// A first row with no numbers is taken as headers.
  func guessesHeader(_ block: CellRange) -> Bool {
    let n = block.normalized
    for col in n.minCol...n.maxCol {
      if case .number = value(at: CellAddress(row: n.minRow, col: col)) { return false }
    }
    return true
  }

  /// Sort… with several keys, as the Mac's Sort Range: the first level, then the rest to break
  /// ties. One Undo step.
  func sort(
    _ block: CellRange, levels: [SortLevel], header: Bool, undoManager: UndoManager?
  ) {
    let n = block.normalized
    guard let first = levels.first, refusal([], structural: true, permission: .sort) == nil
    else { return }
    func clamp(_ col: Int) -> Int { min(max(col, n.minCol), n.maxCol) }
    _ = run(
      "data.sort",
      [
        "sheet": activeSheet.name, "range": block.a1Label, "column": String(clamp(first.column)),
        "ascending": first.ascending ? "true" : "false", "header": header ? "true" : "false",
        "then": levels.dropFirst().map { "\(clamp($0.column)):\($0.ascending ? "asc" : "desc")" }
          .joined(separator: ","),
      ],
      changed: nil, actionName: "Sort", undoManager: undoManager)
  }

  @discardableResult
  func renameSheet(at index: Int, to name: String, undoManager: UndoManager?) -> Bool {
    guard workbook.sheets.indices.contains(index) else { return false }
    return run(
      "sheet.rename", ["sheet": workbook.sheets[index].name, "name": name], changed: nil,
      actionName: "Rename Sheet", undoManager: undoManager)
  }

  func deleteSheet(at index: Int, undoManager: UndoManager?) {
    guard workbook.sheets.indices.contains(index), workbook.sheets.count > 1 else { return }
    _ = run(
      "sheet.delete", ["sheet": workbook.sheets[index].name], changed: nil,
      actionName: "Delete Sheet", undoManager: undoManager)
  }

  /// Colors a sheet's tab, as the Mac's tab menu does; saved in the sheet as other apps keep it.
  func setTabColor(_ hex: String?, at index: Int, undoManager: UndoManager?) {
    guard workbook.sheets.indices.contains(index),
      workbook.sheets[index].fileExtras.tabColorHex != hex
    else { return }
    var copy = workbook
    copy.sheets[index].fileExtras.tabColorHex = hex
    replace(with: copy, changed: [], undoManager: undoManager)
    undoManager?.setActionName(hex == nil ? "Remove Tab Color" : "Tab Color")
  }

  /// Hides or shows a sheet's tab, as on the Mac. The last sheet showing can't be hidden; hiding
  /// the sheet in front brings another forward.
  func setSheetHidden(_ hidden: Bool, at index: Int, undoManager: UndoManager?) {
    guard workbook.sheets.indices.contains(index),
      workbook.sheets[index].isHidden != hidden
    else { return }
    if hidden, workbook.sheets.filter({ !$0.isHidden }).count <= 1 { return }
    var copy = workbook
    copy.sheets[index].fileExtras.visibility = hidden ? .hidden : .visible
    if hidden, copy.activeSheetIndex == index,
      let next = copy.sheets.indices.first(where: { !copy.sheets[$0].isHidden })
    {
      copy.activeSheetIndex = next
    }
    if !hidden { copy.activeSheetIndex = index }
    replace(with: copy, changed: nil, undoManager: undoManager)
    undoManager?.setActionName(hidden ? "Hide Sheet" : "Unhide Sheet")
  }

  /// Sheets hidden from the tabs, for Unhide.
  var hiddenSheets: [(index: Int, name: String)] {
    workbook.sheets.enumerated().compactMap { index, sheet in
      sheet.fileExtras.visibility == .hidden ? (index, sheet.name) : nil
    }
  }

  func addSheet(undoManager: UndoManager?) {
    guard run("sheet.add", [:], changed: nil, actionName: "Add Sheet", undoManager: undoManager)
    else { return }
    selectSheet(workbook.sheets.count - 1)
  }

  /// Applies one engine command and registers its undo, which also marks the file as changed.
  /// `changed` is the cells it typed into on the active sheet; nil for a change to the structure.
  private func run(
    _ id: String, _ arguments: [String: String], changed: [CellAddress]?, actionName: String,
    undoManager: UndoManager?
  ) -> Bool {
    var copy = workbook
    guard commands.apply(id: id, arguments: arguments, to: &copy).ok else { return false }
    replace(with: copy, changed: changed, undoManager: undoManager)
    undoManager?.setActionName(actionName)
    return true
  }

  /// Replaces the sheet's conditional formatting rules: one Undo step. Refused when protected.
  func setConditionalFormats(
    _ rules: [ConditionalFormatRule], actionName: String, undoManager: UndoManager?
  ) {
    guard activeSheet.conditionalFormats != rules,
      refusal([], structural: true, permission: .formatCells) == nil
    else { return }
    var copy = workbook
    copy.activeSheet.conditionalFormats = rules
    replace(with: copy, changed: [], undoManager: undoManager)
    undoManager?.setActionName(actionName)
  }

  /// A change to rows or structure made outside `run`: one Undo step, everything recalculated.
  func replaceRebuilding(with new: Workbook, undoManager: UndoManager?) {
    replace(with: new, changed: nil, undoManager: undoManager)
  }

  /// A change to the sheet's rules or settings, not its cells: one Undo step.
  func replaceKeepingCells(
    with new: Workbook, changed: [CellAddress] = [], undoManager: UndoManager?
  ) {
    replace(with: new, changed: changed, undoManager: undoManager)
  }

  private func replace(with new: Workbook, changed: [CellAddress]?, undoManager: UndoManager?) {
    let old = workbook
    workbook = new
    if let changed, old.activeSheetIndex == new.activeSheetIndex,
      old.sheets.count == new.sheets.count
    {
      // Cells on one sheet changed; the engine works out what depends on them.
      engine.adoptWorkbook(new)
      engine.cellsDidChange(changed, sheet: new.activeSheet)
    } else {
      engine.rebuild(workbook: new, trustImportedCaches: false)
    }
    revision &+= 1
    syncSpills()
    // Undo and Redo put back the whole workbook as it was. When only cells on the sheet
    // changed, only those are worked out again; a full rebuild of a 114,000-formula workbook
    // marked every result stale.
    let undoChanged = changed.flatMap { cells in
      old.activeSheetIndex == new.activeSheetIndex && old.sheets.count == new.sheets.count
        ? cells : nil
    }
    undoManager?.registerUndo(withTarget: self) { document in
      document.replace(with: old, changed: undoChanged, undoManager: undoManager)
    }
  }
}

/// Spark Grid's copied cells, encoded as the Mac encodes them (`SpreadsheetClipboard.CellsPayload`
/// in the Mac app); the names must stay the same for copies between the two apps.
struct CopiedCells: Codable, Equatable {
  struct Cell: Codable, Equatable {
    var raw: String
    var value: String
    var format: CellFormat?
  }

  var originRow: Int
  var originCol: Int
  var rows: [[Cell]]
  var sourceRows: [Int]

  /// The pasteboard types, as the Mac names them.
  static let cellsType = "app.sparkgrid.cells"
  static let formulaGridType = "app.sparkgrid.formula-grid"

  /// `SpreadsheetClipboard.FormulaGridPayload` on the Mac.
  struct FormulaGrid: Codable, Equatable {
    var originRow: Int
    var originCol: Int
    var grid: [[String]]
  }
}
