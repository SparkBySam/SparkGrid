import Calc
import FileFormats
import Formula
import Foundation
import Functions
import GridCore
import Model
import NumberFormat
import UniformTypeIdentifiers

extension UTType {
  /// Excel Open XML workbook (.xlsx).
  public static var spreadsheetML: UTType {
    UTType(importedAs: "org.openxmlformats.spreadsheetml.sheet")
  }

  /// A Numbers document saved as one file.
  public static var numbersDocument: UTType {
    UTType(importedAs: "com.apple.iwork.numbers.sffnumbers")
  }

  /// A Numbers document saved as a package folder, as older Numbers versions save.
  public static var numbersPackage: UTType {
    UTType(importedAs: "com.apple.iwork.numbers.numbers")
  }

  /// An OpenDocument spreadsheet (.ods), as LibreOffice saves it.
  public static var openDocumentSpreadsheet: UTType {
    UTType(importedAs: "org.oasis-open.opendocument.spreadsheet")
  }

  /// The files Spark Grid opens: its own two, Numbers documents and OpenDocument spreadsheets.
  public static var spreadsheetsSparkGridOpens: [UTType] {
    [
      .spreadsheetML, .commaSeparatedText, .numbersDocument, .numbersPackage,
      .openDocumentSpreadsheet,
    ]
  }
}

/// In-memory workbook container for Spark Grid's custom window/store architecture.
///
/// Not a SwiftUI `Document` / `FileDocument`: the app uses `Window` + `SpreadsheetDocumentStore`
/// rather than `DocumentGroup`. FileDocument is deprecated in the macOS 27 SDK in favor of the
/// class-based `Document` protocols, which we do not need until/unless we adopt DocumentGroup.
public struct SpreadsheetDocument {
  public static var readableContentTypes: [UTType] {
    [.spreadsheetML, .commaSeparatedText, .plainText]
  }
  public static var writableContentTypes: [UTType] { [.spreadsheetML, .commaSeparatedText] }

  public var workbook: Workbook
  /// The file had more rows or columns than a sheet holds, and only the first ones were read.
  /// Such a file must open as a new workbook, so saving can't write the shorter copy over it.
  public var openedTruncated = false

  public init(workbook: Workbook = .empty) {
    self.workbook = workbook
  }

  public static func workbook(from data: Data, sheetName: String, contentType: UTType? = nil) throws
    -> Workbook
  {
    if isXLSX(data: data, contentType: contentType) {
      return try XLSXCodec.importWorkbook(from: data)
    }
    var sheet = Sheet(name: sheetName)
    sheet.replaceCells(CSVCodec.importCSV(data: data).cells)
    return Workbook(sheets: [sheet])
  }

  /// A workbook or CSV file. A CSV is read from its mapped bytes, not copied into memory first.
  public static func load(from url: URL) throws -> SpreadsheetDocument {
    let name = url.deletingPathExtension().lastPathComponent
    let sheetName = name.isEmpty ? "Sheet1" : name
    let type = UTType(filenameExtension: url.pathExtension)
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    if isXLSX(data: data, contentType: type) {
      return SpreadsheetDocument(workbook: try XLSXCodec.importWorkbook(from: Data(data)))
    }
    let result = CSVCodec.importCSV(data: data)
    var sheet = Sheet(name: sheetName)
    sheet.replaceCells(result.cells)
    var document = SpreadsheetDocument(workbook: Workbook(sheets: [sheet]))
    document.openedTruncated = result.truncated
    return document
  }

  private static func isXLSX(data: Data, contentType: UTType?) -> Bool {
    if let contentType,
      contentType.conforms(to: .spreadsheetML)
        || contentType.identifier == "org.openxmlformats.spreadsheetml.sheet"
        || contentType.identifier == "com.microsoft.excel.xlsx"
    {
      return true
    }
    // ZIP local file header signature
    return data.starts(with: [0x50, 0x4B, 0x03, 0x04])
      || data.starts(with: [0x50, 0x4B, 0x05, 0x06])
  }
}

extension String {
  fileprivate var deletingPathExtension: String {
    (self as NSString).deletingPathExtension
  }
}
