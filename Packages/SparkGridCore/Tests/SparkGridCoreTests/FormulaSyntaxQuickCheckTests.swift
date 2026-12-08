import Formula
import Foundation
import XCTest

/// `FormulaSyntax.isFormula` answers most text from its first byte. It must still give the
/// answer of trimming the text and asking whether it starts with "=".
final class FormulaSyntaxQuickCheckTests: XCTestCase {
  private func reference(_ raw: String) -> Bool {
    raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("=")
  }

  func testMatchesTrimThenPrefix() {
    let pieces = [
      "=", "=", " ", "\t", "\n", "\r", "\u{0B}", "\u{0C}", "\u{00A0}", "\u{2028}", "\u{3000}",
      "\u{301}", "\u{200D}", "a", "1", "+", "-", "'", "\"", "é", "😀", "\u{FEFF}", "\u{0085}",
      "SUM(", ")", "\u{0000}",
    ]
    var state: UInt64 = 0x2026_1201
    for _ in 0..<50_000 {
      var text = ""
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      let length = Int(state >> 59)
      for step in 0..<length {
        let pick = Int((state >> UInt64(step % 40)) & 0xFFFF) % pieces.count
        text += pieces[pick]
        state = state &* 6_364_136_223_846_793_005 &+ 1
      }
      XCTAssertEqual(FormulaSyntax.isFormula(text), reference(text), String(reflecting: text))
    }
    for text in ["", "=A1", " =A1", "\t=1", "=\u{301}1", "\u{00A0}=1", "x=1", "1", "\n"] {
      XCTAssertEqual(FormulaSyntax.isFormula(text), reference(text), String(reflecting: text))
    }
  }
}
