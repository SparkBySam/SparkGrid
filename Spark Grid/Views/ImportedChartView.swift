import Charts
import Observation
import SparkGridCore
import SwiftUI

/// A chart from another app, drawn on the sheet where the file placed it. It reads its cells
/// each time the workbook changes. It can be moved, resized and edited; edits rewrite its own
/// chart part, so other apps open the same chart.
struct ImportedChartCard: View {
  let placement: SpreadsheetViewModel.ImportedChartPlacement
  /// Read by the grid before the card is built. Read inside `body`, an edited value did not
  /// always redraw the chart, because nothing the card was given had changed.
  let series: [SpreadsheetViewModel.ImportedChartSeriesData]
  var viewModel: SpreadsheetViewModel
  var hover: ChartHover?
  /// Drawn for Copy or Save Chart as Image: no selection frame or handles.
  var exporting = false

  private var selected: Bool { !exporting && viewModel.selectedImportedChartID == placement.id }

  var body: some View {
    GeometryReader { geo in
      let pad: CGFloat = 8
      let title = placement.chart.title.trimmingCharacters(in: .whitespacesAndNewlines)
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
          ImportedChartPlot(chart: placement.chart, series: series, hover: hover)
            .frame(width: plotWidth, height: plotHeight)
        }
      }
      .padding(pad)
    }
    .coordinateSpace(name: ChartHover.space)
    .background(SparkStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
    .overlay(
      RoundedRectangle(cornerRadius: 6)
        .strokeBorder(
          selected ? SparkStyle.accent : SparkStyle.separator, lineWidth: selected ? 2 : 1)
    )
    .overlay {
      if selected { ChartFrameHandleMarks() }
    }
    .allowsHitTesting(false)
  }
}

/// Flipped so the card lines up with the grid's top-left coordinates.
final class ImportedChartHost: NSHostingView<ImportedChartCard> {
  required init(rootView: ImportedChartCard) {
    super.init(rootView: rootView)
    isFlipped = true
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    isFlipped = true
  }
}
