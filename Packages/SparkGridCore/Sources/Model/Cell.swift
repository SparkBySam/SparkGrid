import Formula
import Foundation
import GridCore
import NumberFormat

/// One cell format shared by every cell that has it. A format is about 350 bytes, and most cells
/// in a large sheet share a handful of them, so cells keep a reference instead of a copy: a
/// million cells with the same format hold one copy, not a million (Nov 28: a 50 MB CSV took
/// 6.7 GB, mostly copies of two formats).
public nonisolated final class SharedCellFormat: Sendable {
  public let value: CellFormat

  public init(_ value: CellFormat) {
    self.value = value
  }

  /// Most sheets use a few hundred formats at most; past this many, new ones are just allocated.
  static let internLimit = 65_536
  private static let lock = NSLock()
  nonisolated(unsafe) private static var table: [CellFormat: SharedCellFormat] = [:]

  /// The one shared object for `format`, made the first time it is asked for.
  public static func intern(_ format: CellFormat) -> SharedCellFormat {
    lock.lock()
    defer { lock.unlock() }
    if let existing = table[format] { return existing }
    let made = SharedCellFormat(format)
    if table.count < internLimit {
      table[format] = made
    }
    return made
  }
}

public nonisolated struct Cell: Codable, Equatable, Sendable {
  public var raw: String = ""
  /// The format, kept by reference (`SharedCellFormat`); read and set as a value through `format`.
  private var formatStorage: SharedCellFormat?

  public var format: CellFormat? {
    get { formatStorage?.value }
    set { formatStorage = newValue.map(SharedCellFormat.intern) }
  }

  /// The shared format object, for bulk imports that make one object per format and give it to
  /// many cells without looking it up each time.
  public var sharedFormat: SharedCellFormat? {
    get { formatStorage }
    set { formatStorage = newValue }
  }
  /// Excel's last calculated `<v>` for a formula cell; seeds the engine until recalc.
  public var importedFormulaResult: String?
  /// Type of `importedFormulaResult`. Nil means the text has not been classified yet.
  public var importedFormulaValueType: ImportedFormulaValueType?
  /// Text that reads like a number or TRUE/FALSE but is text: a ZIP code such as 02134, a code
  /// such as 007, a file's text cell, or something typed after an apostrophe ('007). Without
  /// it, 02134 read back as the number 2134 and was saved as one, losing the zero for good
  /// (found Nov 18). Nil for everything else.
  public var isText: Bool?
  /// A formula from a file that did not mark it as an array formula, with a range in it.
  /// Other apps read such a formula as one value, as files saved before results could spill
  /// meant it, so it does not spill (`=B1:B8*2`, `=LEN(D1:D8)`). Typing the formula again
  /// clears it. Nil for everything else.
  public var opensAsOneValue: Bool?

  public init(
    raw: String = "",
    format: CellFormat? = nil,
    importedFormulaResult: String? = nil,
    importedFormulaValueType: ImportedFormulaValueType? = nil
  ) {
    self.raw = raw
    self.formatStorage = format.map(SharedCellFormat.intern)
    self.importedFormulaResult = importedFormulaResult
    self.importedFormulaValueType = importedFormulaValueType
  }

  /// A cell with text and an already shared format (bulk imports).
  public init(raw: String, sharedFormat: SharedCellFormat?) {
    self.raw = raw
    self.formatStorage = sharedFormat
  }

  // Codable and Equatable are written out so the format can be kept by reference. The keys,
  // their order and which ones are left out when nil match what Swift generated before, so
  // saved files, recovery copies and fingerprints are unchanged (`CellCodingTests`).
  private enum CodingKeys: String, CodingKey {
    case raw
    case format
    case importedFormulaResult
    case importedFormulaValueType
    case isText
    case opensAsOneValue
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    raw = try container.decode(String.self, forKey: .raw)
    formatStorage = try container.decodeIfPresent(CellFormat.self, forKey: .format)
      .map(SharedCellFormat.intern)
    importedFormulaResult = try container.decodeIfPresent(
      String.self, forKey: .importedFormulaResult)
    importedFormulaValueType = try container.decodeIfPresent(
      ImportedFormulaValueType.self, forKey: .importedFormulaValueType)
    isText = try container.decodeIfPresent(Bool.self, forKey: .isText)
    opensAsOneValue = try container.decodeIfPresent(Bool.self, forKey: .opensAsOneValue)
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(raw, forKey: .raw)
    try container.encodeIfPresent(formatStorage?.value, forKey: .format)
    try container.encodeIfPresent(importedFormulaResult, forKey: .importedFormulaResult)
    try container.encodeIfPresent(importedFormulaValueType, forKey: .importedFormulaValueType)
    try container.encodeIfPresent(isText, forKey: .isText)
    try container.encodeIfPresent(opensAsOneValue, forKey: .opensAsOneValue)
  }

  public static func == (lhs: Cell, rhs: Cell) -> Bool {
    guard lhs.raw == rhs.raw,
      lhs.importedFormulaResult == rhs.importedFormulaResult,
      lhs.importedFormulaValueType == rhs.importedFormulaValueType,
      lhs.isText == rhs.isText,
      lhs.opensAsOneValue == rhs.opensAsOneValue
    else { return false }
    switch (lhs.formatStorage, rhs.formatStorage) {
    case (nil, nil): return true
    case (let left?, let right?): return left === right || left.value == right.value
    default: return false
    }
  }

  /// Cached formula result, without calculating. Nil when the cell has no cache.
  public var cachedFormulaValue: CellValue? {
    guard let importedFormulaResult else { return nil }
    return CellValue.fromImportedCache(importedFormulaResult, type: importedFormulaValueType)
  }

  public var displayText: String { raw }

  /// A cell an array formula above or to the left spills into: nothing typed, a calculated value.
  /// Other apps save these cells the same way, as a value with no formula.
  public var isSpilled: Bool { raw.isEmpty && importedFormulaResult != nil }

  /// Something shows in the cell: typed text or a formula, or a value spilled into it.
  public var hasContent: Bool { !raw.isEmpty || importedFormulaResult != nil }

  /// The cell's value when it holds no formula: what was typed, or the value spilled into it.
  public var literalValue: CellValue {
    if raw.isEmpty, let spilled = cachedFormulaValue { return spilled }
    if isText == true, !raw.isEmpty { return .string(raw) }
    return CellValue.fromLiteralRaw(raw)
  }

  /// Marks `raw` as text when it would otherwise read as a number or TRUE/FALSE.
  public mutating func markTextIfNeeded() {
    guard !raw.isEmpty, !raw.hasPrefix("=") else {
      isText = nil
      return
    }
    if case .string = CellValue.fromLiteralRaw(raw) {
      isText = nil
    } else {
      isText = true
    }
  }

  public var isEmpty: Bool {
    raw.isEmpty && importedFormulaResult == nil
      && (formatStorage == nil || formatStorage?.value == CellFormat())
  }
}
