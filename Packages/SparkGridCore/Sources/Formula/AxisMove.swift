import Foundation

/// `count` rows or columns from `from` moved to sit before `to`, both counted before the move, as
/// when whole columns are dragged to a new place (asked for by a customer, Dec 10). The ones
/// between close up behind them, so nothing is overwritten.
public nonisolated struct AxisMove: Equatable, Hashable, Sendable {
  public let from: Int
  public let count: Int
  public let to: Int

  /// Nil when nothing would move: `to` inside the block or at either end of it.
  public init?(from: Int, count: Int, to: Int) {
    guard count > 0, from >= 0, to >= 0, to < from || to > from + count else { return nil }
    self.from = from
    self.count = count
    self.to = to
  }

  /// The first row or column whose place changes.
  public var windowLow: Int { min(from, to) }
  /// One past the last row or column whose place changes.
  public var windowHigh: Int { max(from + count, to) }

  /// Where the moved block starts afterwards.
  public var destination: Int { to > from ? to - count : to }

  /// Where row or column `index` is after the move.
  public func map(_ index: Int) -> Int {
    if index >= from && index < from + count { return index - from + destination }
    if to > from {
      if index >= from + count && index < to { return index - count }
    } else if index >= to && index < from {
      return index + count
    }
    return index
  }

  /// Where the span `low...high` is after the move, as if the block were deleted and then
  /// inserted at its destination. A span inside the block moves with it; one that covers every
  /// row that changes keeps its cells and stays; one the block leaves loses those rows (it
  /// shrinks, its other cells followed); one the block lands inside grows by the block. Moving
  /// each end on its own pointed `SUM(A5:A10)` at the wrong rows after rows 9 and 10 moved to
  /// the top (Dec 14).
  public func mapSpan(_ low: Int, _ high: Int) -> (Int, Int) {
    let blockHigh = from + count - 1
    if low >= from && high <= blockHigh { return (map(low), map(high)) }
    if high < windowLow || low >= windowHigh || (low <= windowLow && high >= windowHigh - 1) {
      return (low, high)
    }
    // Delete the block.
    func removed(upTo index: Int) -> Int { max(0, min(index, blockHigh) - from + 1) }
    var newLow = low - removed(upTo: low - 1)
    var newHigh = high - removed(upTo: high)
    // A span that started inside the block now starts where the block was.
    if low >= from && low <= blockHigh { newLow = from }
    guard newHigh >= newLow else { return (map(low), map(high)) }
    // Insert it at its destination.
    let at = destination
    if at <= newLow {
      newLow += count
      newHigh += count
    } else if at <= newHigh {
      newHigh += count
    }
    return (newLow, newHigh)
  }

  /// True when the span `low...high` has some but not all of its rows inside the moved block
  /// and does not cover every row that changes, so the move would pull it apart.
  public func splits(_ low: Int, _ high: Int) -> Bool {
    let blockHigh = from + count - 1
    let overlapsBlock = high >= from && low <= blockHigh
    let insideBlock = low >= from && high <= blockHigh
    let coversWindow = low <= windowLow && high >= windowHigh - 1
    if overlapsBlock { return !insideBlock && !coversWindow }
    // Outside the block: it moves as one unless the drop point falls inside it.
    return to > low && to <= high && !coversWindow
  }
}
