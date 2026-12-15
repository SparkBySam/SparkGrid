import Calc
import Formula
import Foundation
import GridCore
import Model

/// Save As › Web Page (.html): every visible sheet as a table of what its cells show, with
/// number formats, bold, italic, colors, alignment, merged cells and column widths, as the
/// Finder preview draws them (Sam, Nov 20: "Add more save as format options"). Formulas are
/// written as their results.
///
/// `forPrinting` (iPad's Print and PDF, Nov 25) keeps to each sheet's print area and starts a new
/// page at its manual page breaks, down and then across, as other apps number pages.
public nonisolated enum HTMLExporter {
  public static func export(_ workbook: Workbook, title: String, forPrinting: Bool = false)
    -> String
  {
    let presentation = PreviewPresentation.make(workbook)
    var html = """
      <!doctype html>
      <html lang="en"><head><meta charset="utf-8">
      <meta name="generator" content="Spark Grid">
      <title>\(escape(title))</title>
      <style>
      body{font:13px -apple-system,Helvetica,Arial,sans-serif;margin:24px;color:#1d1d1f}
      h2{font-size:15px;margin:28px 0 8px}
      table{border-collapse:collapse;table-layout:fixed}
      tr{height:20px}
      td{border:1px solid #d9d9d9;padding:2px 6px;white-space:nowrap;overflow:hidden;\
      text-overflow:ellipsis;vertical-align:bottom}
      td.e{color:#c0392b}
      .page{break-before:page;page-break-before:always}
      </style></head><body>

      """
    let visible = workbook.sheets.enumerated().filter { !$0.element.isHidden }
    for (number, (index, sheet)) in visible.enumerated() {
      let newPage = forPrinting && number > 0 ? " class=\"page\"" : ""
      if visible.count > 1 { html += "<h2\(newPage)>\(escape(sheet.name))</h2>\n" }
      guard forPrinting else {
        html += table(sheet, index: index, presentation: presentation)
        continue
      }
      let pages = printPages(sheet)
      if pages.isEmpty { html += "<p>(empty)</p>\n" }
      var first = true
      for block in pages {
        for part in titledParts(sheet, index: index, presentation: presentation, rows: block.rows) {
          if !first { html += "<div class=\"page\"></div>\n" }
          first = false
          if let titles = part.titles {
            html += table(
              sheet, index: index, presentation: presentation, rows: titles,
              columns: block.columns)
          }
          html += table(
            sheet, index: index, presentation: presentation, rows: part.rows,
            columns: block.columns)
        }
      }
    }
    return html + "</body></html>\n"
  }

  /// Copied cells as an HTML table, put on the clipboard beside the plain text so Mail, Notes,
  /// Pages and Keynote paste a table with the cells' formats rather than tab-separated text
  /// (1.10 bug hunt round two, P1). Styles are inline, as pasted HTML keeps no style sheet.
  /// `results` are the formula values the app has already worked out. Nil past
  /// `clipboardMaxCells`.
  public static let clipboardMaxCells = 20_000

  public static func clipboardTable(
    _ workbook: Workbook, sheet index: Int, range: CellRange,
    results: [CellAddress: CellValue], skippingRow: (Int) -> Bool = { _ in false }
  ) -> String? {
    guard workbook.sheets.indices.contains(index) else { return nil }
    let n = range.normalized
    guard (n.maxRow - n.minRow + 1) * (n.maxCol - n.minCol + 1) <= clipboardMaxCells else {
      return nil
    }
    let presentation = PreviewPresentation(
      workbook: workbook, results: [index: results], skipped: false, resultsFirst: true)
    let body = table(
      workbook.sheets[index], index: index, presentation: presentation,
      rows: n.minRow...n.maxRow, columns: n.minCol...n.maxCol, skippingRow: skippingRow,
      inline: true)
    return "<html><head><meta charset=\"utf-8\"><meta name=\"generator\" content=\"Spark Grid\">"
      + "</head><body>\(body)</body></html>"
  }

  /// The height of a page's cells when printing, in points: US Letter, the shorter of the usual
  /// papers, less the page insets and room for a sheet's name.
  static let printedPageHeight: Double = 792 - 72 - 40

  /// A page's rows with the sheet's rows to repeat on top (P2). The page formatter does not repeat
  /// a table's header on later pages, so a sheet with rows to repeat is cut into parts that each
  /// fit on a page, each starting a page with the titles. Rows are measured as drawn: 22 points,
  /// more for large text. Without rows to repeat, the block prints as one part, as before.
  static func titledParts(
    _ sheet: Sheet, index: Int, presentation: PreviewPresentation, rows: ClosedRange<Int>
  ) -> [(titles: ClosedRange<Int>?, rows: ClosedRange<Int>)] {
    guard let titles = sheet.fileExtras.printTitleRows,
      titles.upperBound < rows.upperBound
    else { return [(nil, rows)] }
    let lastCol = max(0, sheet.maxPopulatedColumn)
    func height(_ row: Int) -> Double {
      guard !sheet.isRowHidden(row) else { return 0 }
      var size = 12.0
      for col in 0...min(lastCol, 200) {
        let address = CellAddress(row: row, col: col)
        guard sheet.cells[address] != nil else { continue }
        size = max(size, presentation.style(sheet: index, at: address, darkMode: false).fontSize)
      }
      return max(22, size * 1.25 + 8)
    }
    let titleHeight = titles.reduce(0) { $0 + height($1) }
    var parts: [(titles: ClosedRange<Int>?, rows: ClosedRange<Int>)] = []
    var start = rows.lowerBound
    while start <= rows.upperBound {
      // The titles go on top once the part starts below them.
      let repeats = start > titles.upperBound
      var room = printedPageHeight - (repeats ? titleHeight : 0)
      var end = start
      room -= height(start)
      while end < rows.upperBound, room - height(end + 1) >= 0 {
        end += 1
        room -= height(end)
      }
      parts.append((repeats ? titles : nil, start...end))
      start = end + 1
    }
    return parts
  }

  /// The pages a sheet prints on: its print area (or filled part) cut at the manual breaks,
  /// down and then across.
  public static func printPages(_ sheet: Sheet) -> [(
    rows: ClosedRange<Int>, columns: ClosedRange<Int>
  )] {
    let area: (minRow: Int, maxRow: Int, minCol: Int, maxCol: Int)
    if let set = sheet.fileExtras.printArea {
      area = set.normalized
    } else {
      let lastRow = sheet.maxPopulatedRow
      let lastCol = sheet.maxPopulatedColumn
      guard lastRow >= 0, lastCol >= 0 else { return [] }
      area = (0, lastRow, 0, lastCol)
    }
    func cut(_ low: Int, _ high: Int, at breaks: Set<Int>) -> [ClosedRange<Int>] {
      var parts: [ClosedRange<Int>] = []
      var start = low
      for at in breaks.sorted() where at > low && at <= high {
        parts.append(start...(at - 1))
        start = at
      }
      parts.append(start...high)
      return parts
    }
    let rowParts = cut(area.minRow, area.maxRow, at: sheet.fileExtras.rowBreaks)
    let columnParts = cut(area.minCol, area.maxCol, at: sheet.fileExtras.columnBreaks)
    return columnParts.flatMap { columns in rowParts.map { (rows: $0, columns: columns) } }
  }

  private static func table(
    _ sheet: Sheet, index: Int, presentation: PreviewPresentation,
    rows: ClosedRange<Int>? = nil, columns columnRange: ClosedRange<Int>? = nil,
    skippingRow: (Int) -> Bool = { _ in false }, inline: Bool = false
  ) -> String {
    let lastRow = sheet.maxPopulatedRow
    let lastCol = sheet.maxPopulatedColumn
    guard (lastRow >= 0 && lastCol >= 0) || rows != nil else { return "<p>(empty)</p>\n" }
    let rowRange = rows ?? 0...lastRow
    let colRange = columnRange ?? 0...lastCol
    // Each merged block: its top-left cell spans it; the others are left out.
    var spans: [CellAddress: (rows: Int, cols: Int)] = [:]
    var covered = Set<CellAddress>()
    // A block a page cuts through is cut too: the part on this page starts at its first cell.
    for range in sheet.mergedRanges {
      let n = range.normalized
      let top = max(n.minRow, rowRange.lowerBound)
      let bottom = min(n.maxRow, rowRange.upperBound)
      let left = max(n.minCol, colRange.lowerBound)
      let right = min(n.maxCol, colRange.upperBound)
      guard top <= bottom, left <= right else { continue }
      spans[CellAddress(row: top, col: left)] = (bottom - top + 1, right - left + 1)
      for row in top...bottom {
        for col in left...right where !(row == top && col == left) {
          covered.insert(CellAddress(row: row, col: col))
        }
      }
    }
    let columns = colRange.filter { !sheet.isColumnHidden($0) }
    // A copy has no style sheet: the table and each cell carry what the page's styles give.
    let cellBase =
      inline ? ["border:1px solid #d9d9d9", "padding:2px 6px", "white-space:nowrap"] : []
    var out =
      inline
      ? "<table style=\"border-collapse:collapse;font:13px -apple-system,Helvetica,Arial,"
        + "sans-serif\"><colgroup>"
      : "<table><colgroup>"
    for col in columns {
      let width = presentation.columnWidth(
        sheet: index, column: col, default: Double(Workbook.defaultColumnWidth))
      out += "<col style=\"width:\(Int(width.rounded()))px\">"
    }
    out += "</colgroup>\n"
    for row in rowRange where !sheet.isRowHidden(row) && !skippingRow(row) {
      out += "<tr>"
      for col in columns {
        let address = CellAddress(row: row, col: col)
        if covered.contains(address) { continue }
        let style = presentation.style(sheet: index, at: address, darkMode: false)
        var css = cellBase
        switch style.alignment {
        case .center: css.append("text-align:center")
        case .right: css.append("text-align:right")
        default: break
        }
        if style.bold { css.append("font-weight:bold") }
        if style.italic { css.append("font-style:italic") }
        if style.fontSize != 12 { css.append("font-size:\(Int(style.fontSize))px") }
        if let fill = style.fill { css.append("background:\(hex(fill))") }
        if let text = style.textColor { css.append("color:\(hex(text))") }
        var attributes = ""
        if style.isError {
          if inline { css.append("color:#c0392b") } else { attributes += " class=\"e\"" }
        }
        if let span = spans[address] {
          if span.rows > 1 { attributes += " rowspan=\"\(span.rows)\"" }
          if span.cols > 1 { attributes += " colspan=\"\(span.cols)\"" }
        }
        if !css.isEmpty { attributes += " style=\"\(css.joined(separator: ";"))\"" }
        out += "<td\(attributes)>\(escape(presentation.text(sheet: index, at: address)))</td>"
      }
      out += "</tr>\n"
    }
    return out + "</table>\n"
  }

  static func hex(_ color: CodableColor) -> String {
    func byte(_ v: Double) -> String {
      String(format: "%02x", Int((min(1, max(0, v)) * 255).rounded()))
    }
    return "#" + byte(color.red) + byte(color.green) + byte(color.blue)
  }

  static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
  }
}
