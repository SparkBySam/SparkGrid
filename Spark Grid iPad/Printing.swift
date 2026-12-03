import SparkGridCore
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

  /// The print panel, as other iPad apps show it; it also offers Save to Files as PDF.
  @MainActor static func print(_ document: WorkbookDocument, name: String, wholeWorkbook: Bool) {
    let controller = UIPrintInteractionController.shared
    let info = UIPrintInfo.printInfo()
    info.jobName = name
    info.outputType = .general
    info.orientation = .landscape
    controller.printInfo = info
    controller.printFormatter = formatter(document, name: name, wholeWorkbook: wholeWorkbook)
    controller.present(animated: true)
  }

  /// A PDF of the sheet (or workbook) on US Letter, landscape, for Share.
  @MainActor static func pdf(_ document: WorkbookDocument, name: String, wholeWorkbook: Bool)
    -> URL?
  {
    let renderer = UIPrintPageRenderer()
    renderer.addPrintFormatter(
      formatter(document, name: name, wholeWorkbook: wholeWorkbook), startingAtPageAt: 0)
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
