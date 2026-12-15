import AppKit
import SparkGridCore
import SwiftUI

/// A chart or picture on a printed sheet. Printing and Export as PDF drew cells only, so a sheet
/// with a chart printed without it (1.10 bug hunt, Dec 8). Charts are drawn once, as vector PDF,
/// when the pages are made; the print view places each one at its cell anchor.
struct SpreadsheetPrintDrawing: Equatable {
  let image: NSImage
  let anchorRow: Int
  let anchorCol: Int
  /// Distance from the anchor cell's top-left corner, in points.
  let offset: CGSize
  let size: CGSize
  /// The last cell it covers, so a printed range can grow to take it in.
  let lastRow: Int
  let lastCol: Int
}

extension SpreadsheetPrintDrawing {
  /// Column widths and row heights at 100%, as the grid lays them out.
  struct SheetMetrics {
    let sheet: Sheet

    func width(_ col: Int) -> CGFloat {
      sheet.fileExtras.hiddenColumns.contains(col)
        ? 0 : sheet.columnWidth(for: col, default: Workbook.defaultColumnWidth)
    }

    func height(_ row: Int) -> CGFloat {
      sheet.isRowHidden(row) ? 0 : sheet.rowHeight(for: row, default: Workbook.defaultRowHeight)
    }

    /// Distance from the left edge of `from` to the left edge of `to`.
    func span(fromColumn from: Int, to: Int) -> CGFloat {
      guard to > from else { return to < from ? -span(fromColumn: to, to: from) : 0 }
      return (from..<to).reduce(0) { $0 + width($1) }
    }

    func span(fromRow from: Int, to: Int) -> CGFloat {
      guard to > from else { return to < from ? -span(fromRow: to, to: from) : 0 }
      return (from..<to).reduce(0) { $0 + height($1) }
    }

    /// The cell that holds a point `distance` past the left edge of `start`.
    func lastColumn(from start: Int, covering distance: CGFloat) -> Int {
      var col = start
      var x = width(col)
      while x < distance - 0.5, col < A1Reference.maxColumns - 1 {
        col += 1
        x += width(col)
      }
      return col
    }

    func lastRow(from start: Int, covering distance: CGFloat) -> Int {
      var row = start
      var y = height(row)
      while y < distance - 0.5, row < A1Reference.maxRows - 1 {
        row += 1
        y += height(row)
      }
      return row
    }
  }

  init(
    image: NSImage, anchorRow: Int, anchorCol: Int, offset: CGSize, size: CGSize,
    metrics: SheetMetrics
  ) {
    self.init(
      image: image, anchorRow: anchorRow, anchorCol: anchorCol, offset: offset, size: size,
      lastRow: metrics.lastRow(from: anchorRow, covering: offset.height + size.height),
      lastCol: metrics.lastColumn(from: anchorCol, covering: offset.width + size.width))
  }

  /// The charts and pictures on `sheet`, ready to print. Charts read their cells through a view
  /// model showing that sheet: `viewModel` when it is the active one, else a copy.
  @MainActor
  static func drawings(on sheet: Sheet, viewModel: SpreadsheetViewModel)
    -> [SpreadsheetPrintDrawing]
  {
    let metrics = SheetMetrics(sheet: sheet)
    var result = pictures(on: sheet, metrics: metrics)
    let hasCharts = !sheet.charts.isEmpty || !sheet.fileExtras.foreignCharts.isEmpty
    guard hasCharts else { return result }
    let source: SpreadsheetViewModel
    if viewModel.activeSheet.id == sheet.id {
      source = viewModel
    } else if let index = viewModel.workbook.sheets.firstIndex(where: { $0.id == sheet.id }) {
      var workbook = viewModel.workbook
      workbook.activeSheetIndex = index
      source = SpreadsheetViewModel(workbook: workbook)
    } else {
      return result
    }
    result += charts(on: sheet, from: source, metrics: metrics)
    result += importedCharts(from: source, metrics: metrics)
    return result
  }

  private static func pictures(on sheet: Sheet, metrics: SheetMetrics) -> [SpreadsheetPrintDrawing]
  {
    sheet.images.compactMap { picture in
      guard let image = NSImage(data: picture.imageData) else { return nil }
      let size = CGSize(
        width: SheetImage.points(fromEMU: picture.widthEMU),
        height: SheetImage.points(fromEMU: picture.heightEMU))
      guard size.width >= 1, size.height >= 1 else { return nil }
      return SpreadsheetPrintDrawing(
        image: image, anchorRow: picture.anchorRow, anchorCol: picture.anchorCol,
        offset: CGSize(
          width: SheetImage.points(fromEMU: picture.colOffsetEMU),
          height: SheetImage.points(fromEMU: picture.rowOffsetEMU)),
        size: size, metrics: metrics)
    }
  }

  @MainActor
  private static func charts(
    on sheet: Sheet, from viewModel: SpreadsheetViewModel, metrics: SheetMetrics
  ) -> [SpreadsheetPrintDrawing] {
    sheet.charts.compactMap { chart in
      // Measured from the anchor cell's corner: x and y of the anchor are zero.
      let rect = OnSheetChartGeometry.frame(
        anchorRow: chart.anchorRow, anchorCol: chart.anchorCol,
        rowSpan: chart.rowSpan, colSpan: chart.colSpan,
        rowCount: A1Reference.maxRows, columnCount: A1Reference.maxColumns,
        originXOffset: chart.originXOffset, originYOffset: chart.originYOffset,
        endXOffset: chart.endXOffset, endYOffset: chart.endYOffset,
        xForColumn: { metrics.span(fromColumn: chart.anchorCol, to: $0) },
        yForRow: { metrics.span(fromRow: chart.anchorRow, to: $0) },
        columnWidth: { metrics.width($0) },
        rowHeight: { metrics.height($0) })
      guard rect.width >= 1, rect.height >= 1 else { return nil }
      let card = OnSheetChartCard(chart: chart, viewModel: viewModel, hover: nil, exporting: true)
      guard let image = vectorImage(card, size: rect.size) else { return nil }
      return SpreadsheetPrintDrawing(
        image: image, anchorRow: chart.anchorRow, anchorCol: chart.anchorCol,
        offset: CGSize(width: rect.minX, height: rect.minY), size: rect.size, metrics: metrics)
    }
  }

  @MainActor
  private static func importedCharts(from viewModel: SpreadsheetViewModel, metrics: SheetMetrics)
    -> [SpreadsheetPrintDrawing]
  {
    viewModel.importedChartPlacements.compactMap { placement in
      let from = placement.from
      let offset = CGSize(
        width: CGFloat(from.colOffset) / 12_700, height: CGFloat(from.rowOffset) / 12_700)
      let size: CGSize
      if let to = placement.to {
        size = CGSize(
          width: metrics.span(fromColumn: from.col, to: to.col) + CGFloat(to.colOffset) / 12_700
            - offset.width,
          height: metrics.span(fromRow: from.row, to: to.row) + CGFloat(to.rowOffset) / 12_700
            - offset.height)
      } else {
        size = placement.size ?? CGSize(width: 480, height: 288)
      }
      guard size.width >= 1, size.height >= 1 else { return nil }
      let card = ImportedChartCard(
        placement: placement, series: viewModel.importedChartSeries(placement.chart),
        viewModel: viewModel, hover: nil, exporting: true)
      guard let image = vectorImage(card, size: size) else { return nil }
      return SpreadsheetPrintDrawing(
        image: image, anchorRow: from.row, anchorCol: from.col, offset: offset, size: size,
        metrics: metrics)
    }
  }

  /// `view` drawn into a one-page PDF, so print and PDF export keep the chart's text and lines
  /// sharp. Always light, as paper is.
  @MainActor
  static func vectorImage<Content: View>(_ view: Content, size: CGSize) -> NSImage? {
    let renderer = ImageRenderer(
      content: view.frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .light))
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    guard let consumer = CGDataConsumer(data: data as CFMutableData),
      let context = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return nil }
    renderer.render { _, draw in
      context.beginPDFPage(nil)
      draw(context)
      context.endPDFPage()
    }
    context.closePDF()
    return NSImage(data: data as Data)
  }
}
