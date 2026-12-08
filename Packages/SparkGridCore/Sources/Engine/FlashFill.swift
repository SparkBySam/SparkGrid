import Foundation

/// Data › Flash Fill (1.9): from one or two results typed next to the data, works out how they
/// were made from the row's other cells and fills the rest of the column. A result is built from
/// pieces of the row's cells (a whole cell, a word, a part between delimiters, a first letter),
/// each kept as it is or in upper, lower or proper case, with fixed text between them. Every
/// example must be made the same way, and every simplest way that fits must give the same answer
/// on every row, or nothing is filled: a pattern is used only when it is clear.
public enum FlashFill {
  public enum Failure: Error, Equatable, Sendable {
    /// No result was typed next to the data.
    case noExamples
    /// No empty cell next to the data to fill.
    case nothingToFill
    /// No way of building the examples from the row's cells.
    case noPattern
    /// More than one way fits the examples, and they give different results on some rows.
    case ambiguous
  }

  /// The rows to fill, by index into `sources`, and what goes in each.
  public struct Fill: Equatable, Sendable {
    public var values: [Int: String]

    public init(values: [Int: String]) { self.values = values }
  }

  /// `sources[i]` holds row i's cells as shown (empty text for a blank cell); `targets[i]` is the
  /// result typed in row i, or nil where the column is empty and should be filled. Rows whose
  /// sources are all blank are left alone.
  public static func fill(sources: [[String]], targets: [String?]) -> Result<Fill, Failure> {
    let count = min(sources.count, targets.count)
    let examples = (0..<count).filter { targets[$0].map { !$0.isEmpty } ?? false }
    guard !examples.isEmpty else { return .failure(.noExamples) }
    let toFill = (0..<count).filter {
      targets[$0] == nil && sources[$0].contains { !$0.isEmpty }
    }
    guard !toFill.isEmpty else { return .failure(.nothingToFill) }

    // Pieces that read the same on every sample row are one piece.
    let sampleRows = examples + toFill.prefix(maxSampleRows)
    let pieces = distinctPieces(
      examples.flatMap { candidatePieces(in: sources[$0]) }, rows: sampleRows, sources: sources)

    var common: Set<[Token]>?
    for row in examples {
      guard let output = targets[row] else { continue }
      let found = Set(programs(for: output, row: sources[row], pieces: pieces))
      common = common.map { $0.intersection(found) } ?? found
      if common?.isEmpty == true { return .failure(.noPattern) }
    }
    let usable = (common ?? []).filter { program in
      program.contains { if case .piece = $0 { return true } else { return false } }
    }
    guard let best = usable.map(rank).min(by: { $0.lexicographicallyPrecedes($1) }) else {
      return .failure(.noPattern)
    }
    let simplest = usable.filter { rank($0) == best }

    var values: [Int: String] = [:]
    for row in toFill {
      let answers: Set<String?> = Set(simplest.map { run($0, on: sources[row]) })
      guard answers.count == 1 else { return .failure(.ambiguous) }
      if let answer = answers.first, let text = answer, !text.isEmpty { values[row] = text }
    }
    guard !values.isEmpty else { return .failure(.noPattern) }
    return .success(Fill(values: values))
  }

  // MARK: - Programs

  /// Rows sampled to tell pieces apart; enough for a pattern, quick on a long column.
  static let maxSampleRows = 1_000
  /// Programs kept per example while searching.
  static let maxPrograms = 4_000
  /// Words or fields counted from each end.
  static let maxIndex = 6
  static let delimiters: [Character] = [" ", ",", "-", "@", ".", "/", "_", ";", "|", ":", "(", ")"]

  enum Piece: Hashable {
    case whole(Int)
    /// A run of letters and digits; a negative index counts from the end (-1 is the last).
    case word(Int, Int)
    /// A part between `Character` delimiters, which may be empty.
    case field(Int, Character, Int)
    /// The first letter of a word.
    case initial(Int, Int)
  }

  enum Casing: Hashable, CaseIterable {
    case asIs, upper, lower, proper
  }

  enum Token: Hashable {
    case literal(String)
    case piece(Piece, Casing)
  }

  private static func words(_ text: String) -> [Substring] {
    text.split { !($0.isLetter || $0.isNumber) }
  }

  private static func pick<T>(_ list: [T], _ index: Int) -> T? {
    let position = index >= 0 ? index : list.count + index
    return list.indices.contains(position) ? list[position] : nil
  }

  static func value(of piece: Piece, in row: [String]) -> String? {
    switch piece {
    case .whole(let col):
      return row.indices.contains(col) ? row[col] : nil
    case .word(let col, let index):
      guard row.indices.contains(col) else { return nil }
      return pick(words(row[col]), index).map(String.init)
    case .field(let col, let delimiter, let index):
      guard row.indices.contains(col), row[col].contains(delimiter) else { return nil }
      return pick(row[col].split(separator: delimiter, omittingEmptySubsequences: false), index)
        .map(String.init)
    case .initial(let col, let index):
      guard row.indices.contains(col), let word = pick(words(row[col]), index),
        let first = word.first
      else { return nil }
      return String(first)
    }
  }

  static func apply(_ casing: Casing, to text: String) -> String {
    switch casing {
    case .asIs: return text
    case .upper: return text.uppercased()
    case .lower: return text.lowercased()
    case .proper:
      return words(text).isEmpty
        ? text
        : text.split(separator: " ", omittingEmptySubsequences: false).map { word in
          guard let first = word.first else { return String(word) }
          return first.uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }
  }

  private static func candidatePieces(in row: [String]) -> [Piece] {
    var pieces: [Piece] = []
    for (col, text) in row.enumerated() where !text.isEmpty {
      pieces.append(.whole(col))
      let wordCount = words(text).count
      for index in 0..<min(wordCount, maxIndex) {
        pieces.append(.word(col, index))
        pieces.append(.word(col, -1 - index))
        pieces.append(.initial(col, index))
        pieces.append(.initial(col, -1 - index))
      }
      for delimiter in delimiters where text.contains(delimiter) {
        let fields = text.split(separator: delimiter, omittingEmptySubsequences: false).count
        for index in 0..<min(fields, maxIndex) {
          pieces.append(.field(col, delimiter, index))
          pieces.append(.field(col, delimiter, -1 - index))
        }
      }
    }
    return pieces
  }

  /// One piece and casing for each distinct reading of the sample rows, the simplest first.
  private static func distinctPieces(_ pieces: [Piece], rows: [Int], sources: [[String]])
    -> [(Piece, Casing)]
  {
    var seen: Set<[String?]> = []
    var kept: [(Piece, Casing)] = []
    let ordered = Array(Set(pieces)).sorted { complexity($0) < complexity($1) }
    for casing in Casing.allCases {
      for piece in ordered {
        let signature = rows.map { value(of: piece, in: sources[$0]).map { apply(casing, to: $0) } }
        guard signature.contains(where: { $0?.isEmpty == false }) else { continue }
        if seen.insert(signature).inserted { kept.append((piece, casing)) }
      }
    }
    return kept
  }

  private static func complexity(_ piece: Piece) -> (Int, Int, Int) {
    switch piece {
    case .whole(let col): return (0, col, 0)
    case .word(let col, let index): return (1, col, abs(index))
    case .field(let col, _, let index): return (2, col, abs(index))
    case .initial(let col, let index): return (3, col, abs(index))
    }
  }

  /// Ways of building `output` from `row`, as token lists, up to `maxPrograms`.
  private static func programs(for output: String, row: [String], pieces: [(Piece, Casing)])
    -> [[Token]]
  {
    let target = Array(output)
    let n = target.count
    // Which tokens can start at each position, and where they end.
    var starts: [[(Token, Int)]] = Array(repeating: [], count: n + 1)
    for (piece, casing) in pieces {
      guard let raw = value(of: piece, in: row) else { continue }
      let text = Array(apply(casing, to: raw))
      guard !text.isEmpty, text.count <= n else { continue }
      for start in 0...(n - text.count) where Array(target[start..<(start + text.count)]) == text {
        starts[start].append((.piece(piece, casing), start + text.count))
      }
    }
    // Fixed text runs from a position to the next place a piece can start, or to the end.
    let pieceStarts = Set((0...n).filter { !starts[$0].isEmpty })
    var memo: [Int: [[Token]]] = [:]
    func build(_ position: Int, afterLiteral: Bool) -> [[Token]] {
      if position == n { return [[]] }
      let key = position * 2 + (afterLiteral ? 1 : 0)
      if let known = memo[key] { return known }
      var found: [[Token]] = []
      for (token, end) in starts[position] {
        for rest in build(end, afterLiteral: false) {
          found.append([token] + rest)
          if found.count >= maxPrograms { break }
        }
        if found.count >= maxPrograms { break }
      }
      if !afterLiteral, found.count < maxPrograms {
        for end in (position + 1)...n where end == n || pieceStarts.contains(end) {
          let literal = Token.literal(String(target[position..<end]))
          for rest in build(end, afterLiteral: true) {
            found.append([literal] + rest)
            if found.count >= maxPrograms { break }
          }
          if found.count >= maxPrograms { break }
        }
      }
      memo[key] = found
      return found
    }
    return build(0, afterLiteral: false)
  }

  /// Fewer typed letters and digits first, then fewer case changes, then fewer pieces.
  private static func rank(_ program: [Token]) -> [Int] {
    var letters = 0
    var cased = 0
    for token in program {
      switch token {
      case .literal(let text): letters += text.filter { $0.isLetter || $0.isNumber }.count
      case .piece(_, let casing): if casing != .asIs { cased += 1 }
      }
    }
    return [letters, cased, program.count]
  }

  static func run(_ program: [Token], on row: [String]) -> String? {
    var out = ""
    for token in program {
      switch token {
      case .literal(let text): out += text
      case .piece(let piece, let casing):
        guard let text = value(of: piece, in: row) else { return nil }
        out += apply(casing, to: text)
      }
    }
    return out
  }
}
