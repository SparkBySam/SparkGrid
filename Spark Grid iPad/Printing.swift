import SparkGridCore
import SwiftUI
import UIKit

/// Print… and Export as PDF on iPad (Nov 24). The Mac draws pages with AppKit; here the engine's
/// HTML export (the same as Share a Copy › Web page) is laid out on pages by iPadOS, so cell
/// formats, fills and number formats carry over.
enum WorkbookPrinting {
  /// The page formatter for the sheet in front, or the whole workbook.
  @MainActor static func formatter(_ document: WorkbookDocument, name: String, wholeWorkbook: Bool)
    -> UIMarkupTextPrintFormatter
  {
    let prepared = FormulaCacheWriter.prepare(
      document.workbook, stamp: document.engine.formulaSaveStamp())
    var book = prepared
    if !wholeWorkbook {
      book.sheets = [prepared.activeSheet]
      book.activeSheetIndex = 0
    }
    // Each sheet's print area and page breaks (Nov 25).
    let html = HTMLExporter.export(book, title: name, forPrinting: true)
    let formatter = UIMarkupTextPrintFormatter(markupText: html)
    formatter.perPageContentInsets = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
    return formatter
  }

  /// The cells' pages, then the charts and pictures of the sheets printed.
  @MainActor static func renderer(_ document: WorkbookDocument, name: String, wholeWorkbook: Bool)
    -> WorkbookPrintRenderer
  {
    let sheets = wholeWorkbook ? document.workbook.sheets : [document.workbook.activeSheet]
    let renderer = WorkbookPrintRenderer(
      drawings: sheets.filter { !$0.isHidden }.flatMap { drawings(on: $0, document: document) })
    renderer.addPrintFormatter(
      formatter(document, name: name, wholeWorkbook: wholeWorkbook), startingAtPageAt: 0)
    return renderer
  }

  /// The sheet's charts and pictures as pictures for the page, in the order they sit on the sheet,
  /// at their size there. Print and PDF left them out (1.10 bug hunt, Dec 8): the page formatter
  /// lays out cells only and does not load pictures.
  @MainActor static func drawings(on sheet: Sheet, document: WorkbookDocument)
    -> [WorkbookPrintRenderer.Drawing]
  {
    func width(_ col: Int) -> CGFloat {
      sheet.isColumnHidden(col)
        ? 0 : sheet.columnWidth(for: col, default: Workbook.defaultColumnWidth)
    }
    func height(_ row: Int) -> CGFloat {
      sheet.isRowHidden(row) ? 0 : sheet.rowHeight(for: row, default: Workbook.defaultRowHeight)
    }
    func span(_ from: DrawingMarker, _ to: DrawingMarker) -> CGSize {
      let columns = from.col < to.col ? (from.col..<to.col).reduce(0) { $0 + width($1) } : 0
      let rows = from.row < to.row ? (from.row..<to.row).reduce(0) { $0 + height($1) } : 0
      return CGSize(
        width: columns + CGFloat(to.colOffset - from.colOffset) / 12_700,
        height: rows + CGFloat(to.rowOffset - from.rowOffset) / 12_700)
    }
    var placed: [(row: Int, col: Int, drawing: WorkbookPrintRenderer.Drawing)] = []
    for picture in sheet.images {
      guard let image = UIImage(data: picture.imageData) else { continue }
      let size = CGSize(
        width: SheetImage.points(fromEMU: picture.widthEMU),
        height: SheetImage.points(fromEMU: picture.heightEMU))
      guard size.width >= 1, size.height >= 1 else { continue }
      placed.append(
        (
          picture.anchorRow, picture.anchorCol,
          WorkbookPrintRenderer.Drawing(image: image, size: size)
        ))
    }
    for placement in document.chartPlacements(on: sheet) {
      let size =
        placement.to.map { span(placement.from, $0) } ?? placement.size
        ?? CGSize(width: 480, height: 288)
      guard size.width >= 1, size.height >= 1 else { continue }
      let card = ChartCardView(
        chart: placement.chart, revision: document.revision, series: { document.chartSeries($0) })
      let renderer = ImageRenderer(
        content: card.frame(width: size.width, height: size.height)
          .environment(\.colorScheme, .light))
      renderer.scale = 3
      guard let image = renderer.uiImage else { continue }
      placed.append(
        (
          placement.from.row, placement.from.col,
          WorkbookPrintRenderer.Drawing(image: image, size: size)
        ))
    }
    return placed.sorted { ($0.row, $0.col) < ($1.row, $1.col) }.map(\.drawing)
  }

  /// The print panel, as other iPad apps show it; it also offers Save to Files as PDF.
  @MainActor static func print(_ document: WorkbookDocument, name: String, wholeWorkbook: Bool) {
    let controller = UIPrintInteractionController.shared
    let info = UIPrintInfo.printInfo()
    info.jobName = name
    info.outputType = .general
    info.orientation = .landscape
    controller.printInfo = info
    controller.printPageRenderer = renderer(document, name: name, wholeWorkbook: wholeWorkbook)
    controller.present(animated: true)
  }

  /// A PDF of the sheet (or workbook) on US Letter, landscape, for Share.
  @MainActor static func pdf(_ document: WorkbookDocument, name: String, wholeWorkbook: Bool)
    -> URL?
  {
    let renderer = renderer(document, name: name, wholeWorkbook: wholeWorkbook)
    let page = CGRect(x: 0, y: 0, width: 792, height: 612)
    renderer.setValue(page, forKey: "paperRect")
    renderer.setValue(page.insetBy(dx: 0, dy: 0), forKey: "printableRect")
    let data = NSMutableData()
    UIGraphicsBeginPDFContextToData(data, page, [kCGPDFContextTitle as String: name])
    renderer.prepare(forDrawingPages: NSRange(location: 0, length: renderer.numberOfPages))
    for index in 0..<renderer.numberOfPages {
      UIGraphicsBeginPDFPage()
      renderer.drawPage(at: index, in: UIGraphicsGetPDFContextBounds())
    }
    UIGraphicsEndPDFContext()
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("PDF-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(name.isEmpty ? "Workbook" : name)
      .appendingPathExtension("pdf")
    return (try? data.write(to: url, options: .atomic)) == nil ? nil : url
  }
}

/// The page formatter's pages of cells, then pages of charts and pictures, each at its size on
/// the sheet or shrunk to fit, top to bottom.
final class WorkbookPrintRenderer: UIPrintPageRenderer {
  struct Drawing {
    let image: UIImage
    /// Size on the sheet, in points.
    let size: CGSize
  }

  let drawings: [Drawing]
  /// Margin around the drawings, as the cells' pages have.
  static let inset: CGFloat = 36
  private static let gap: CGFloat = 18

  init(drawings: [Drawing]) {
    self.drawings = drawings
    super.init()
  }

  private var cellPages: Int { super.numberOfPages }

  override var numberOfPages: Int { cellPages + Self.pages(drawings, in: area).count }

  private var area: CGRect {
    printableRect.insetBy(dx: Self.inset, dy: Self.inset)
  }

  /// Where each drawing goes, page by page, in `area`'s coordinates.
  static func pages(_ drawings: [Drawing], in area: CGRect) -> [[(Drawing, CGRect)]] {
    guard area.width > 1, area.height > 1 else { return [] }
    var pages: [[(Drawing, CGRect)]] = []
    var current: [(Drawing, CGRect)] = []
    var y = area.minY
    for drawing in drawings where drawing.size.width >= 1 && drawing.size.height >= 1 {
      let scale = min(1, area.width / drawing.size.width, area.height / drawing.size.height)
      let size = CGSize(width: drawing.size.width * scale, height: drawing.size.height * scale)
      if !current.isEmpty, y + size.height > area.maxY {
        pages.append(current)
        current = []
        y = area.minY
      }
      current.append((drawing, CGRect(origin: CGPoint(x: area.minX, y: y), size: size)))
      y += size.height + gap
    }
    if !current.isEmpty { pages.append(current) }
    return pages
  }

  override func drawPage(at pageIndex: Int, in printableRect: CGRect) {
    let cells = cellPages
    guard pageIndex >= cells else {
      super.drawPage(at: pageIndex, in: printableRect)
      return
    }
    let pages = Self.pages(drawings, in: area)
    guard pages.indices.contains(pageIndex - cells) else { return }
    for (drawing, rect) in pages[pageIndex - cells] {
      drawing.image.draw(in: rect)
    }
  }
}
