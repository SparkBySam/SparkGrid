import AppKit
import Foundation
import SparkGridCore

enum SpreadsheetPrintScope: String, CaseIterable, Identifiable {
  case printArea = "Print area"
  case selectedCells = "Selected cells"
  case populatedCells = "Current sheet"
  case wholeSheet = "Whole sheet"
  case workbook = "Workbook"

  var id: String { rawValue }
}

enum SpreadsheetPrintMarginPreset: String, CaseIterable, Identifiable {
  case normal = "Normal"
  case narrow = "Narrow"
  case wide = "Wide"

  var id: String { rawValue }

  var inset: CGFloat {
    switch self {
    case .normal: 36
    case .narrow: 18
    case .wide: 72
    }
  }
}

enum SpreadsheetPrintPaper: String, CaseIterable, Identifiable {
  case letter = "Letter (8.5\" × 11\")"
  case a4 = "A4"

  var id: String { rawValue }

  var size: NSSize {
    switch self {
    case .letter: NSSize(width: 612, height: 792)
    case .a4: NSSize(width: 595, height: 842)
    }
  }
}

enum SpreadsheetPrintScale: String, CaseIterable, Identifiable {
  case fitToWidth = "Fit to width"
  case fitToPage = "Fit to page"
  case normal = "Normal (100%)"

  var id: String { rawValue }
}

enum SpreadsheetPrintPageOrder: String, CaseIterable, Identifiable {
  case overThenDown = "Over, then down"
  case downThenOver = "Down, then over"

  var id: String { rawValue }
}

enum SpreadsheetPrintHorizontalAlign: String, CaseIterable, Identifiable {
  case left = "Left"
  case center = "Center"
  case right = "Right"

  var id: String { rawValue }
}

enum SpreadsheetPrintVerticalAlign: String, CaseIterable, Identifiable {
  case top = "Top"
  case middle = "Middle"
  case bottom = "Bottom"

  var id: String { rawValue }
}

struct SpreadsheetPrintHeadersFooters: Equatable {
  var pageNumbers = false
  var workbookTitle = false
  var sheetName = false
  var currentDate = false
  var currentTime = false

  var hasAny: Bool {
    pageNumbers || workbookTitle || sheetName || currentDate || currentTime
  }
}

struct SpreadsheetPrintPage: Equatable {
  let sheet: Sheet
  let range: CellRange
  var title: String?
  /// Filter-hidden rows to collapse when printing (matches on-screen view).
  var hiddenRows: Set<Int> = []
  /// Charts and pictures on the sheet, drawn over the cells they sit on.
  var drawings: [SpreadsheetPrintDrawing] = []
}

struct SpreadsheetPrintOptions: Equatable {
  var scope: SpreadsheetPrintScope
  var paper: SpreadsheetPrintPaper
  var isLandscape: Bool
  var scale: SpreadsheetPrintScale
  var margins: SpreadsheetPrintMarginPreset
  var showGridlines: Bool
  /// Column letters and row numbers around the cells.
  var showHeadings: Bool = true
  var pageOrder: SpreadsheetPrintPageOrder
  var horizontalAlign: SpreadsheetPrintHorizontalAlign
  var verticalAlign: SpreadsheetPrintVerticalAlign
  var headersFooters: SpreadsheetPrintHeadersFooters
  var repeatFrozenRows: Bool
  var repeatFrozenColumns: Bool

  /// Document title used for headers/footers (file name without extension when available).
  var documentTitle: String = String(localized: "Untitled")

  static func `default`(
    for viewModel: SpreadsheetViewModel, documentTitle: String = String(localized: "Untitled")
  )
    -> SpreadsheetPrintOptions
  {
    SpreadsheetPrintOptions(
      scope: viewModel.activeSheet.fileExtras.printArea == nil ? .populatedCells : .printArea,
      paper: .letter,
      isLandscape: false,
      scale: .fitToWidth,
      margins: .normal,
      showGridlines: true,
      pageOrder: .overThenDown,
      horizontalAlign: .left,
      verticalAlign: .top,
      headersFooters: SpreadsheetPrintHeadersFooters(),
      repeatFrozenRows: viewModel.activeSheet.frozenRows > 0
        || viewModel.activeSheet.fileExtras.printTitleRows != nil,
      repeatFrozenColumns: viewModel.activeSheet.frozenColumns > 0,
      documentTitle: documentTitle
    )
  }

  /// The rows printed at the top of every page: the sheet's rows to repeat (File > Print Area >
  /// Set Rows to Repeat, or set in the file), else its frozen rows. Files' rows to repeat were
  /// ignored (1.10 bug hunt round two, P2).
  func titleRows(for sheet: Sheet) -> ClosedRange<Int>? {
    guard repeatFrozenRows else { return nil }
    if let rows = sheet.fileExtras.printTitleRows { return rows }
    return sheet.frozenRows > 0 ? 0...(sheet.frozenRows - 1) : nil
  }

  @MainActor
  func pages(for viewModel: SpreadsheetViewModel) -> [SpreadsheetPrintPage] {
    rangePages(for: viewModel).map(withPrintTitles)
  }

  /// `range` grown to take in the drawings past its bottom or right edge, for the scopes that
  /// print what the sheet holds rather than a range the user chose.
  static func covering(_ range: CellRange, _ drawings: [SpreadsheetPrintDrawing]) -> CellRange {
    let n = range.normalized
    let maxRow = drawings.reduce(n.maxRow) { max($0, $1.lastRow) }
    let maxCol = drawings.reduce(n.maxCol) { max($0, $1.lastCol) }
    return CellRange(
      start: CellAddress(row: n.minRow, col: n.minCol), end: CellAddress(row: maxRow, col: maxCol))
  }

  /// Text that runs right past the last filled column prints whole: the cells in use reach over
  /// the empty columns it spills into, as the grid shows it. A long title in A1 was cut at the
  /// edge of the last column (Sam, Dec 9).
  static func coveringOverflow(_ range: CellRange, sheet: Sheet, engine: FormulaEngine)
    -> CellRange
  {
    let n = range.normalized
    var maxCol = n.maxCol
    let inset: CGFloat = 8
    let hiddenColumns = sheet.fileExtras.hiddenColumns
    func width(_ col: Int) -> CGFloat {
      hiddenColumns.contains(col)
        ? 0 : sheet.columnWidth(for: col, default: Workbook.defaultColumnWidth)
    }
    for (address, cell) in sheet.cells {
      guard cell.hasContent, address.row >= n.minRow, address.row <= n.maxRow,
        address.col >= n.minCol, address.col <= n.maxCol, sheet.mergeContaining(address) == nil
      else { continue }
      let value = engine.sheetDisplayValue(at: address, sheet: sheet, cell: cell)
      let format = CellFormatRenderer.resolvingGeneralAlignment(
        cell.format ?? CellFormat(), for: value, keptAsText: cell.isText ?? false)
      guard format.overflowsUnclipped,
        format.horizontalAlign == .left || format.horizontalAlign == .general
      else { continue }
      let text = engine.displayString(at: address, sheet: sheet, format: cell.format)
      let needed = CellFormatRenderer.overflowWidth(for: text, format: format) + inset
      var room = width(address.col)
      guard needed > room else { continue }
      // The text stops at the next filled cell, so only text that reaches the edge counts.
      var col = address.col + 1
      var blocked = false
      while col <= n.maxCol, room < needed {
        if sheet.cell(at: CellAddress(row: address.row, col: col)).hasContent {
          blocked = true
          break
        }
        room += width(col)
        col += 1
      }
      guard !blocked, room < needed else { continue }
      let lastColumn = min(n.maxCol + 64, CSVCodec.maxColumns - 1)
      while col <= lastColumn, room < needed,
        !sheet.cell(at: CellAddress(row: address.row, col: col)).hasContent
      {
        room += width(col)
        maxCol = max(maxCol, col)
        col += 1
      }
    }
    guard maxCol != n.maxCol else { return range }
    return CellRange(
      start: CellAddress(row: n.minRow, col: n.minCol), end: CellAddress(row: n.maxRow, col: maxCol)
    )
  }

  /// A range that starts below the frozen rows (or right of the frozen columns) still gets them
  /// on every page, as other apps print their titles: the range reaches back to take them in,
  /// and the rows or columns between are left off the page. The first page then shows the
  /// titles too, and later pages repeat them as for any range that starts at the top.
  private func withPrintTitles(_ page: SpreadsheetPrintPage) -> SpreadsheetPrintPage {
    var sheet = page.sheet
    let n = page.range.normalized
    var minRow = n.minRow
    var minCol = n.minCol
    var hidden = page.hiddenRows
    if let titles = titleRows(for: sheet), n.minRow > titles.upperBound {
      hidden.formUnion((titles.upperBound + 1)..<n.minRow)
      minRow = titles.lowerBound
    }
    if repeatFrozenColumns, sheet.frozenColumns > 0, n.minCol > sheet.frozenColumns - 1 {
      sheet.fileExtras.hiddenColumns.formUnion(sheet.frozenColumns..<n.minCol)
      minCol = 0
    }
    guard minRow != n.minRow || minCol != n.minCol else { return page }
    return SpreadsheetPrintPage(
      sheet: sheet,
      range: CellRange(
        start: CellAddress(row: minRow, col: minCol), end: CellAddress(row: n.maxRow, col: n.maxCol)
      ),
      title: page.title, hiddenRows: hidden, drawings: page.drawings)
  }

  @MainActor
  private func rangePages(for viewModel: SpreadsheetViewModel) -> [SpreadsheetPrintPage] {
    // Rows a filter hides and rows hidden or folded in a group stay off the page.
    let activeHidden = viewModel.hiddenRowsForPrint().union(
      viewModel.activeSheet.fileExtras.hiddenRows)
    let activeDrawings = SpreadsheetPrintDrawing.drawings(
      on: viewModel.activeSheet, viewModel: viewModel)
    return rangePages(for: viewModel, activeHidden: activeHidden).map { page in
      var page = page
      page.drawings =
        page.sheet.id == viewModel.activeSheet.id
        ? activeDrawings
        : SpreadsheetPrintDrawing.drawings(on: page.sheet, viewModel: viewModel)
      if scope == .populatedCells || scope == .workbook, !page.drawings.isEmpty {
        page = SpreadsheetPrintPage(
          sheet: page.sheet, range: Self.covering(page.range, page.drawings), title: page.title,
          hiddenRows: page.hiddenRows, drawings: page.drawings)
      }
      if scope == .populatedCells || scope == .workbook {
        let wider = Self.coveringOverflow(
          page.range, sheet: page.sheet, engine: viewModel.formulaEngine)
        if wider != page.range {
          page = SpreadsheetPrintPage(
            sheet: page.sheet, range: wider, title: page.title, hiddenRows: page.hiddenRows,
            drawings: page.drawings)
        }
      }
      return page
    }
  }

  @MainActor
  private func rangePages(for viewModel: SpreadsheetViewModel, activeHidden: Set<Int>)
    -> [SpreadsheetPrintPage]
  {
    switch scope {
    case .printArea:
      let sheet = viewModel.activeSheet
      guard let area = sheet.fileExtras.printArea else { return [] }
      return [
        SpreadsheetPrintPage(
          sheet: sheet, range: Self.trimmed(area, to: sheet), hiddenRows: activeHidden)
      ]
    case .selectedCells:
      return [
        SpreadsheetPrintPage(
          sheet: viewModel.activeSheet,
          range: viewModel.selectionRange,
          hiddenRows: activeHidden
        )
      ]
    case .populatedCells:
      let sheet = viewModel.activeSheet
      let range = sheet.populatedBounds ?? sheet.populatedRangeFromOrigin
      return [SpreadsheetPrintPage(sheet: sheet, range: range, hiddenRows: activeHidden)]
    case .wholeSheet:
      let sheet = viewModel.activeSheet
      return [
        SpreadsheetPrintPage(sheet: sheet, range: sheet.wholeSheetRange(), hiddenRows: activeHidden)
      ]
    case .workbook:
      return viewModel.workbook.sheets.compactMap { sheet in
        // A sheet that holds only a chart or picture still prints.
        let hasDrawings =
          !sheet.charts.isEmpty || !sheet.images.isEmpty
          || !sheet.fileExtras.foreignCharts.isEmpty
        guard
          let bounds = sheet.populatedBounds
            ?? (hasDrawings ? CellRange(start: .origin, end: .origin) : nil)
        else { return nil }
        let hidden =
          sheet.id == viewModel.activeSheet.id ? activeHidden : sheet.fileExtras.hiddenRows
        return SpreadsheetPrintPage(
          sheet: sheet, range: bounds, title: sheet.name, hiddenRows: hidden)
      }
    }
  }

  /// A print area of whole columns or rows ends at the sheet's last filled row or column.
  static func trimmed(_ area: CellRange, to sheet: Sheet) -> CellRange {
    let n = area.normalized
    guard let bounds = sheet.populatedBounds?.normalized else { return area }
    let maxRow = max(n.minRow, min(n.maxRow, max(bounds.maxRow, n.minRow)))
    let maxCol = max(n.minCol, min(n.maxCol, max(bounds.maxCol, n.minCol)))
    return CellRange(
      start: CellAddress(row: n.minRow, col: n.minCol), end: CellAddress(row: maxRow, col: maxCol))
  }

  func canUseScope(_ scope: SpreadsheetPrintScope, viewModel: SpreadsheetViewModel) -> Bool {
    switch scope {
    case .printArea:
      return viewModel.activeSheet.fileExtras.printArea != nil
    case .selectedCells, .populatedCells, .wholeSheet:
      return true
    case .workbook:
      return viewModel.workbook.sheets.contains { $0.populatedBounds != nil }
    }
  }

  var pageSize: NSSize {
    let size = paper.size
    return isLandscape ? NSSize(width: size.height, height: size.width) : size
  }

  func fitScale(forContent contentSize: NSSize) -> CGFloat {
    let inset = margins.inset
    let printableWidth = max(1, pageSize.width - inset * 2)
    let printableHeight = max(1, pageSize.height - inset * 2)
    switch scale {
    case .normal:
      return 1.0
    case .fitToWidth:
      return min(1.0, printableWidth / max(contentSize.width, 1))
    case .fitToPage:
      return min(
        1.0,
        printableWidth / max(contentSize.width, 1),
        printableHeight / max(contentSize.height, 1)
      )
    }
  }

  func contentOrigin(contentSize: NSSize, scale: CGFloat) -> NSPoint {
    let inset = margins.inset
    let printableWidth = pageSize.width - inset * 2
    let printableHeight = pageSize.height - inset * 2
    let scaledWidth = contentSize.width * scale
    let scaledHeight = contentSize.height * scale

    let x: CGFloat
    switch horizontalAlign {
    case .left: x = inset
    case .center: x = inset + max(0, (printableWidth - scaledWidth) / 2)
    case .right: x = inset + max(0, printableWidth - scaledWidth)
    }

    let y: CGFloat
    switch verticalAlign {
    case .top: y = inset
    case .middle: y = inset + max(0, (printableHeight - scaledHeight) / 2)
    case .bottom: y = inset + max(0, printableHeight - scaledHeight)
    }

    return NSPoint(x: x, y: y)
  }

  func headerFooterLines(sheetName: String, pageIndex: Int, pageCount: Int) -> (
    header: String, footer: String
  ) {
    var left: [String] = []
    var right: [String] = []

    if headersFooters.workbookTitle { left.append(documentTitle) }
    if headersFooters.sheetName { left.append(sheetName) }

    let formatter = DateFormatter()
    if headersFooters.currentDate {
      formatter.dateStyle = .medium
      formatter.timeStyle = .none
      right.append(formatter.string(from: Date()))
    }
    if headersFooters.currentTime {
      formatter.dateStyle = .none
      formatter.timeStyle = .short
      right.append(formatter.string(from: Date()))
    }
    if headersFooters.pageNumbers {
      right.append("Page \(pageIndex) of \(pageCount)")
    }

    let header = left.joined(separator: "  ·  ")
    let footer = right.joined(separator: "  ·  ")
    return (header, footer)
  }

  func apply(to printInfo: NSPrintInfo) {
    let size = pageSize
    printInfo.paperSize = size
    printInfo.orientation = isLandscape ? .landscape : .portrait
    // Margins are drawn by SpreadsheetPrintPaginatedView.
    printInfo.topMargin = 0
    printInfo.bottomMargin = 0
    printInfo.leftMargin = 0
    printInfo.rightMargin = 0
    printInfo.horizontalPagination = .automatic
    printInfo.verticalPagination = .automatic
    printInfo.isHorizontallyCentered = false
    printInfo.isVerticallyCentered = false
  }
}
