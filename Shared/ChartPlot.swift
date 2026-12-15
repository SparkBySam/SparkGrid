import Charts
import Observation
import SparkGridCore
import SwiftUI

#if canImport(AppKit)
  import AppKit
#else
  import UIKit
#endif

// The chart plot both apps draw (Mac and iPad, Nov 23): charts from files and Spark Grid's
// own, from series worked out of the cells. Moved here from the Mac's ImportedChartView.swift
// so the iPad draws charts the same way.

/// One plotted point. `x` is set for scatter charts.
struct ChartPoint: Identifiable, Equatable {
  let id: Int
  let label: String
  let x: Double?
  let value: Double
}

/// How a value axis labels its numbers, from the first value cell's format.
enum ChartValueStyle: Equatable {
  case plain
  /// The symbol and its side, from the cells' format: `$1.2M`, `1,2 M €`.
  case currency(CurrencyChoice)
  case percent
}

struct ChartSeriesData: Identifiable, Equatable {
  let id: Int
  let name: String
  let colorHex: String?
  let points: [ChartPoint]
  let valueStyle: ChartValueStyle
}

/// The colors the plot's hover bubble uses, the app's own on each platform.
enum ChartColors {
  #if canImport(AppKit)
    static var chrome: Color { SparkStyle.chrome }
    static var separator: Color { SparkStyle.separator }
  #else
    static var chrome: Color { Color(uiColor: .secondarySystemBackground) }
    static var separator: Color { Color(uiColor: .separator) }
  #endif
}

enum ChartDomains {
  /// Value domain from zero (or the lowest value below it) to a little above the highest.
  static func plotValueDomain(values: [Double]) -> ClosedRange<Double>? {
    let finite = values.filter(\.isFinite)
    guard let rawMax = finite.max(), let rawMin = finite.min() else { return nil }
    let lower = min(0, rawMin)
    let span = rawMax - lower
    let upper: Double
    if span > 0, span.isFinite {
      let pad = max(span * 0.08, 0.5)
      upper = rawMax + (pad.isFinite ? pad : 1)
    } else {
      upper = max(rawMax, 0) + 1
    }
    guard lower.isFinite, upper.isFinite, lower < upper else { return nil }
    return lower...upper
  }
}

/// Each series' points from the cells it names, or from the values the file saved where a cell
/// can't be read. The app supplies how to read a cell.
enum ChartSeriesBuilder {
  /// Most points drawn per series. A chart over a whole column stays responsive.
  static let pointLimit = 2_000

  static func series(
    _ chart: ImportedChart,
    number: (_ sheet: String?, CellAddress) -> Double?,
    text: (_ sheet: String?, CellAddress) -> String,
    style: (_ sheet: String?, CellAddress?) -> ChartValueStyle
  ) -> [ChartSeriesData] {
    chart.series.enumerated().map { index, series in
      let name: String
      if let ref = series.nameReference, let first = ref.addresses.first {
        let shown = text(ref.sheetName, first)
        name = shown.isEmpty ? series.name : shown
      } else {
        name = series.name
      }
      let valueCells = Array((series.values?.addresses ?? []).prefix(pointLimit))
      let categoryCells = Array((series.categories?.addresses ?? []).prefix(pointLimit))
      let count = max(valueCells.count, min(series.cachedValues.count, pointLimit))
      var points: [ChartPoint] = []
      points.reserveCapacity(count)
      for point in 0..<count {
        var value: Double?
        if point < valueCells.count {
          value = number(series.values?.sheetName, valueCells[point])
        }
        if value == nil, point < series.cachedValues.count {
          value = series.cachedValues[point]
        }
        guard let value, value.isFinite else { continue }
        var label = ""
        var x: Double?
        if point < categoryCells.count {
          let sheet = series.categories?.sheetName
          label = text(sheet, categoryCells[point])
          x = number(sheet, categoryCells[point])
        }
        if label.isEmpty, point < series.cachedCategories.count {
          label = series.cachedCategories[point]
          x = x ?? Double(label)
        }
        if label.isEmpty { label = "\(point + 1)" }
        points.append(ChartPoint(id: point, label: label, x: x, value: value))
      }
      return ChartSeriesData(
        id: index, name: name, colorHex: series.colorHex, points: points,
        valueStyle: style(series.values?.sheetName, valueCells.first))
    }
  }

  /// `<xdr:ext cx="5760000" cy="2700000"/>` in points; 12,700 EMU make a point.
  static func oneCellAnchorSize(_ anchorXML: String) -> CGSize? {
    guard
      let range = anchorXML.range(
        of: #"<(?:\w+:)?ext\s+cx="(\d+)"\s+cy="(\d+)""#, options: .regularExpression)
    else { return nil }
    let tag = String(anchorXML[range])
    let numbers = tag.split(whereSeparator: { !$0.isNumber }).compactMap { Double($0) }
    guard numbers.count >= 2 else { return nil }
    let width = numbers[numbers.count - 2] / 12_700
    let height = numbers[numbers.count - 1] / 12_700
    guard width >= 1, height >= 1 else { return nil }
    return CGSize(width: width, height: height)
  }
}

/// Where the pointer rests over a chart card, in the card's own coordinates. The grid sets it;
/// the card itself takes no mouse events, so clicks and drags still reach the grid.
@Observable
final class ChartHover {
  var location: CGPoint?

  /// The card's coordinate space, which `location` is in.
  static let space = "chart-card"
}

/// The plot for one imported chart.
struct ImportedChartPlot: View {
  let chart: ImportedChart
  let series: [ChartSeriesData]
  var hover: ChartHover?

  private struct Mark: Identifiable {
    let id: String
    let seriesName: String
    let label: String
    let x: Double?
    let value: Double
  }

  private var marks: [Mark] {
    series.flatMap { line in
      let labels = Self.positionalLabels(line.points.map(\.label))
      return zip(line.points, labels).map { point, label in
        Mark(
          id: "\(line.id)-\(point.id)", seriesName: seriesName(line), label: label, x: point.x,
          value: point.value)
      }
    }
  }

  /// Category names made distinct by place: a name used again gets zero-width spaces, which
  /// draw as nothing. Rows with the same name (West, East, West) each keep their own bar, as
  /// other spreadsheet apps draw them; the plot had stacked them on the first while sizing the
  /// value axis for one row, so bars ran out of the chart (1.10 bug hunt, Dec 8).
  static func positionalLabels(_ labels: [String]) -> [String] {
    var seen: [String: Int] = [:]
    return labels.map { label in
      let count = seen[label, default: 0]
      seen[label] = count + 1
      return count == 0 ? label : label + String(repeating: "\u{200B}", count: count)
    }
  }

  private var showsLegend: Bool {
    chart.showsLegend || series.count > 1
  }

  var body: some View {
    let marks = marks
    if marks.isEmpty {
      Text("No data to show")
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      // A trendline's equation and R² sit above the plot, clear of its axes.
      VStack(alignment: .trailing, spacing: 2) {
        trendCaption
        switch chart.kind {
        case .pie, .doughnut:
          pie(marks)
        case .scatter:
          scatter(marks)
        default:
          cartesian(marks)
        }
      }
    }
  }

  /// One horizontal bar, or one series' piece of a stacked bar, placed on a numbered row.
  private struct RowBar: Identifiable {
    let id: String
    let seriesName: String
    let start: Double
    let end: Double
    let low: Double
    let high: Double
  }

  /// Categories in the order the file lists them, top row first.
  private func rowCategories(_ marks: [Mark]) -> [String] {
    var seen = Set<String>()
    return marks.map(\.label).filter { seen.insert($0).inserted }
  }

  /// Horizontal bars with category text on the Y axis drew as hairlines between the rows, with
  /// the labels over them. Each category gets a numbered row instead; row 0 is at the bottom.
  private func rowBars(_ marks: [Mark], categories: [String]) -> [RowBar] {
    let rowOf = Dictionary(
      categories.enumerated().map { ($1, Double(categories.count - 1 - $0)) },
      uniquingKeysWith: { first, _ in first })
    let names = seriesNames
    let width = 0.8 / Double(max(1, names.count))
    var positive: [String: Double] = [:]
    var negative: [String: Double] = [:]
    return marks.compactMap { mark in
      guard let row = rowOf[mark.label] else { return nil }
      if chart.isStacked {
        let start: Double
        if mark.value >= 0 {
          start = positive[mark.label, default: 0]
          positive[mark.label] = start + mark.value
        } else {
          start = negative[mark.label, default: 0]
          negative[mark.label] = start + mark.value
        }
        return RowBar(
          id: mark.id, seriesName: mark.seriesName, start: start, end: start + mark.value,
          low: row - 0.35, high: row + 0.35)
      }
      // Side by side: the first series on top within its row.
      let slot = Double(names.count - 1 - (names.firstIndex(of: mark.seriesName) ?? 0))
      let low = row - 0.4 + slot * width
      return RowBar(
        id: mark.id, seriesName: mark.seriesName, start: 0, end: mark.value,
        low: low, high: low + width * 0.9)
    }
  }

  @ViewBuilder
  private func horizontalBars(_ marks: [Mark], domain: ClosedRange<Double>) -> some View {
    let categories = rowCategories(marks)
    let rows = Array(0..<categories.count).map(Double.init)
    let top = Double(categories.count) - 0.5
    Chart(rowBars(marks, categories: categories)) { bar in
      RectangleMark(
        xStart: .value("Start", bar.start), xEnd: .value("End", bar.end),
        yStart: .value("Row", bar.low), yEnd: .value("Row", bar.high)
      )
      .foregroundStyle(by: .value("Series", bar.seriesName))
    }
    .chartXScale(domain: domain)
    .chartXAxis {
      AxisMarks { value in
        AxisGridLine()
        AxisValueLabel {
          if let number = value.as(Double.self) {
            Text(ImportedChartPlot.axisLabel(number, style: valueStyle))
          }
        }
      }
    }
    .chartYScale(domain: -0.5...top)
    .chartYAxis {
      AxisMarks(position: .leading, values: rows) { value in
        AxisValueLabel(Self.rowLabel(value.as(Double.self), categories))
      }
    }
    .chartForegroundStyleScale(domain: seriesNames, range: seriesColors)
    .chartLegend(showsLegend ? .visible : .hidden)
    .chartOverlay { proxy in hoverLayer(proxy, marks) }
    .chartXAxisLabel(chart.valueAxisTitle)
    .chartYAxisLabel(chart.categoryAxisTitle)
  }

  /// The category drawn at a row number, or nil off the rows.
  private static func rowCategory(_ row: Double?, _ categories: [String]) -> String? {
    guard let row, row.isFinite else { return nil }
    let index = categories.count - 1 - Int(row.rounded())
    return categories.indices.contains(index) ? categories[index] : nil
  }

  private static func rowLabel(_ row: Double?, _ categories: [String]) -> String {
    rowCategory(row, categories) ?? ""
  }

  @ViewBuilder
  private func cartesian(_ marks: [Mark]) -> some View {
    let values = stackedExtremes(marks) + trendPoints(scatter: false).map(\.y)
    if let domain = ChartDomains.plotValueDomain(values: values) {
      if chart.kind == .bar {
        horizontalBars(marks, domain: domain)
      } else {
        verticalPlot(marks, domain: domain)
      }
    }
  }

  @ViewBuilder
  private func verticalPlot(_ marks: [Mark], domain: ClosedRange<Double>) -> some View {
    let trend = trendPoints(scatter: false)
    Chart {
      ForEach(marks) { mark in
        switch chart.kind {
        case .line:
          LineMark(x: .value("Category", mark.label), y: .value("Value", mark.value))
            .foregroundStyle(by: .value("Series", mark.seriesName))
          // Each series its own marker shape, so the lines read apart in grey too (Reddit, Nov 19).
          PointMark(x: .value("Category", mark.label), y: .value("Value", mark.value))
            .foregroundStyle(by: .value("Series", mark.seriesName))
            .symbol(by: .value("Series", mark.seriesName))
            .symbolSize(28)
        case .area:
          // Areas stack unless told not to; a file's standard area chart overlaps them.
          AreaMark(
            x: .value("Category", mark.label), y: .value("Value", mark.value),
            stacking: chart.isStacked ? .standard : .unstacked
          )
          .foregroundStyle(by: .value("Series", mark.seriesName))
        default:
          if chart.isStacked {
            BarMark(x: .value("Category", mark.label), y: .value("Value", mark.value))
              .foregroundStyle(by: .value("Series", mark.seriesName))
          } else {
            BarMark(x: .value("Category", mark.label), y: .value("Value", mark.value))
              .foregroundStyle(by: .value("Series", mark.seriesName))
              .position(by: .value("Series", mark.seriesName))
          }
        }
      }
      ForEach(trend) { point in
        LineMark(
          x: .value("Category", point.label), y: .value("Value", point.y),
          series: .value("Trendline", point.line)
        )
        .foregroundStyle(point.color)
        .lineStyle(Self.trendStroke)
      }
    }
    .modifier(ValueDomain(domain: domain, style: valueStyle))
    .chartForegroundStyleScale(domain: seriesNames, range: seriesColors)
    .chartLegend(showsLegend ? .visible : .hidden)
    .chartOverlay { proxy in hoverLayer(proxy, marks) }
    .chartXAxisLabel(chart.categoryAxisTitle)
    .chartYAxisLabel(chart.valueAxisTitle)
  }

  @ViewBuilder
  private func scatter(_ marks: [Mark]) -> some View {
    let points = marks.compactMap { mark in mark.x.map { (mark, $0) } }
    let trend = trendPoints(scatter: true)
    if let yDomain = ChartDomains.plotValueDomain(
      values: points.map(\.0.value) + trend.map(\.y)),
      let xDomain = ChartDomains.plotValueDomain(values: points.map(\.1))
    {
      Chart {
        ForEach(points, id: \.0.id) { mark, x in
          PointMark(x: .value("X", x), y: .value("Y", mark.value))
            .foregroundStyle(by: .value("Series", mark.seriesName))
        }
        ForEach(trend) { point in
          LineMark(
            x: .value("X", point.x), y: .value("Y", point.y),
            series: .value("Trendline", point.line)
          )
          .foregroundStyle(point.color)
          .lineStyle(Self.trendStroke)
        }
      }
      .chartXScale(domain: xDomain)
      .chartYScale(domain: yDomain)
      .chartForegroundStyleScale(domain: seriesNames, range: seriesColors)
      .chartLegend(showsLegend ? .visible : .hidden)
      .chartOverlay { proxy in hoverLayer(proxy, marks) }
      .chartXAxisLabel(chart.categoryAxisTitle)
      .chartYAxisLabel(chart.valueAxisTitle)
    }
  }

  /// The first series as slices; other apps draw a pie from one series.
  @ViewBuilder
  private func pie(_ marks: [Mark]) -> some View {
    let firstSeries = marks.first?.seriesName
    let slices = marks.filter { $0.seriesName == firstSeries && $0.value > 0 }
    if !slices.isEmpty {
      Chart(slices) { slice in
        SectorMark(
          angle: .value("Value", slice.value),
          innerRadius: .ratio(chart.kind == .doughnut ? 0.5 : 0),
          angularInset: 1
        )
        .foregroundStyle(by: .value("Category", slice.label))
      }
      .chartLegend(.visible)
      .chartOverlay { proxy in hoverLayer(proxy, slices) }
    }
  }

  // MARK: - Trendlines

  /// One point on a trendline. Category charts place it on a category; scatter charts at x.
  private struct TrendPoint: Identifiable {
    let id: String
    let line: String
    let label: String
    let x: Double
    let y: Double
    let color: Color
  }

  static let trendStroke = StrokeStyle(lineWidth: 1.6, dash: [5, 3])

  /// The trendline a series draws, if the chart gives it one.
  private func trendline(for line: ChartSeriesData) -> ChartTrendline? {
    chart.series.indices.contains(line.id) ? chart.series[line.id].trendline : nil
  }

  /// Each series' trendline fitted through its points. Category charts fit against
  /// x = 1, 2, 3…, as other spreadsheet apps do; scatter charts against their X values,
  /// drawn as a smooth curve across the X range.
  private func trendPoints(scatter: Bool) -> [TrendPoint] {
    guard chart.kind != .bar, !chart.isStacked else { return [] }
    var out: [TrendPoint] = []
    let colors = seriesColors
    for (index, line) in series.enumerated() {
      guard let trend = trendline(for: line) else { continue }
      let name = "trend-\(line.id)"
      let color = colors.indices.contains(index) ? colors[index] : .gray
      let points = scatter ? line.points.filter { $0.x != nil } : line.points
      let labels = Self.positionalLabels(points.map(\.label))
      let xs = scatter ? points.map { $0.x ?? 0 } : points.indices.map { Double($0 + 1) }
      guard let fit = trend.fit(x: xs, y: points.map(\.value)) else { continue }
      if trend.kind == .movingAverage {
        for (offset, average) in fit.averages.enumerated() {
          let label = scatter ? "" : labels[Int(average.x) - 1]
          out.append(
            TrendPoint(
              id: "\(name)-\(offset)", line: name, label: label, x: average.x, y: average.y,
              color: color))
        }
      } else if scatter {
        guard let low = xs.min(), let high = xs.max(), high > low else { continue }
        let steps = 48
        for step in 0...steps {
          let x = low + (high - low) * Double(step) / Double(steps)
          guard let y = fit.value(at: x) else { continue }
          out.append(
            TrendPoint(id: "\(name)-\(step)", line: name, label: "", x: x, y: y, color: color))
        }
      } else {
        for offset in points.indices {
          guard let y = fit.value(at: xs[offset]) else { continue }
          out.append(
            TrendPoint(
              id: "\(name)-\(offset)", line: name, label: labels[offset], x: xs[offset], y: y,
              color: color))
        }
      }
    }
    return out
  }

  /// The equation and R² of each trendline that asks to show them.
  @ViewBuilder
  private var trendCaption: some View {
    let lines: [String] = series.compactMap { line in
      guard let trend = trendline(for: line), trend.showsEquation || trend.showsRSquared
      else { return nil }
      let scatter = chart.kind == .scatter
      let points = scatter ? line.points.filter { $0.x != nil } : line.points
      let xs = scatter ? points.map { $0.x ?? 0 } : points.indices.map { Double($0 + 1) }
      guard let fit = trend.fit(x: xs, y: points.map(\.value)) else { return nil }
      var parts: [String] = []
      if trend.showsEquation, let equation = fit.equation { parts.append(equation) }
      if trend.showsRSquared, let r2 = fit.rSquared {
        parts.append("R² = \(String(format: "%.4f", r2))")
      }
      return parts.isEmpty ? nil : parts.joined(separator: "   ")
    }
    if !lines.isEmpty {
      VStack(alignment: .trailing, spacing: 1) {
        ForEach(lines, id: \.self) { Text($0) }
      }
      .font(.system(size: 10).monospacedDigit())
      .foregroundStyle(.secondary)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .allowsHitTesting(false)
    }
  }

  // MARK: - Hover

  /// A small label beside the pointer naming the bar, point, or slice under it.
  private func hoverLayer(_ proxy: ChartProxy, _ marks: [Mark]) -> some View {
    GeometryReader { geo in
      if let location = hover?.location, let plotAnchor = proxy.plotFrame {
        let origin = geo.frame(in: .named(ChartHover.space)).origin
        let local = CGPoint(x: location.x - origin.x, y: location.y - origin.y)
        let plot = geo[plotAnchor]
        if plot.contains(local),
          let text = hoverText(
            proxy, marks, at: CGPoint(x: local.x - plot.minX, y: local.y - plot.minY),
            plot: plot.size)
        {
          ChartHoverBubble(text: text)
            .position(
              x: min(max(local.x, 70), max(70, geo.size.width - 70)),
              y: max(16, local.y - 22))
        }
      }
    }
    .allowsHitTesting(false)
  }

  private func hoverText(_ proxy: ChartProxy, _ marks: [Mark], at point: CGPoint, plot: CGSize)
    -> String?
  {
    switch chart.kind {
    case .pie, .doughnut:
      return sliceText(marks, at: point, plot: plot)
    case .scatter:
      var best: (Mark, CGFloat)?
      for mark in marks {
        guard let x = mark.x, let position = proxy.position(for: (x, mark.value)) else {
          continue
        }
        let distance = hypot(position.x - point.x, position.y - point.y)
        if distance <= 14, distance < (best?.1 ?? .infinity) { best = (mark, distance) }
      }
      guard let (mark, _) = best, let x = mark.x else { return nil }
      return "\(mark.seriesName)\n\(Self.fullLabel(x, style: .plain)), \(format(mark.value))"
    case .bar:
      guard
        let label = Self.rowCategory(
          proxy.value(atY: point.y, as: Double.self), rowCategories(marks))
      else { return nil }
      return categoryText(label, marks)
    default:
      guard let label = proxy.value(atX: point.x, as: String.self) else { return nil }
      return categoryText(label, marks)
    }
  }

  /// The category and each series' value in it.
  private func categoryText(_ label: String, _ marks: [Mark]) -> String? {
    let hits = marks.filter { $0.label == label }
    guard !hits.isEmpty else { return nil }
    if hits.count == 1, series.count == 1 {
      return "\(label)\n\(format(hits[0].value))"
    }
    return ([label] + hits.map { "\($0.seriesName): \(format($0.value))" }).joined(separator: "\n")
  }

  /// The slice whose angle holds the pointer. Slices run clockwise from the top.
  private func sliceText(_ slices: [Mark], at point: CGPoint, plot: CGSize) -> String? {
    let center = CGPoint(x: plot.width / 2, y: plot.height / 2)
    let dx = point.x - center.x
    let dy = point.y - center.y
    let radius = min(plot.width, plot.height) / 2
    let distance = hypot(dx, dy)
    guard distance <= radius, chart.kind != .doughnut || distance >= radius * 0.5 else {
      return nil
    }
    var angle = atan2(dx, -dy)
    if angle < 0 { angle += 2 * .pi }
    let total = slices.reduce(0) { $0 + $1.value }
    guard total > 0 else { return nil }
    var start: Double = 0
    for slice in slices {
      let end = start + slice.value / total * 2 * .pi
      if Double(angle) >= start, Double(angle) < end {
        let share = (slice.value / total).formatted(.percent.precision(.fractionLength(0...1)))
        return "\(slice.label)\n\(format(slice.value)) (\(share))"
      }
      start = end
    }
    return nil
  }

  private func format(_ value: Double) -> String {
    Self.fullLabel(value, style: valueStyle)
  }

  /// A value in full, in its cells' style: `$3,976,281`, `12.5%`, `1,024`.
  static func fullLabel(_ value: Double, style: ChartValueStyle)
    -> String
  {
    switch style {
    case .percent:
      return RegionalNumbers.shown(value * 100, decimals: 0...2) + "%"
    case .currency(let choice):
      let digits = RegionalNumbers.shown(abs(value), decimals: 0...2)
      return (value < 0 ? "-" : "") + choice.place(digits)
    case .plain:
      return RegionalNumbers.shown(value, decimals: 0...4)
    }
  }

  // MARK: - Helpers

  private func seriesName(_ line: ChartSeriesData) -> String {
    line.name.isEmpty ? "Series \(line.id + 1)" : line.name
  }

  private var seriesNames: [String] { series.map(seriesName) }

  private var seriesColors: [Color] {
    series.enumerated().map { index, line in
      if let hex = line.colorHex, let color = Self.color(hex: hex) { return color }
      return Self.palette[index % Self.palette.count]
    }
  }

  /// Highest and lowest totals a stacked chart reaches, or every value when bars stand apart.
  private func stackedExtremes(_ marks: [Mark]) -> [Double] {
    guard chart.isStacked, chart.kind != .line else { return marks.map(\.value) }
    var positive: [String: Double] = [:]
    var negative: [String: Double] = [:]
    for mark in marks {
      if mark.value >= 0 {
        positive[mark.label, default: 0] += mark.value
      } else {
        negative[mark.label, default: 0] += mark.value
      }
    }
    return Array(positive.values) + Array(negative.values) + [0]
  }

  static let palette: [Color] = [
    Color(red: 0.27, green: 0.45, blue: 0.77), Color(red: 0.93, green: 0.49, blue: 0.19),
    Color(red: 0.65, green: 0.65, blue: 0.65), Color(red: 1.0, green: 0.75, blue: 0.0),
    Color(red: 0.36, green: 0.61, blue: 0.84), Color(red: 0.44, green: 0.68, blue: 0.28),
  ]

  static func color(hex: String) -> Color? {
    guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
    return Color(
      red: Double((value >> 16) & 0xFF) / 255,
      green: Double((value >> 8) & 0xFF) / 255,
      blue: Double(value & 0xFF) / 255)
  }

  private var valueStyle: ChartValueStyle {
    series.first?.valueStyle ?? .plain
  }

  /// `$4M`, `250K`, `25%`: short labels for a value axis, in the cells' own style.
  static func axisLabel(_ value: Double, style: ChartValueStyle)
    -> String
  {
    if case .percent = style {
      return RegionalNumbers.shown(value * 100, decimals: 0...1) + "%"
    }
    let magnitude = abs(value)
    let short: String
    if magnitude >= 1_000_000_000 {
      short = RegionalNumbers.shown(value / 1_000_000_000, decimals: 0...1) + "B"
    } else if magnitude >= 1_000_000 {
      short = RegionalNumbers.shown(value / 1_000_000, decimals: 0...1) + "M"
    } else if magnitude >= 10_000 {
      short = RegionalNumbers.shown(value / 1_000, decimals: 0...1) + "K"
    } else {
      short = RegionalNumbers.shown(value, decimals: 0...2)
    }
    if case .currency(let choice) = style {
      return short.hasPrefix("-")
        ? "-" + choice.place(String(short.dropFirst())) : choice.place(short)
    }
    return short
  }

  /// The value axis's range and labels on the axis it runs along.
  private struct ValueDomain: ViewModifier {
    let domain: ClosedRange<Double>
    let style: ChartValueStyle

    func body(content: Content) -> some View {
      content.chartYScale(domain: domain)
        .chartYAxis {
          AxisMarks(position: .leading) { value in
            AxisGridLine()
            AxisValueLabel {
              if let number = value.as(Double.self) {
                Text(ImportedChartPlot.axisLabel(number, style: style))
              }
            }
          }
        }
    }
  }
}

/// The label a chart shows beside the pointer.
struct ChartHoverBubble: View {
  let text: String

  var body: some View {
    Text(text)
      .font(.system(size: 11))
      .multilineTextAlignment(.leading)
      .padding(.horizontal, 7)
      .padding(.vertical, 4)
      .background(ChartColors.chrome, in: RoundedRectangle(cornerRadius: 5))
      .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(ChartColors.separator, lineWidth: 1))
      .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
      .fixedSize()
  }
}
