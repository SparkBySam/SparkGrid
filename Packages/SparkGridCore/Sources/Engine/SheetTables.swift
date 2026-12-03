import Foundation
import GridCore
import Model

/// The rules for making and styling tables, shared by the Mac and iPad (Nov 24): header names
/// every other app accepts, the table part's XML, and its style.
public enum SheetTables {
  /// The styles offered, with their names in the file.
  public static let styles: [(name: String, title: String)] = [
    ("TableStyleMedium2", "Blue"), ("TableStyleMedium3", "Orange"),
    ("TableStyleMedium7", "Green"), ("TableStyleMedium5", "Gold"),
    ("TableStyleMedium1", "Gray"), ("TableStyleLight9", "Light Blue"),
    ("TableStyleDark1", "Dark"),
  ]

  /// Header names for a table's columns: what each header cell shows, "Column N" for a blank
  /// one, and a number on repeats, which other apps reject.
  public static func headerNames(_ shown: [String]) -> [String] {
    var used = Set<String>()
    return shown.enumerated().map { index, text in
      var name = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if name.isEmpty { name = "Column \(index + 1)" }
      var unique = name
      var suffix = 2
      while used.contains(unique.lowercased()) {
        unique = "\(name)\(suffix)"
        suffix += 1
      }
      used.insert(unique.lowercased())
      return unique
    }
  }

  /// An id and `TableN` name no table in the workbook has.
  public static func nextIdentity(in workbook: Workbook) -> (id: Int, name: String) {
    var ids = Set<Int>()
    var names = Set<String>()
    for sheet in workbook.sheets {
      for table in sheet.fileExtras.tables {
        if let id = attribute("id", in: table.xml).flatMap(Int.init) { ids.insert(id) }
        for key in ["name", "displayName"] {
          if let name = attribute(key, in: table.xml) { names.insert(name.lowercased()) }
        }
      }
    }
    var number = 1
    while names.contains("table\(number)") { number += 1 }
    return ((ids.max() ?? 0) + 1, "Table\(number)")
  }

  /// The table part for `range` with `names` as its columns, banded rows, in `style`.
  public static func xml(
    range: CellRange, names: [String], id: Int, name: String, style: String = "TableStyleMedium2"
  ) -> String {
    let ref = range.a1Label
    let columns = names.enumerated().map { index, name in
      #"<tableColumn id="\#(index + 1)" name="\#(escaped(name))"/>"#
    }.joined()
    return
      #"<table xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" id="\#(id)" name="\#(name)" displayName="\#(name)" ref="\#(ref)" totalsRowShown="0"><autoFilter ref="\#(ref)"/><tableColumns count="\#(names.count)">\#(columns)</tableColumns><tableStyleInfo name="\#(style)" showFirstColumn="0" showLastColumn="0" showRowStripes="1" showColumnStripes="0"/></table>"#
  }

  /// The style a table part names.
  public static func styleName(in xml: String) -> String? {
    guard
      let range = xml.range(
        of: #"<(\w+:)?tableStyleInfo\b[^>]*\bname="[^"]*""#, options: .regularExpression)
    else { return nil }
    return xml[range].split(separator: "\"").last.map(String.init)
  }

  /// The table part in another style; nil when it can't be changed.
  public static func settingStyle(_ name: String, in xml: String) -> String? {
    var xml = xml
    let info =
      #"<tableStyleInfo name="\#(name)" showFirstColumn="0" showLastColumn="0" showRowStripes="1" showColumnStripes="0"/>"#
    if let existing = xml.range(
      of: #"<(\w+:)?tableStyleInfo\b[^>]*?(/>|>\s*</(\w+:)?tableStyleInfo>)"#,
      options: .regularExpression)
    {
      xml.replaceSubrange(existing, with: info)
    } else if let close = xml.range(
      of: #"</(\w+:)?table>"#, options: [.regularExpression, .backwards])
    {
      xml.insert(contentsOf: info, at: close.lowerBound)
    } else {
      return nil
    }
    return xml
  }

  /// An attribute on the `<table>` tag itself.
  public static func attribute(_ name: String, in xml: String) -> String? {
    guard let tag = xml.range(of: #"<(\w+:)?table\b[^>]*>"#, options: .regularExpression),
      let range = xml.range(of: #"\s\#(name)="[^"]*""#, options: .regularExpression, range: tag)
    else { return nil }
    return xml[range].split(separator: "\"").dropFirst().first.map(String.init)
  }

  static func escaped(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
  }
}
