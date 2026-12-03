import SparkGridCore
import SwiftUI
import UIKit

/// The file's charts over the grid, where the file placed them, drawn with the plot the Mac
/// uses (`ImportedChartPlot`, Shared/ChartPlot.swift). They take no touches; the cells under
/// them still select (iPad version, Nov 23).
final class ChartsLayer: UIView {
  private var hosts: [Int: UIHostingController<ChartCardView>] = [:]
  /// Long-press menu for Spark Grid's own charts: Edit… and Delete (Nov 24).
  var menu: ((Int) -> UIMenu?)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    clipsToBounds = true
    backgroundColor = .clear
  }

  /// Only Spark Grid's own charts take touches; everywhere else the grid gets them.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    for (id, host) in hosts where id >= WorkbookDocument.nativeChartBase && !host.view.isHidden {
      if host.view.frame.contains(point) { return host.view }
    }
    return nil
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  /// Places each chart. `rect` gives a chart's frame in this view's coordinates.
  func update(
    placements: [WorkbookDocument.ChartPlacement], revision: Int,
    series: (ImportedChart) -> [ChartSeriesData], rect: (WorkbookDocument.ChartPlacement) -> CGRect
  ) {
    let live = Set(placements.map(\.id))
    for id in hosts.keys where !live.contains(id) {
      hosts[id]?.view.removeFromSuperview()
      hosts[id] = nil
    }
    for placement in placements {
      let frame = rect(placement)
      guard frame.width >= 1, frame.height >= 1 else {
        hosts[placement.id]?.view.isHidden = true
        continue
      }
      let card = ChartCardView(chart: placement.chart, revision: revision, series: series)
      let host: UIHostingController<ChartCardView>
      if let existing = hosts[placement.id] {
        host = existing
        if existing.rootView.revision != revision || existing.rootView.chart != placement.chart {
          existing.rootView = card
        }
      } else {
        host = UIHostingController(rootView: card)
        host.view.backgroundColor = .clear
        if placement.id >= WorkbookDocument.nativeChartBase {
          host.view.addInteraction(UIContextMenuInteraction(delegate: self))
          host.view.tag = placement.id
        } else {
          host.view.isUserInteractionEnabled = false
        }
        addSubview(host.view)
        hosts[placement.id] = host
      }
      host.view.isHidden = !frame.intersects(bounds)
      if host.view.frame != frame { host.view.frame = frame }
    }
  }
}

extension ChartsLayer: UIContextMenuInteractionDelegate {
  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
  ) -> UIContextMenuConfiguration? {
    guard let id = interaction.view?.tag, let menu = menu?(id) else { return nil }
    return UIContextMenuConfiguration(actionProvider: { _ in menu })
  }
}

/// One chart's card: title, plot, background and edge, as on the Mac.
struct ChartCardView: View {
  let chart: ImportedChart
  /// The document's revision when the series were read; a new one redraws the chart.
  let revision: Int
  let seriesData: [ChartSeriesData]

  init(chart: ImportedChart, revision: Int, series: (ImportedChart) -> [ChartSeriesData]) {
    self.chart = chart
    self.revision = revision
    seriesData = series(chart)
  }

  var body: some View {
    GeometryReader { geo in
      let pad: CGFloat = 8
      let title = chart.title.trimmingCharacters(in: .whitespacesAndNewlines)
      let titleHeight: CGFloat = title.isEmpty ? 0 : 16
      let plotHeight = geo.size.height - pad * 2 - titleHeight
      let plotWidth = geo.size.width - pad * 2
      VStack(alignment: .leading, spacing: 0) {
        if !title.isEmpty {
          Text(title)
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .center)
            .frame(height: titleHeight)
        }
        if plotHeight >= 40, plotWidth >= 60 {
          ImportedChartPlot(chart: chart, series: seriesData, hover: nil)
            .frame(width: plotWidth, height: plotHeight)
        }
      }
      .padding(pad)
    }
    .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 6))
    .overlay(
      RoundedRectangle(cornerRadius: 6).strokeBorder(Color(uiColor: .separator), lineWidth: 1))
  }
}
