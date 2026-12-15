import SparkGridCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Pictures of workbooks for the start screen (Sam, Nov 24: "add real previews to the recent
/// files and templates"). The top left of the sheet in front, drawn from the Quick Look code's
/// `PreviewPresentation` (values, fills, bold, alignment), off the main thread. A file's picture
/// is kept on disk until the file changes.
enum WorkbookThumbnail {
  /// The card's shape: the sheet area drawn is this many points across, then scaled down.
  static let canvas = CGSize(width: 520, height: 306)

  private static let memory = NSCache<NSString, UIImage>()

  /// A file's picture, from the cache when the file hasn't changed since it was drawn.
  static func image(for url: URL, modified: Date) async -> UIImage? {
    let key = "\(url.path)|\(modified.timeIntervalSince1970)" as NSString
    if let cached = memory.object(forKey: key) { return cached }
    let image = await Task.detached(priority: .utility) { () -> UIImage? in
      let disk = diskURL(for: key as String)
      if let data = try? Data(contentsOf: disk), let image = UIImage(data: data, scale: 2) {
        return image
      }
      let reading = url.startAccessingSecurityScopedResource()
      defer { if reading { url.stopAccessingSecurityScopedResource() } }
      guard let data = try? Data(contentsOf: url) else { return nil }
      let name = url.deletingPathExtension().lastPathComponent
      guard
        let workbook = try? SpreadsheetDocument.workbook(
          from: data, sheetName: name.isEmpty ? "Sheet1" : name,
          contentType: UTType(filenameExtension: url.pathExtension))
      else { return nil }
      let image = render(PreviewPresentation.make(workbook))
      try? FileManager.default.createDirectory(
        at: disk.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? image.pngData()?.write(to: disk, options: .atomic)
      return image
    }.value
    if let image { memory.setObject(image, forKey: key) }
    return image
  }

  /// A template's picture, made from the template itself.
  static func image(for template: WorkbookTemplate) async -> UIImage? {
    let key = "template|\(template.rawValue)" as NSString
    if let cached = memory.object(forKey: key) { return cached }
    let image = await Task.detached(priority: .utility) {
      render(PreviewPresentation.make(template.makeWorkbook()))
    }.value
    memory.setObject(image, forKey: key)
    return image
  }

  /// Raised when pictures are drawn differently, so ones drawn before are drawn again. 2: typed
  /// numbers show as the grid shows them (1.10 round two).
  private static let drawingVersion = 2

  private static func diskURL(for key: String) -> URL {
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    var hash: UInt64 = 1_469_598_103_934_665_603
    for byte in "\(drawingVersion)|\(key)".utf8 {
      hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
    }
    return caches.appendingPathComponent("Thumbnails", isDirectory: true)
      .appendingPathComponent(String(hash, radix: 16) + ".png")
  }

  /// Draws the top left of the sheet in front, light mode, at twice the card's size.
  static func render(_ presentation: PreviewPresentation) -> UIImage {
    let workbook = presentation.workbook
    let index =
      workbook.sheets.indices.contains(workbook.activeSheetIndex)
      ? workbook.activeSheetIndex : 0
    let sheet = workbook.sheets[index]
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    format.opaque = true
    return UIGraphicsImageRenderer(size: canvas, format: format).image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: canvas))
      // The columns and rows that fit.
      var columns: [(x: CGFloat, width: CGFloat)] = []
      var x: CGFloat = 0
      var col = 0
      while x < canvas.width, col < 60 {
        let width =
          sheet.isColumnHidden(col)
          ? 0 : CGFloat(presentation.columnWidth(sheet: index, column: col, default: 80))
        columns.append((x, width))
        x += width
        col += 1
      }
      var rows: [(y: CGFloat, height: CGFloat)] = []
      var y: CGFloat = 0
      var row = 0
      while y < canvas.height, row < 200 {
        let height = sheet.isRowHidden(row) ? 0 : max(sheet.rowHeight(for: row, default: 22), 14)
        rows.append((y, height))
        y += height
        row += 1
      }
      // Fills and grid lines.
      for (r, rowFrame) in rows.enumerated() where rowFrame.height > 0 {
        for (c, colFrame) in columns.enumerated() where colFrame.width > 0 {
          let rect = CGRect(
            x: colFrame.x, y: rowFrame.y, width: colFrame.width, height: rowFrame.height)
          let style = presentation.style(
            sheet: index, at: CellAddress(row: r, col: c), darkMode: false)
          if let fill = style.fill {
            uiColor(fill).setFill()
            context.fill(rect)
          }
          UIColor(white: 0.88, alpha: 1).setStroke()
          context.stroke(rect.insetBy(dx: -0.25, dy: -0.25))
        }
      }
      // Text; left-aligned text runs on over empty cells, as the grid shows it.
      for (r, rowFrame) in rows.enumerated() where rowFrame.height > 0 {
        for (c, colFrame) in columns.enumerated() where colFrame.width > 0 {
          let address = CellAddress(row: r, col: c)
          var text = presentation.text(sheet: index, at: address)
          guard !text.isEmpty else { continue }
          let style = presentation.style(sheet: index, at: address, darkMode: false)
          var traits: UIFontDescriptor.SymbolicTraits = []
          if style.bold { traits.insert(.traitBold) }
          if style.italic { traits.insert(.traitItalic) }
          var font = UIFont.systemFont(ofSize: CGFloat(style.fontSize))
          if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) {
            font = UIFont(descriptor: descriptor, size: CGFloat(style.fontSize))
          }
          let color =
            style.isError ? UIColor.systemRed : style.textColor.map(uiColor) ?? UIColor.black
          let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
          if let number = presentation.generalNumber(sheet: index, at: address) {
            // Rounded to fit, as the grid draws it.
            text = GeneralNumberDisplay.text(for: number) {
              ($0 as NSString).size(withAttributes: attributes).width <= colFrame.width - 6
            }
          }
          let size = (text as NSString).size(withAttributes: attributes)
          var width = colFrame.width
          if style.alignment == .left {
            var next = c + 1
            while width < size.width + 6, next < columns.count,
              presentation.text(sheet: index, at: CellAddress(row: r, col: next)).isEmpty
            {
              width += columns[next].width
              next += 1
            }
          }
          let cell = CGRect(x: colFrame.x, y: rowFrame.y, width: width, height: rowFrame.height)
          var origin = CGPoint(x: cell.minX + 3, y: cell.maxY - size.height - 2)
          switch style.alignment {
          case .right: origin.x = cell.maxX - size.width - 3
          case .center: origin.x = cell.midX - size.width / 2
          default: break
          }
          context.cgContext.saveGState()
          context.clip(to: cell)
          (text as NSString).draw(at: origin, withAttributes: attributes)
          context.cgContext.restoreGState()
        }
      }
    }
  }

  private static func uiColor(_ color: CodableColor) -> UIColor {
    UIColor(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
  }
}

/// A workbook's picture in a card's frame, with a soft placeholder while it's drawn.
struct ThumbnailView: View {
  enum Source: Equatable {
    case file(URL, Date)
    case template(WorkbookTemplate)
  }

  var source: Source
  @State private var image: UIImage?

  var body: some View {
    // The card sets the size; the picture fills it from the top left and is cut to it.
    Color.white
      .overlay(alignment: .topLeading) {
        if let image {
          Image(uiImage: image)
            .resizable()
            .scaledToFill()
        } else {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .clipped()
      .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .stroke(Color.primary.opacity(0.12))
      )
      .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
      .task(id: source) {
        switch source {
        case .file(let url, let modified):
          image = await WorkbookThumbnail.image(for: url, modified: modified)
        case .template(let template):
          image = await WorkbookThumbnail.image(for: template)
        }
      }
  }
}
