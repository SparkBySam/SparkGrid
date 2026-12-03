import XCTest

@testable import SparkGridCore

/// Expected texts are what Excel 16.115 showed for each number in General at column widths
/// 30, 8.43, 6, 4 and 2 (Nov 25), read with AppleScript's `string value`. A width of n
/// characters here stands for Excel's: a text fits when it has at most n characters.
final class GeneralNumberDisplayTests: XCTestCase {
  private func shown(_ number: Double, width: Int) -> String {
    GeneralNumberDisplay.text(for: number) { $0.count <= width }
  }

  private let numbers: [Double] = [
    1.0 / 3, 2.0 / 3, 471.7808411, 12_345_678_901_234, 123_456_789_012, 12_345_678_901,
    0.000000001234, 0.00001234, 0.0001234567891, -1234.56789, Double.pi * 1_000_000, 0.5,
    -1.0 / 7, 99999.99999,
  ]

  func testWideColumn() {
    XCTAssertEqual(
      numbers.map { shown($0, width: 30) },
      [
        "0.333333333", "0.666666667", "471.7808411", "1.23457E+13", "1.23457E+11", "12345678901",
        "1.234E-09", "0.00001234", "0.000123457", "-1234.56789", "3141592.654", "0.5",
        "-0.142857143", "99999.99999",
      ])
  }

  func testDefaultWidth() {
    XCTAssertEqual(
      numbers.map { shown($0, width: 8) },
      [
        "0.333333", "0.666667", "471.7808", "1.23E+13", "1.23E+11", "1.23E+10", "1.23E-09",
        "1.23E-05", "0.000123", "-1234.57", "3141593", "0.5", "-0.14286", "100000",
      ])
  }

  func testNarrowColumns() {
    XCTAssertEqual(
      numbers.map { shown($0, width: 6) },
      [
        "0.3333", "0.6667", "471.78", "1E+13", "1E+11", "1E+10", "1E-09", "1E-05", "0.0001",
        "-1235", "3E+06", "0.5", "-0.143", "100000",
      ])
    XCTAssertEqual(
      numbers.map { shown($0, width: 4) },
      [
        "0.33", "0.67", "472", "####", "####", "####", "0", "0", "0", "####", "####", "0.5",
        "-0.1", "####",
      ])
    XCTAssertEqual(
      numbers.map { shown($0, width: 2) },
      ["0", "1", "##", "##", "##", "##", "0", "0", "0", "##", "##", "1", "-0", "##"])
  }

  func testWholeNumbersStayWhole() {
    XCTAssertEqual(shown(42, width: 8), "42")
    XCTAssertEqual(shown(-7, width: 8), "-7")
    XCTAssertEqual(shown(0, width: 8), "0")
  }

  /// The quick digit rounding gives what decimal arithmetic gives, on numbers of every size.
  func testDigitRoundingMatchesDecimalArithmetic() {
    var generator = SystemRandomNumberGenerator()
    var checked = 0
    for _ in 0..<20_000 {
      let magnitude = Double.random(in: -12...15, using: &generator)
      var number = pow(10, magnitude) * Double.random(in: 1..<10, using: &generator)
      if Bool.random(using: &generator) { number = -number }
      if Int.random(in: 0..<10, using: &generator) == 0 { number = (number * 100).rounded() / 100 }
      guard number != 0 else { continue }
      for places in [0, 1, 2, 4, 7, 10] {
        XCTAssertEqual(
          GeneralNumberDisplay.fixedText(number, places: places),
          Self.decimalFixed(number, places: places), "\(number) to \(places)")
      }
      for places in 0...5 {
        XCTAssertEqual(
          GeneralNumberDisplay.scientificText(number, places: places),
          Self.decimalScientific(number, places: places), "\(number) E\(places)")
      }
      checked += 1
    }
    XCTAssertGreaterThan(checked, 19_000)
  }

  private static func decimal(_ number: Double) -> Decimal {
    Decimal(string: String(format: "%.15g", number), locale: Locale(identifier: "en_US_POSIX"))!
  }

  private static func decimalFixed(_ number: Double, places: Int) -> String {
    var input = decimal(number)
    var rounded = Decimal()
    NSDecimalRound(&rounded, &input, places, .plain)
    var text = NSDecimalNumber(decimal: rounded).stringValue
    if text.contains(".") {
      while text.hasSuffix("0") { text.removeLast() }
      if text.hasSuffix(".") { text.removeLast() }
    }
    if number < 0, !text.hasPrefix("-") { text = "-" + text }
    return text
  }

  private static func decimalScientific(_ number: Double, places: Int) -> String {
    let magnitude = abs(number)
    var exponent = Int(floor(log10(magnitude)))
    var mantissa = decimalFixed(magnitude / pow(10, Double(exponent)), places: places)
    if let value = Double(mantissa), value >= 10 {
      exponent += 1
      mantissa = decimalFixed(value / 10, places: places)
    }
    let power = String(abs(exponent))
    return (number < 0 ? "-" : "") + mantissa + "E" + (exponent < 0 ? "-" : "+")
      + (power.count < 2 ? "0" + power : power)
  }
}
