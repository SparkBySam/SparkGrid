import Foundation
import GridCore
import Model

/// General alignment as other spreadsheet apps draw it: numbers (dates included) on the right,
/// errors and TRUE/FALSE in the middle, text on the left. The Mac grid drew every General cell on
/// the left (found in the 1.10 bug hunt, Dec 8); the iPad grid and Quick Look already did this.
extension CellFormatRenderer {
  /// `format` with a General horizontal alignment resolved for `value`. A cell kept as text
  /// (`Cell.isText`, such as a number typed after an apostrophe) stays on the left. Any other
  /// alignment comes back unchanged.
  public static func resolvingGeneralAlignment(
    _ format: CellFormat, for value: CellValue, keptAsText: Bool
  ) -> CellFormat {
    guard format.horizontalAlign == .general else { return format }
    var resolved = format
    switch value {
    case .number:
      if !keptAsText { resolved.horizontalAlign = .right }
    case .error, .bool:
      resolved.horizontalAlign = .center
    default:
      break
    }
    return resolved
  }
}
