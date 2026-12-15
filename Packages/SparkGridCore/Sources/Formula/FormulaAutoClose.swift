import Foundation

/// A typed formula with closing brackets left off, such as `=SUM(A1:A3` or
/// `=ROUND(AVERAGE(B2:B9),2`, is closed on Return, as other apps offer to do. It showed #ERROR!
/// (1.10 bug hunt round two, E1). Only a formula that does not read as typed and reads once
/// closed is changed; brackets inside text and quoted sheet names are not counted.
public nonisolated enum FormulaAutoClose {
  /// The formula with its missing `)` added, or nil when it needs none or adding them does not
  /// make it read.
  public static func closed(_ raw: String) -> String? {
    guard raw.hasPrefix("="), raw.utf8.count <= 100_000 else { return nil }
    var depth = 0
    var inText = false
    var inName = false
    for character in raw.dropFirst() {
      // A doubled quote inside text or a name toggles twice and so stays inside.
      if inText {
        if character == "\"" { inText = false }
        continue
      }
      if inName {
        if character == "'" { inName = false }
        continue
      }
      switch character {
      case "\"": inText = true
      case "'": inName = true
      case "(": depth += 1
      case ")":
        depth -= 1
        if depth < 0 { return nil }
      default: break
      }
    }
    guard depth > 0, !inText, !inName else { return nil }
    guard (try? FormulaParser.parse(raw)) == nil else { return nil }
    var trimmed = raw
    while let last = trimmed.last, last == " " { trimmed.removeLast() }
    // A formula that stops after a comma, an operator or an open bracket is unfinished, not
    // just unclosed: =SUM(A1:A3, stays as typed.
    if let last = trimmed.last, ",(+-*/^&=<>:".contains(last) { return nil }
    let candidate = trimmed + String(repeating: ")", count: depth)
    guard (try? FormulaParser.parse(candidate)) != nil else { return nil }
    return candidate
  }
}
