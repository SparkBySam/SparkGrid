import SparkGridCore
import SwiftUI
import UIKit

/// The grid on iPad: a scroll view as big as the sheet, with a canvas that stays on screen and
/// draws the cells under it, using the Mac's cell drawing (`CellFormatRenderer`). Tap selects a
/// cell, double tap edits it, pinch zooms; frozen rows and columns stay put. Keys from a
/// keyboard come through SwiftUI focus on the screen (`WorkbookScreen`) (iPad version, step 2,
/// Nov 23).
struct GridView: UIViewRepresentable {
  @ObservedObject var document: WorkbookDocument
  /// The active cell.
  @Binding var selection: CellAddress
  /// The other corner of a selected range; nil when one cell is selected.
  @Binding var rangeEnd: CellAddress?
  /// More ranges selected with it (Select Blank Cells), drawn washed like the selection.
  var otherRanges: [CellRange] = []
  var onEdit: () -> Void
  var onTap: () -> Void
  /// Cut, Copy, Paste and Clear from the edit menu a long press shows.
  var onMenu: (GridMenuAction) -> Void
  var canEdit: Bool
  /// A column or row edge dragged in the headers: which, its new size, and whether the finger
  /// has lifted.
  var onResize: (_ isColumn: Bool, _ index: Int, _ size: CGFloat, _ final: Bool) -> Void
  /// A tap on a filter button in a header cell: its column.
  var onFilterButton: (Int) -> Void
  /// A tap on the mark where rows or columns are hidden: columns or rows, and one hidden index.
  var onUnhideRun: (_ isColumn: Bool, _ index: Int) -> Void = { _, _ in }
  var onToggleGroup: (_ isColumn: Bool, _ index: Int) -> Void = { _, _ in }
  /// The fill handle let go: the selection and the cell it was dragged to.
  var onFill: (_ source: CellRange, _ end: CellAddress) -> Void = { _, _ in }
  /// A chart's long-press menu, by placement id.
  var chartMenu: (Int) -> UIMenu? = { _ in nil }
  var pictureMenu: (UUID) -> UIMenu? = { _ in nil }
  var onMovePicture: (UUID, CellAddress, CGPoint) -> Void = { _, _, _ in }

  func makeUIView(context: Context) -> GridScrollView {
    let view = GridScrollView()
    updateUIView(view, context: context)
    return view
  }

  func updateUIView(_ view: GridScrollView, context: Context) {
    view.onSelect = { address in
      selection = address
      rangeEnd = nil
    }
    view.onSelectRange = { start, end in
      selection = start
      rangeEnd = end == start ? nil : end
    }
    view.onExtend = { end in rangeEnd = end == selection ? nil : end }
    view.onEdit = onEdit
    view.onTap = onTap
    view.onMenu = onMenu
    view.canEdit = canEdit
    view.showsFillHandle = canEdit
    view.onResize = onResize
    view.onFilterButton = onFilterButton
    view.onUnhideRun = onUnhideRun
    view.onToggleGroup = onToggleGroup
    view.onFill = onFill
    view.chartMenu = chartMenu
    view.pictureMenu = pictureMenu
    view.onMovePicture = onMovePicture
    view.update(
      document: document, selection: selection,
      range: CellRange(start: selection, end: rangeEnd ?? selection), otherRanges: otherRanges)
  }
}

/// What the grid's edit menu offers.
enum GridMenuAction {
  case cut, copy, paste, clear
  case createFilter, removeFilter
  case note
  case insertRows, deleteRows, insertColumns, deleteColumns
  case hideRows, unhideRows, hideColumns, unhideColumns
  case pasteValues, pasteFormats, pasteFormulas, pasteTransposed, fillDown, fillRight
  case sortAscending, sortDescending, sortCustom
}

/// Where each row and column starts, for one sheet at one zoom.
struct GridMetrics {
  static let rowHeaderWidth: CGFloat = 46
  static let columnHeaderHeight: CGFloat = 26

  /// `columnStarts[c]` is column c's left edge from the first column; one more than the columns.
  var columnStarts: [CGFloat] = [0]
  var rowStarts: [CGFloat] = [0]
  var zoom: CGFloat = 1
  var frozenColumns = 0
  var frozenRows = 0

  init() {}

  init(sheet: Sheet, zoom: CGFloat) {
    self.zoom = zoom
    // Past the used area by a screen or so, and at least the usual empty grid.
    let columns = max(sheet.effectiveColumnCount, sheet.maxPopulatedColumn + 10, 26)
    let rows = max(sheet.effectiveRowCount, sheet.maxPopulatedRow + 40, 200)
    columnStarts = Self.starts(count: columns) { col in
      sheet.isColumnHidden(col)
        ? 0 : sheet.columnWidth(for: col, default: Workbook.defaultColumnWidth) * zoom
    }
    rowStarts = Self.starts(count: rows) { row in
      sheet.isRowHidden(row) || sheet.isRowFiltered(row)
        ? 0 : sheet.rowHeight(for: row, default: Workbook.defaultRowHeight) * zoom
    }
    frozenColumns = min(max(sheet.frozenColumns, 0), columns)
    frozenRows = min(max(sheet.frozenRows, 0), rows)
  }

  private static func starts(count: Int, size: (Int) -> CGFloat) -> [CGFloat] {
    var starts = [CGFloat](repeating: 0, count: count + 1)
    for index in 0..<count { starts[index + 1] = starts[index] + size(index) }
    return starts
  }

  var columnCount: Int { columnStarts.count - 1 }
  var rowCount: Int { rowStarts.count - 1 }
  var width: CGFloat { columnStarts.last ?? 0 }
  var height: CGFloat { rowStarts.last ?? 0 }
  var frozenWidth: CGFloat { columnStarts[frozenColumns] }
  var frozenHeight: CGFloat { rowStarts[frozenRows] }

  /// The column or row at `offset`, clamped to the grid.
  static func index(at offset: CGFloat, in starts: [CGFloat]) -> Int {
    var low = 0
    var high = starts.count - 2
    guard high >= 0 else { return 0 }
    while low < high {
      let mid = (low + high + 1) / 2
      if starts[mid] <= offset { low = mid } else { high = mid - 1 }
    }
    return low
  }

  func column(at x: CGFloat) -> Int { Self.index(at: x, in: columnStarts) }
  func row(at y: CGFloat) -> Int { Self.index(at: y, in: rowStarts) }

  /// A cell's rectangle in grid coordinates (from the first cell, without headers).
  func rect(_ range: CellRange) -> CGRect {
    let n = range.normalized
    let maxCol = min(n.maxCol, columnCount - 1)
    let maxRow = min(n.maxRow, rowCount - 1)
    guard n.minCol <= maxCol, n.minRow <= maxRow else { return .zero }
    return CGRect(
      x: columnStarts[n.minCol], y: rowStarts[n.minRow],
      width: columnStarts[maxCol + 1] - columnStarts[n.minCol],
      height: rowStarts[maxRow + 1] - rowStarts[n.minRow])
  }

  func rect(row: Int, col: Int) -> CGRect {
    rect(CellRange(start: CellAddress(row: row, col: col), end: CellAddress(row: row, col: col)))
  }
}

final class GridScrollView: UIScrollView, UIScrollViewDelegate {
  var onSelect: ((CellAddress) -> Void)?
  var onSelectRange: ((CellAddress, CellAddress) -> Void)?
  var onExtend: ((CellAddress) -> Void)?
  var onMenu: ((GridMenuAction) -> Void)?
  var canEdit = true
  var showsFillHandle: Bool {
    get { canvas.showsFillHandle }
    set {
      guard canvas.showsFillHandle != newValue else { return }
      canvas.showsFillHandle = newValue
      canvas.setNeedsDisplay()
    }
  }
  var onResize: ((Bool, Int, CGFloat, Bool) -> Void)?
  var onFilterButton: ((Int) -> Void)?
  var onUnhideRun: ((Bool, Int) -> Void)?
  var onToggleGroup: ((Bool, Int) -> Void)?
  var onFill: ((CellRange, CellAddress) -> Void)?
  var pictureMenu: ((UUID) -> UIMenu?)? {
    get { picturesLayer.menu }
    set { picturesLayer.menu = newValue }
  }
  /// A picture let go with its top left at a cell plus an offset in points.
  var onMovePicture: ((UUID, CellAddress, CGPoint) -> Void)?

  var chartMenu: ((Int) -> UIMenu?)? {
    get { chartsLayer.menu }
    set { chartsLayer.menu = newValue }
  }
  /// The fill handle's drag, and the cell it is over.
  private weak var fillGesture: UIPanGestureRecognizer?
  private var fillEnd: CellAddress?
  private var editMenu: UIEditMenuInteraction?
  /// The column or row edge being dragged, and where the drag started.
  private weak var resizeGesture: UIPanGestureRecognizer?
  private var resizing: (isColumn: Bool, index: Int, startSize: CGFloat, startPoint: CGFloat)?
  /// Set while a long press drags out a range, so lifting the finger can show the menu.
  private var longPressMoved = false
  /// What a header tap selected, for the menu's Insert and Delete.
  enum HeaderSelection { case none, rows, columns }
  private(set) var headerSelection = HeaderSelection.none
  private var pressStart: CellAddress?
  var onEdit: (() -> Void)?
  /// After a tap, so the screen can give the grid the keyboard.
  var onTap: (() -> Void)?

  private let canvas = GridCanvasView()
  /// Charts over the cells, clipped to the area past the headers; it moves with the canvas.
  private let chartsLayer = ChartsLayer()
  private let picturesLayer = PicturesLayer()
  /// Drawn over the charts: the headers, so a chart scrolled under them is hidden.
  private let headerCover = HeaderCoverView()
  private weak var document: WorkbookDocument?
  private var drawnRevision = -1
  private var sheetID: UUID?
  private var zoom: CGFloat = 1
  private var pinchStartZoom: CGFloat = 1
  static let zoomRange: ClosedRange<CGFloat> = 0.5...2.5

  override init(frame: CGRect) {
    super.init(frame: frame)
    delegate = self
    backgroundColor = .systemBackground
    contentInsetAdjustmentBehavior = .never
    alwaysBounceVertical = true
    alwaysBounceHorizontal = true
    addSubview(canvas)
    addSubview(chartsLayer)
    addSubview(picturesLayer)
    addSubview(headerCover)
    headerCover.canvas = canvas

    let doubleTap = UITapGestureRecognizer(target: self, action: #selector(didDoubleTap(_:)))
    doubleTap.numberOfTapsRequired = 2
    addGestureRecognizer(doubleTap)
    // A tap selects at once; waiting to rule out a double tap made a quick tap on the formula
    // bar type into the cell selected before.
    let tap = UITapGestureRecognizer(target: self, action: #selector(didTap(_:)))
    addGestureRecognizer(tap)
    addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(didPinch(_:))))
    // Press and hold, then drag, to select a range; lift without moving for the edit menu.
    let longPress = UILongPressGestureRecognizer(
      target: self, action: #selector(didLongPress(_:)))
    longPress.minimumPressDuration = 0.35
    addGestureRecognizer(longPress)
    // Drag a line between two column letters or row numbers to resize, as on the Mac.
    let resize = UIPanGestureRecognizer(target: self, action: #selector(didResize(_:)))
    addGestureRecognizer(resize)
    resizeGesture = resize
    panGestureRecognizer.require(toFail: resize)
    // Drag the dot at the selection's corner to fill, as on the Mac.
    let fill = UIPanGestureRecognizer(target: self, action: #selector(didDragFill(_:)))
    addGestureRecognizer(fill)
    fillGesture = fill
    panGestureRecognizer.require(toFail: fill)
    let menu = UIEditMenuInteraction(delegate: self)
    addInteraction(menu)
    editMenu = menu
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  func update(
    document: WorkbookDocument, selection: CellAddress, range: CellRange,
    otherRanges: [CellRange] = []
  ) {
    self.document = document
    canvas.document = document
    let sheet = document.activeSheet
    if document.revision != drawnRevision || sheet.id != sheetID {
      let sheetChanged = sheet.id != sheetID
      drawnRevision = document.revision
      sheetID = sheet.id
      relayout()
      if sheetChanged { contentOffset = .zero }
    }
    // A header selection ends when the range no longer runs the grid's width or height.
    let n = range.normalized
    if headerSelection == .rows, n.minCol != 0 || n.maxCol < canvas.metrics.columnCount - 1 {
      headerSelection = .none
    }
    if headerSelection == .columns, n.minRow != 0 || n.maxRow < canvas.metrics.rowCount - 1 {
      headerSelection = .none
    }
    if canvas.otherRanges != otherRanges {
      canvas.otherRanges = otherRanges
      canvas.setNeedsDisplay()
    }
    if canvas.selection != selection || canvas.range != range {
      let activeMoved = canvas.selection != selection
      let endMoved = canvas.range.end != range.end
      canvas.selection = selection
      canvas.range = range
      // Keep in view whichever corner moved: the active cell, or the end a drag or Shift moves.
      if activeMoved { scrollToVisible(selection) } else if endMoved { scrollToVisible(range.end) }
      canvas.setNeedsDisplay()
      headerCover.setNeedsDisplay()
    }
  }

  private func relayout() {
    guard let document else { return }
    canvas.metrics = GridMetrics(sheet: document.activeSheet, zoom: zoom)
    contentSize = CGSize(
      width: GridMetrics.rowHeaderWidth + canvas.metrics.width,
      height: GridMetrics.columnHeaderHeight + canvas.metrics.height)
    canvas.setNeedsDisplay()
    // Charts follow the new sizes and values.
    setNeedsLayout()
  }

  private var laidOutHeight: CGFloat = 0

  override func layoutSubviews() {
    super.layoutSubviews()
    // A strip shown above the grid (a note, a link, Find) makes it shorter after the selection
    // moved: the selected cell is scrolled into view again.
    if bounds.height != laidOutHeight {
      let shrank = bounds.height < laidOutHeight
      laidOutHeight = bounds.height
      if shrank { scrollToVisible(canvas.selection) }
    }
    // The canvas covers what's on screen and draws the cells under it.
    canvas.frame = CGRect(origin: contentOffset, size: bounds.size)
    canvas.setNeedsDisplay()
    headerCover.frame = canvas.frame
    headerCover.setNeedsDisplay()
    layoutCharts()
    layoutPictures()
  }

  /// Puts each chart where its anchor markers say, in grid points at the current zoom.
  /// Puts each picture where its anchor says, in grid points at the current zoom.
  private func layoutPictures() {
    let header = CGSize(width: GridMetrics.rowHeaderWidth, height: GridMetrics.columnHeaderHeight)
    picturesLayer.frame = CGRect(
      x: contentOffset.x + header.width, y: contentOffset.y + header.height,
      width: max(0, bounds.width - header.width), height: max(0, bounds.height - header.height))
    guard let document else { return }
    let metrics = canvas.metrics
    let pictures = document.activeSheet.images
    guard !pictures.isEmpty || !picturesLayer.subviews.isEmpty else { return }
    picturesLayer.onMove = { [weak self] id, point, ended in
      guard ended, let self else { return }
      // Back from the layer to the grid, then to a cell and the offset inside it.
      let x = (point.x + self.contentOffset.x) / metrics.zoom * metrics.zoom
      let y = point.y + self.contentOffset.y
      let col = metrics.column(at: x)
      let row = metrics.row(at: y)
      let offset = CGPoint(
        x: (x - metrics.columnStarts[col]) / metrics.zoom,
        y: (y - metrics.rowStarts[row]) / metrics.zoom)
      self.onMovePicture?(id, CellAddress(row: row, col: col), offset)
    }
    picturesLayer.update(
      pictures,
      frame: { picture in
        let col = min(max(picture.anchorCol, 0), metrics.columnCount)
        let row = min(max(picture.anchorRow, 0), metrics.rowCount)
        let x =
          metrics.columnStarts[col] + SheetImage.points(fromEMU: picture.colOffsetEMU)
          * metrics.zoom
        let y =
          metrics.rowStarts[row] + SheetImage.points(fromEMU: picture.rowOffsetEMU) * metrics.zoom
        return CGRect(
          x: x - self.contentOffset.x, y: y - self.contentOffset.y,
          width: SheetImage.points(fromEMU: picture.widthEMU) * metrics.zoom,
          height: SheetImage.points(fromEMU: picture.heightEMU) * metrics.zoom)
      }, canEdit: canEdit)
  }

  private func layoutCharts() {
    let header = CGSize(width: GridMetrics.rowHeaderWidth, height: GridMetrics.columnHeaderHeight)
    chartsLayer.frame = CGRect(
      x: contentOffset.x + header.width, y: contentOffset.y + header.height,
      width: max(0, bounds.width - header.width), height: max(0, bounds.height - header.height))
    guard let document else { return }
    let metrics = canvas.metrics
    let placements = document.chartPlacements
    guard !placements.isEmpty || !chartsLayer.subviews.isEmpty else { return }
    func point(_ marker: DrawingMarker) -> CGPoint {
      let col = min(max(marker.col, 0), metrics.columnCount)
      let row = min(max(marker.row, 0), metrics.rowCount)
      return CGPoint(
        x: metrics.columnStarts[col] + CGFloat(marker.colOffset) / 12_700 * metrics.zoom,
        y: metrics.rowStarts[row] + CGFloat(marker.rowOffset) / 12_700 * metrics.zoom)
    }
    chartsLayer.update(
      placements: placements, revision: document.revision,
      series: { document.chartSeries($0) },
      rect: { placement in
        let origin = point(placement.from)
        let end: CGPoint
        if let to = placement.to {
          end = point(to)
        } else {
          let size = placement.size ?? CGSize(width: 480, height: 288)
          end = CGPoint(
            x: origin.x + size.width * metrics.zoom, y: origin.y + size.height * metrics.zoom)
        }
        return CGRect(
          x: origin.x - self.contentOffset.x, y: origin.y - self.contentOffset.y,
          width: max(0, end.x - origin.x), height: max(0, end.y - origin.y))
      })
  }

  /// Scrolls just far enough to show a cell clear of the headers and frozen panes.
  private func scrollToVisible(_ address: CellAddress) {
    let metrics = canvas.metrics
    let cell = metrics.rect(row: address.row, col: address.col)
    var offset = contentOffset
    let width = bounds.width - GridMetrics.rowHeaderWidth
    let height = bounds.height - GridMetrics.columnHeaderHeight
    guard width > 0, height > 0 else { return }
    if address.col >= metrics.frozenColumns {
      if cell.minX < metrics.frozenWidth + offset.x { offset.x = cell.minX - metrics.frozenWidth }
      if cell.maxX > offset.x + width { offset.x = cell.maxX - width }
    }
    if address.row >= metrics.frozenRows {
      if cell.minY < metrics.frozenHeight + offset.y { offset.y = cell.minY - metrics.frozenHeight }
      if cell.maxY > offset.y + height { offset.y = cell.maxY - height }
    }
    offset.x = max(0, offset.x)
    offset.y = max(0, offset.y)
    if offset != contentOffset { setContentOffset(offset, animated: false) }
  }

  /// The cell under a point in the scroll view, through the frozen panes.
  private func address(at point: CGPoint) -> CellAddress? {
    let metrics = canvas.metrics
    let local = CGPoint(x: point.x - contentOffset.x, y: point.y - contentOffset.y)
    let x = local.x - GridMetrics.rowHeaderWidth
    let y = local.y - GridMetrics.columnHeaderHeight
    guard x > 0, y > 0 else { return nil }
    let col = metrics.column(at: x < metrics.frozenWidth ? x : x + contentOffset.x)
    let row = metrics.row(at: y < metrics.frozenHeight ? y : y + contentOffset.y)
    var address = CellAddress(row: row, col: col)
    if let sheet = document?.activeSheet { address = sheet.mergeAnchor(for: address) }
    return address
  }

  @objc private func didTap(_ gesture: UITapGestureRecognizer) {
    let point = gesture.location(in: self)
    if let button = outlineButton(at: point) {
      onToggleGroup?(button.isColumn, button.index)
      return
    }
    if let hidden = hiddenMark(at: point) {
      onUnhideRun?(hidden.isColumn, hidden.index)
      return
    }
    if let header = headerRange(at: point) {
      let n = header.normalized
      headerSelection =
        n.minCol == 0 && n.minRow == 0 ? .none : (n.minCol == 0 ? .rows : .columns)
      onSelectRange?(header.start, header.end)
      onTap?()
      return
    }
    guard let address = address(at: point) else { return }
    if let col = filterButtonColumn(at: point, address: address) {
      onSelect?(address)
      onFilterButton?(col)
      return
    }
    headerSelection = .none
    onSelect?(address)
    onTap?()
  }

  /// The column whose filter button is under a point: the right part of a filter header cell,
  /// a finger wide.
  private func filterButtonColumn(at point: CGPoint, address: CellAddress) -> Int? {
    guard let filter = document?.filter, address.row == filter.headerRow,
      filter.isColumnActive(address.col)
    else { return nil }
    let metrics = canvas.metrics
    let local = point.x - contentOffset.x - GridMetrics.rowHeaderWidth
    let x = local < metrics.frozenWidth ? local : local + contentOffset.x
    let right = metrics.columnStarts[address.col + 1]
    return right - x <= max(28, 22 * metrics.zoom) ? address.col : nil
  }

  /// The row or column whose group button is under the finger: the start of its header cell,
  /// a little wider than the box.
  private func outlineButton(at point: CGPoint) -> (isColumn: Bool, index: Int)? {
    guard let document else { return nil }
    let metrics = canvas.metrics
    let local = CGPoint(x: point.x - contentOffset.x, y: point.y - contentOffset.y)
    let reach = GridCanvasView.outlineButtonSide + 6
    if local.y <= GridMetrics.columnHeaderHeight, local.x > GridMetrics.rowHeaderWidth {
      let buttons = document.outlineButtons(.columns)
      guard !buttons.isEmpty else { return nil }
      let x = local.x - GridMetrics.rowHeaderWidth
      let gridX = x < metrics.frozenWidth ? x : x + contentOffset.x
      let col = metrics.column(at: gridX)
      if buttons[col] != nil, gridX - metrics.columnStarts[col] <= reach { return (true, col) }
    } else if local.x <= reach, local.y > GridMetrics.columnHeaderHeight {
      let buttons = document.outlineButtons(.rows)
      guard !buttons.isEmpty else { return nil }
      let y = local.y - GridMetrics.columnHeaderHeight
      let row = metrics.row(at: y < metrics.frozenHeight ? y : y + contentOffset.y)
      if buttons[row] != nil { return (false, row) }
    }
    return nil
  }

  /// The hidden column or row whose mark in the headers is under the finger, if any.
  private func hiddenMark(at point: CGPoint) -> (isColumn: Bool, index: Int)? {
    guard let sheet = document?.activeSheet else { return nil }
    let metrics = canvas.metrics
    let local = CGPoint(x: point.x - contentOffset.x, y: point.y - contentOffset.y)
    let reach: CGFloat = 12
    if local.y <= GridMetrics.columnHeaderHeight, local.x > GridMetrics.rowHeaderWidth {
      guard !sheet.fileExtras.hiddenColumns.isEmpty else { return nil }
      let x = local.x - GridMetrics.rowHeaderWidth
      let gridX = x < metrics.frozenWidth ? x : x + contentOffset.x
      let col = metrics.column(at: gridX)
      for c in [col - 1, col + 1, col] where c >= 0 && c < metrics.columnCount {
        if sheet.isColumnHidden(c), abs(metrics.columnStarts[c] - gridX) <= reach {
          return (true, c)
        }
      }
    } else if local.x <= GridMetrics.rowHeaderWidth, local.y > GridMetrics.columnHeaderHeight {
      guard !sheet.fileExtras.hiddenRows.isEmpty else { return nil }
      let y = local.y - GridMetrics.columnHeaderHeight
      let gridY = y < metrics.frozenHeight ? y : y + contentOffset.y
      let row = metrics.row(at: gridY)
      for r in [row - 1, row + 1, row] where r >= 0 && r < metrics.rowCount {
        if sheet.isRowHidden(r), abs(metrics.rowStarts[r] - gridY) <= reach { return (false, r) }
      }
    }
    return nil
  }

  /// A tap on a column letter selects the column, on a row number the row, on the corner the
  /// whole sheet.
  private func headerRange(at point: CGPoint) -> CellRange? {
    let metrics = canvas.metrics
    let local = CGPoint(x: point.x - contentOffset.x, y: point.y - contentOffset.y)
    let inColumnHeader = local.y <= GridMetrics.columnHeaderHeight
    let inRowHeader = local.x <= GridMetrics.rowHeaderWidth
    guard inColumnHeader || inRowHeader else { return nil }
    let lastRow = metrics.rowCount - 1
    let lastCol = metrics.columnCount - 1
    if inColumnHeader && inRowHeader {
      return CellRange(start: .origin, end: CellAddress(row: lastRow, col: lastCol))
    }
    if inColumnHeader {
      let x = local.x - GridMetrics.rowHeaderWidth
      let col = metrics.column(at: x < metrics.frozenWidth ? x : x + contentOffset.x)
      return CellRange(
        start: CellAddress(row: 0, col: col), end: CellAddress(row: lastRow, col: col))
    }
    let y = local.y - GridMetrics.columnHeaderHeight
    let row = metrics.row(at: y < metrics.frozenHeight ? y : y + contentOffset.y)
    return CellRange(start: CellAddress(row: row, col: 0), end: CellAddress(row: row, col: lastCol))
  }

  @objc private func didLongPress(_ gesture: UILongPressGestureRecognizer) {
    let point = gesture.location(in: self)
    switch gesture.state {
    case .began:
      longPressMoved = false
      pressStart = address(at: point)
      // The finger selects now, not scrolls.
      isScrollEnabled = false
      // Holding inside the selection keeps it, for the menu; elsewhere it selects that cell.
      if let start = pressStart, !canvas.range.contains(start) {
        onSelect?(start)
      }
    case .changed:
      guard let start = pressStart, let address = address(at: point) else { return }
      if !longPressMoved, address != start {
        longPressMoved = true
        onSelect?(start)
      }
      guard longPressMoved else { return }
      onExtend?(address)
      autoscroll(toward: point)
    case .ended:
      isScrollEnabled = true
      if !longPressMoved {
        editMenu?.presentEditMenu(
          with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
      }
      onTap?()
    case .cancelled, .failed:
      isScrollEnabled = true
    default:
      break
    }
  }

  /// The column or row whose right or bottom edge is under a point in the headers, within a
  /// finger's reach (12 points), unscaled from the zoom.
  fileprivate func edge(at point: CGPoint) -> (isColumn: Bool, index: Int)? {
    let metrics = canvas.metrics
    let local = CGPoint(x: point.x - contentOffset.x, y: point.y - contentOffset.y)
    let reach: CGFloat = 12
    if local.y <= GridMetrics.columnHeaderHeight, local.x > GridMetrics.rowHeaderWidth {
      let x = local.x - GridMetrics.rowHeaderWidth
      let gridX = x < metrics.frozenWidth ? x : x + contentOffset.x
      let col = metrics.column(at: gridX)
      let right = metrics.columnStarts[col + 1]
      let left = metrics.columnStarts[col]
      if abs(gridX - right) <= reach { return (true, col) }
      if col > 0, abs(gridX - left) <= reach { return (true, col - 1) }
      return nil
    }
    if local.x <= GridMetrics.rowHeaderWidth, local.y > GridMetrics.columnHeaderHeight {
      let y = local.y - GridMetrics.columnHeaderHeight
      let gridY = y < metrics.frozenHeight ? y : y + contentOffset.y
      let row = metrics.row(at: gridY)
      if abs(gridY - metrics.rowStarts[row + 1]) <= reach { return (false, row) }
      if row > 0, abs(gridY - metrics.rowStarts[row]) <= reach { return (false, row - 1) }
    }
    return nil
  }

  @objc private func didResize(_ gesture: UIPanGestureRecognizer) {
    let point = gesture.location(in: self)
    let metrics = canvas.metrics
    switch gesture.state {
    case .began, .changed, .ended:
      guard let resizing else { return }
      let moved = ((resizing.isColumn ? point.x : point.y) - resizing.startPoint) / metrics.zoom
      onResize?(
        resizing.isColumn, resizing.index, resizing.startSize + moved, gesture.state == .ended)
      if gesture.state == .ended { self.resizing = nil }
    default:
      resizing = nil
    }
  }

  /// The fill handle's middle, in the scroll view, or nil when it isn't on screen.
  fileprivate func fillHandleCenter() -> CGPoint? {
    guard canEdit, let sheet = document?.activeSheet else { return nil }
    let metrics = canvas.metrics
    let block = metrics.rect(sheet.selectionExpandedForMerges(canvas.range))
    let n = canvas.range.normalized
    let frozenX = n.maxCol < metrics.frozenColumns
    let frozenY = n.maxRow < metrics.frozenRows
    return CGPoint(
      x: GridMetrics.rowHeaderWidth + block.maxX + (frozenX ? contentOffset.x : 0),
      y: GridMetrics.columnHeaderHeight + block.maxY + (frozenY ? contentOffset.y : 0))
  }

  @objc private func didDragFill(_ gesture: UIPanGestureRecognizer) {
    let n = canvas.range.normalized
    switch gesture.state {
    case .began, .changed:
      let point = gesture.location(in: self)
      guard let over = address(at: point) else { return }
      // Down or across, whichever the finger went further past the selection.
      let down = over.row - n.maxRow
      let across = over.col - n.maxCol
      var end: CellAddress?
      if down > 0, down >= across {
        end = CellAddress(row: over.row, col: n.maxCol)
      } else if across > 0 {
        end = CellAddress(row: n.maxRow, col: over.col)
      }
      if end != fillEnd {
        fillEnd = end
        canvas.fillPreview = end.map {
          CellRange(start: CellAddress(row: n.minRow, col: n.minCol), end: $0)
        }
        canvas.setNeedsDisplay()
      }
      autoscroll(toward: point)
    case .ended:
      if let end = fillEnd { onFill?(canvas.range, end) }
      fallthrough
    default:
      fillEnd = nil
      canvas.fillPreview = nil
      canvas.setNeedsDisplay()
    }
  }

  /// Dragging a range near an edge scrolls on toward it.
  private func autoscroll(toward point: CGPoint) {
    let local = CGPoint(x: point.x - contentOffset.x, y: point.y - contentOffset.y)
    let margin: CGFloat = 40
    var offset = contentOffset
    if local.x > bounds.width - margin { offset.x += 20 }
    if local.y > bounds.height - margin { offset.y += 20 }
    if local.x < GridMetrics.rowHeaderWidth + margin { offset.x -= 20 }
    if local.y < GridMetrics.columnHeaderHeight + margin { offset.y -= 20 }
    offset.x = min(max(0, offset.x), max(0, contentSize.width - bounds.width))
    offset.y = min(max(0, offset.y), max(0, contentSize.height - bounds.height))
    if offset != contentOffset { contentOffset = offset }
  }

  @objc private func didDoubleTap(_ gesture: UITapGestureRecognizer) {
    guard let address = address(at: gesture.location(in: self)) else { return }
    onSelect?(address)
    onEdit?()
  }

  /// Zooms about the point between the fingers.
  @objc private func didPinch(_ gesture: UIPinchGestureRecognizer) {
    switch gesture.state {
    case .began:
      pinchStartZoom = zoom
    case .changed, .ended:
      let newZoom = min(
        max(pinchStartZoom * gesture.scale, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
      guard abs(newZoom - zoom) > 0.001 else { return }
      let anchor = gesture.location(in: self)
      let local = CGPoint(
        x: anchor.x - contentOffset.x - GridMetrics.rowHeaderWidth,
        y: anchor.y - contentOffset.y - GridMetrics.columnHeaderHeight)
      let ratio = newZoom / zoom
      zoom = newZoom
      relayout()
      let maxOffset = CGPoint(
        x: max(0, contentSize.width - bounds.width), y: max(0, contentSize.height - bounds.height))
      contentOffset = CGPoint(
        x: min(max(0, (contentOffset.x + local.x) * ratio - local.x), maxOffset.x),
        y: min(max(0, (contentOffset.y + local.y) * ratio - local.y), maxOffset.y))
    default:
      break
    }
  }
}

/// Draws the cells, headers and selection for the part of the grid on screen, in up to four
/// panes: the frozen corner, frozen rows, frozen columns and the part that scrolls.
final class GridCanvasView: UIView {
  weak var document: WorkbookDocument?
  var metrics = GridMetrics()
  var selection = CellAddress.origin
  var range = CellRange(start: .origin, end: .origin)
  /// The other ranges Select Blank Cells picked.
  var otherRanges: [CellRange] = []
  /// Drawn with the fill handle: the selection and the cells a fill drag reaches.
  var showsFillHandle = true
  var fillPreview: CellRange?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = true
    contentMode = .redraw
    isUserInteractionEnabled = false
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  /// One pane: which rows and columns it shows, how far they are scrolled, and where it sits.
  private struct Pane {
    var rows: ClosedRange<Int>
    var cols: ClosedRange<Int>
    var scroll: CGPoint
    var clip: CGRect
  }

  override func draw(_ rect: CGRect) {
    guard let document, let context = UIGraphicsGetCurrentContext() else { return }
    UIColor.systemBackground.setFill()
    context.fill(bounds)
    let panes = visiblePanes()
    for pane in panes {
      drawCells(of: document, in: pane, context: context)
      drawPageBreaks(document.activeSheet.fileExtras, in: pane, context: context)
    }
    drawFreezeLines(context: context)
    drawHeaders(context: context, panes: panes)
  }

  private var header: CGSize {
    CGSize(width: GridMetrics.rowHeaderWidth, height: GridMetrics.columnHeaderHeight)
  }

  /// The canvas sits at the scroll offset, so its origin is how far the grid has scrolled.
  private var scroll: CGPoint { frame.origin }

  private func visiblePanes() -> [Pane] {
    let width = bounds.width - header.width
    let height = bounds.height - header.height
    guard width > 0, height > 0, metrics.columnCount > 0, metrics.rowCount > 0 else { return [] }
    let fw = min(metrics.frozenWidth, width)
    let fh = min(metrics.frozenHeight, height)
    var colSpans: [(ClosedRange<Int>, CGFloat, CGFloat, CGFloat)] = []  // cols, scroll, x, width
    if metrics.frozenColumns > 0, fw > 0 {
      colSpans.append((0...(metrics.frozenColumns - 1), 0, header.width, fw))
    }
    let firstCol = max(metrics.frozenColumns, metrics.column(at: metrics.frozenWidth + scroll.x))
    let lastCol = metrics.column(at: scroll.x + width)
    if firstCol <= lastCol, width - fw > 0 {
      colSpans.append((firstCol...lastCol, scroll.x, header.width + fw, width - fw))
    }
    var rowSpans: [(ClosedRange<Int>, CGFloat, CGFloat, CGFloat)] = []
    if metrics.frozenRows > 0, fh > 0 {
      rowSpans.append((0...(metrics.frozenRows - 1), 0, header.height, fh))
    }
    let firstRow = max(metrics.frozenRows, metrics.row(at: metrics.frozenHeight + scroll.y))
    let lastRow = metrics.row(at: scroll.y + height)
    if firstRow <= lastRow, height - fh > 0 {
      rowSpans.append((firstRow...lastRow, scroll.y, header.height + fh, height - fh))
    }
    var panes: [Pane] = []
    for (rows, scrollY, y, h) in rowSpans {
      for (cols, scrollX, x, w) in colSpans {
        panes.append(
          Pane(
            rows: rows, cols: cols, scroll: CGPoint(x: scrollX, y: scrollY),
            clip: CGRect(x: x, y: y, width: w, height: h)))
      }
    }
    return panes
  }

  /// Manual page breaks, as the Mac draws them: a dashed line above the row or left of the
  /// column that starts a page.
  private func drawPageBreaks(_ extras: SheetFileExtras, in pane: Pane, context: CGContext) {
    guard !extras.rowBreaks.isEmpty || !extras.columnBreaks.isEmpty else { return }
    context.saveGState()
    context.clip(to: pane.clip)
    context.setLineWidth(max(1, metrics.zoom))
    context.setLineDash(phase: 0, lengths: [4 * metrics.zoom, 3 * metrics.zoom])
    UIColor.secondaryLabel.setStroke()
    for row in extras.rowBreaks where row > pane.rows.lowerBound && row <= pane.rows.upperBound + 1
    {
      let y =
        (metrics.rowStarts[min(row, metrics.rowCount)] + header.height - pane.scroll.y)
        .rounded() + 0.5
      context.move(to: CGPoint(x: pane.clip.minX, y: y))
      context.addLine(to: CGPoint(x: pane.clip.maxX, y: y))
    }
    for col in extras.columnBreaks
    where col > pane.cols.lowerBound && col <= pane.cols.upperBound + 1 {
      let x =
        (metrics.columnStarts[min(col, metrics.columnCount)] + header.width - pane.scroll.x)
        .rounded() + 0.5
      context.move(to: CGPoint(x: x, y: pane.clip.minY))
      context.addLine(to: CGPoint(x: x, y: pane.clip.maxY))
    }
    context.strokePath()
    context.restoreGState()
  }

  private func single(_ address: CellAddress) -> CellRange {
    CellRange(start: address, end: address)
  }

  private func drawCells(of document: WorkbookDocument, in pane: Pane, context: CGContext) {
    let sheet = document.activeSheet
    let zoom = metrics.zoom
    func onCanvas(_ r: CGRect) -> CGRect {
      r.offsetBy(dx: header.width - pane.scroll.x, dy: header.height - pane.scroll.y)
    }
    context.saveGState()
    context.clip(to: pane.clip)

    // Fills.
    for row in pane.rows {
      for col in pane.cols {
        let address = CellAddress(row: row, col: col)
        guard let fill = CellFormatRenderer.fillColor(for: document.paint(at: address).format)
        else { continue }
        fill.setFill()
        context.fill(onCanvas(metrics.rect(sheet.mergeContaining(address) ?? single(address))))
      }
    }

    // Gridlines, unless View > Gridlines is off for the sheet or the file hid them (X2).
    if !sheet.fileExtras.hidesGridlines {
      UIColor.separator.withAlphaComponent(0.35).setStroke()
      context.setLineWidth(1 / max(1, traitCollection.displayScale))
      for col in pane.cols.lowerBound...(pane.cols.upperBound + 1)
      where col < metrics.columnStarts.count {
        let x = metrics.columnStarts[col] + header.width - pane.scroll.x
        context.move(to: CGPoint(x: x, y: pane.clip.minY))
        context.addLine(to: CGPoint(x: x, y: pane.clip.maxY))
      }
      for row in pane.rows.lowerBound...(pane.rows.upperBound + 1)
      where row < metrics.rowStarts.count {
        let y = metrics.rowStarts[row] + header.height - pane.scroll.y
        context.move(to: CGPoint(x: pane.clip.minX, y: y))
        context.addLine(to: CGPoint(x: pane.clip.maxX, y: y))
      }
      context.strokePath()
    }

    // Text and borders.
    var borders: [(CellBorders, CGRect)] = []
    for row in pane.rows {
      for col in pane.cols {
        let address = CellAddress(row: row, col: col)
        if sheet.isCoveredByMerge(address) { continue }
        let cell = sheet.cell(at: address)
        let rect = onCanvas(metrics.rect(sheet.mergeContaining(address) ?? single(address)))
        guard rect.width > 1, rect.height > 1 else { continue }
        let paint = document.paint(at: address)
        if let format = paint.format, format.borders != .none {
          borders.append((format.borders, rect))
        }
        if let fraction = paint.dataBarFraction, let color = paint.dataBarColor {
          Self.drawDataBar(fraction: fraction, color: color, in: rect, zoom: zoom, context: context)
        }
        if let icon = paint.icon {
          Self.drawIcon(icon, in: rect, zoom: zoom, context: context)
        }
        guard cell.hasContent else { continue }
        if paint.dataBarFraction != nil, !paint.dataBarShowValue { continue }
        drawText(of: cell, at: address, in: rect, pane: pane, zoom: zoom, context: context)
      }
    }
    if !borders.isEmpty {
      CellFormatRenderer.drawBordersBatch(borders, scale: zoom)
    }

    // Sparklines in their cells.
    for group in sheet.fileExtras.sparklines {
      for line in group.sparklines
      where pane.rows.contains(line.location.row) && pane.cols.contains(line.location.col) {
        let rect = onCanvas(metrics.rect(row: line.location.row, col: line.location.col))
        guard rect.width >= 6, rect.height >= 6 else { continue }
        SparklineDrawing.draw(
          SparklineDrawing.Item(
            rect: rect, values: document.sparklineValues(line), kind: group.kind,
            colorHex: group.colorHex, negativeColorHex: group.negativeColorHex,
            showsMarkers: group.showsMarkers, showsHighLow: group.showsHighLow,
            showsNegative: group.showsNegative),
          scale: zoom)
      }
    }

    // Notes: a small yellow speech bubble at the cell's top right, as the Mac draws it.
    for comment in sheet.fileExtras.comments
    where pane.rows.contains(comment.address.row) && pane.cols.contains(comment.address.col) {
      let cell = onCanvas(
        metrics.rect(sheet.mergeContaining(comment.address) ?? single(comment.address)))
      let width = 8 * zoom
      let height = 6.5 * zoom
      let inset = 1.5 * zoom
      guard cell.width > width * 2, cell.height > height + inset * 2 else { continue }
      let tail = 2 * zoom
      let body = CGRect(
        x: cell.maxX - inset - width, y: cell.minY + inset, width: width, height: height - tail)
      let bubble = UIBezierPath(roundedRect: body, cornerRadius: 2 * zoom)
      bubble.move(to: CGPoint(x: body.minX + 2 * zoom, y: body.maxY - 0.5))
      bubble.addLine(to: CGPoint(x: body.minX + 2 * zoom, y: body.maxY + tail))
      bubble.addLine(to: CGPoint(x: body.minX + 5 * zoom, y: body.maxY - 0.5))
      bubble.close()
      UIColor.systemYellow.setFill()
      bubble.fill()
      UIColor.systemOrange.withAlphaComponent(0.8).setStroke()
      bubble.lineWidth = 0.5
      bubble.stroke()
    }

    // Filter buttons in the header row: a funnel, filled amber while the column filters.
    if let filter = document.filter, pane.rows.contains(filter.headerRow) {
      for col in pane.cols where filter.isColumnActive(col) {
        let cell = onCanvas(metrics.rect(row: filter.headerRow, col: col))
        Self.drawFilterButton(
          in: cell, active: filter.isFiltering(column: col), zoom: zoom)
      }
    }

    // The other selected ranges: washed and outlined, as the Mac draws them.
    for other in otherRanges {
      let n = other.normalized
      guard n.maxRow >= pane.rows.lowerBound, n.minRow <= pane.rows.upperBound,
        n.maxCol >= pane.cols.lowerBound, n.minCol <= pane.cols.upperBound
      else { continue }
      let block = onCanvas(metrics.rect(other))
      UIColor(SparkColors.amber).withAlphaComponent(0.14).setFill()
      context.fill(block)
      UIColor(SparkColors.amber).withAlphaComponent(0.7).setStroke()
      context.setLineWidth(1)
      context.stroke(block.insetBy(dx: 0.5, dy: 0.5))
    }
    // Selection: a wash over the range, its outline, and the active cell's outline.
    let isRange = range.start != range.end
    if isRange {
      let block = onCanvas(metrics.rect(sheet.selectionExpandedForMerges(range)))
      UIColor(SparkColors.amber).withAlphaComponent(0.14).setFill()
      context.fill(block)
      UIColor(SparkColors.amber).setStroke()
      context.setLineWidth(2)
      context.stroke(block.insetBy(dx: 1, dy: 1))
    }
    let selected = onCanvas(metrics.rect(sheet.mergeContaining(selection) ?? single(selection)))
    if isRange {
      UIColor.systemBackground.setFill()
      context.fill(selected.insetBy(dx: 2, dy: 2))
      UIColor(SparkColors.amber).withAlphaComponent(0.6).setStroke()
      context.setLineWidth(1)
      context.stroke(selected.insetBy(dx: 1.5, dy: 1.5))
      // The active cell's text, drawn again over its cleared background.
      let cell = sheet.cell(at: selection)
      if cell.hasContent, pane.rows.contains(selection.row), pane.cols.contains(selection.col) {
        drawText(of: cell, at: selection, in: selected, pane: pane, zoom: zoom, context: context)
      }
    } else {
      UIColor(SparkColors.amber).setStroke()
      context.setLineWidth(2)
      context.stroke(selected.insetBy(dx: 1, dy: 1))
    }
    // A fill drag's reach, dashed, and the handle at the selection's corner.
    if let fillPreview {
      let reach = onCanvas(metrics.rect(fillPreview))
      UIColor(SparkColors.amber).setStroke()
      context.setLineWidth(1.5)
      context.setLineDash(phase: 0, lengths: [5, 3])
      context.stroke(reach.insetBy(dx: 1, dy: 1))
      context.setLineDash(phase: 0, lengths: [])
    }
    if showsFillHandle {
      let block = onCanvas(metrics.rect(sheet.selectionExpandedForMerges(range)))
      let dot = CGRect(x: block.maxX - 5, y: block.maxY - 5, width: 10, height: 10)
      UIColor.systemBackground.setFill()
      context.fillEllipse(in: dot.insetBy(dx: -1.5, dy: -1.5))
      UIColor(SparkColors.amber).setFill()
      context.fillEllipse(in: dot)
    }
    context.restoreGState()
  }

  /// A cell's text, aligned as on the Mac. Text on the left that doesn't fit runs on over the
  /// empty cells to its right, as other spreadsheet apps show it.
  private func drawText(
    of cell: Cell, at address: CellAddress, in rect: CGRect, pane: Pane, zoom: CGFloat,
    context: CGContext
  ) {
    guard let document else { return }
    let sheet = document.activeSheet
    let shownText = document.displayText(at: address)
    // General alignment puts numbers on the right and errors in the middle, as Quick Look and
    // other spreadsheet apps do.
    let value = document.value(at: address)
    let isNumber = value.asNumber != nil && !(cell.isText ?? false)
    var format = CellFormatRenderer.resolvingGeneralAlignment(
      document.paint(at: address).format ?? cell.format ?? CellFormat(), for: value,
      keptAsText: cell.isText ?? false)
    if value.isError {
      format.textColor = CellFormatRenderer.codableColor(from: .systemRed)
    } else if SparkTheme.readableTextOnFills, format.textColor == nil,
      let fill = format.fillColor
    {
      // Text with no color of its own follows the theme, white in dark mode; on a fill it takes
      // a color it can be read on, as Quick Look does.
      format.textColor = CodableColor.contrastingText(on: fill)
    }
    format.fontSize = (format.fontSize ?? CellFormatRenderer.defaultFontSize) * zoom
    var rect = rect
    if document.paint(at: address).icon != nil {
      // Room for the icon on the left, as on the Mac.
      let iconWidth = min(12 * zoom, rect.height - 4 * zoom) + 5 * zoom
      rect.origin.x += iconWidth
      rect.size.width -= iconWidth
    }
    // A General number is rounded to fit its column, as the Mac and other apps draw it.
    let text = CellFormatRenderer.fittedGeneralNumber(
      shownText, value: value, format: format, textWidth: rect.width)
    var clip = rect
    if !isNumber, !value.isError,
      format.horizontalAlign == .general || format.horizontalAlign == .left,
      format.textDisplay != .wrap, sheet.mergeContaining(address) == nil
    {
      let needed = CellFormatRenderer.overflowWidth(for: text, format: format) + 8
      var col = address.col + 1
      while clip.width < needed, col <= pane.cols.upperBound,
        sheet.cell(at: CellAddress(row: address.row, col: col)).hasContent == false,
        !sheet.isCoveredByMerge(CellAddress(row: address.row, col: col))
      {
        clip.size.width += metrics.columnStarts[col + 1] - metrics.columnStarts[col]
        col += 1
      }
    }
    context.saveGState()
    context.clip(to: clip)
    CellFormatRenderer.drawText(text, in: clip.width > rect.width ? clip : rect, format: format)
    context.restoreGState()
  }

  static func drawFilterButton(in cell: CGRect, active: Bool, zoom: CGFloat) {
    let size = min(16 * zoom, cell.height - 4)
    guard size > 6 else { return }
    let box = CGRect(
      x: cell.maxX - size - 4 * zoom, y: cell.midY - size / 2, width: size, height: size)
    let background = UIBezierPath(roundedRect: box, cornerRadius: 3 * zoom)
    (active ? UIColor(SparkColors.amber) : UIColor.secondarySystemBackground).setFill()
    background.fill()
    UIColor.separator.setStroke()
    background.lineWidth = 0.5
    background.stroke()
    let config = UIImage.SymbolConfiguration(pointSize: size * 0.6, weight: .semibold)
    let symbol = UIImage(
      systemName: active ? "line.3.horizontal.decrease" : "chevron.down", withConfiguration: config)?
      .withTintColor(active ? .white : .secondaryLabel, renderingMode: .alwaysOriginal)
    if let symbol {
      let s = symbol.size
      symbol.draw(
        in: CGRect(
          x: box.midX - s.width / 2, y: box.midY - s.height / 2, width: s.width, height: s.height))
    }
  }

  /// A data bar from the cell's left edge, as on the Mac.
  static func drawDataBar(
    fraction: Double, color: CodableColor, in rect: CGRect, zoom: CGFloat, context: CGContext
  ) {
    let pad = 2 * zoom
    let height = max(4 * zoom, rect.height - pad * 2)
    let width = max(0, rect.width - pad * 2) * CGFloat(min(1, max(0, fraction)))
    guard width > 0.5 else { return }
    let bar = CGRect(x: rect.minX + pad, y: rect.midY - height / 2, width: width, height: height)
    UIColor(red: color.red, green: color.green, blue: color.blue, alpha: 0.72).setFill()
    UIBezierPath(roundedRect: bar, cornerRadius: 2 * zoom).fill()
  }

  /// An icon set's glyph at the cell's left, as on the Mac (y grows down here too).
  static func drawIcon(_ glyph: IconSetGlyph, in rect: CGRect, zoom: CGFloat, context: CGContext) {
    let size = min(12 * zoom, rect.height - 4 * zoom)
    guard size > 4 else { return }
    let box = CGRect(x: rect.minX + 3 * zoom, y: rect.midY - size / 2, width: size, height: size)
    let color: UIColor
    switch glyph {
    case .greenCircle, .greenArrow, .greenCheck: color = .systemGreen
    case .yellowCircle, .yellowArrow, .yellowDash: color = .systemYellow
    case .redCircle, .redArrow, .redX: color = .systemRed
    }
    let path = UIBezierPath()
    switch glyph {
    case .greenCircle, .yellowCircle, .redCircle:
      color.setFill()
      UIBezierPath(ovalIn: box.insetBy(dx: 1, dy: 1)).fill()
      return
    case .greenArrow:
      path.move(to: CGPoint(x: box.midX, y: box.minY))
      path.addLine(to: CGPoint(x: box.minX + 1, y: box.maxY - size * 0.35))
      path.addLine(to: CGPoint(x: box.maxX - 1, y: box.maxY - size * 0.35))
      path.close()
      color.setFill()
      path.fill()
      return
    case .redArrow:
      path.move(to: CGPoint(x: box.midX, y: box.maxY))
      path.addLine(to: CGPoint(x: box.minX + 1, y: box.minY + size * 0.35))
      path.addLine(to: CGPoint(x: box.maxX - 1, y: box.minY + size * 0.35))
      path.close()
      color.setFill()
      path.fill()
      return
    case .yellowArrow:
      path.move(to: CGPoint(x: box.minX, y: box.midY))
      path.addLine(to: CGPoint(x: box.maxX, y: box.midY))
      path.addLine(to: CGPoint(x: box.maxX - size * 0.25, y: box.midY - size * 0.25))
      path.move(to: CGPoint(x: box.maxX, y: box.midY))
      path.addLine(to: CGPoint(x: box.maxX - size * 0.25, y: box.midY + size * 0.25))
    case .greenCheck:
      path.move(to: CGPoint(x: box.minX + size * 0.15, y: box.midY))
      path.addLine(to: CGPoint(x: box.midX - size * 0.05, y: box.maxY - size * 0.2))
      path.addLine(to: CGPoint(x: box.maxX - size * 0.1, y: box.minY + size * 0.15))
    case .yellowDash:
      path.move(to: CGPoint(x: box.minX + size * 0.15, y: box.midY))
      path.addLine(to: CGPoint(x: box.maxX - size * 0.15, y: box.midY))
    case .redX:
      path.move(to: CGPoint(x: box.minX + size * 0.2, y: box.minY + size * 0.2))
      path.addLine(to: CGPoint(x: box.maxX - size * 0.2, y: box.maxY - size * 0.2))
      path.move(to: CGPoint(x: box.maxX - size * 0.2, y: box.minY + size * 0.2))
      path.addLine(to: CGPoint(x: box.minX + size * 0.2, y: box.maxY - size * 0.2))
    }
    path.lineWidth = 1.6 * zoom
    path.lineCapStyle = .round
    color.setStroke()
    path.stroke()
  }

  /// The lines between the frozen panes and the rest.
  private func drawFreezeLines(context: CGContext) {
    UIColor.separator.setStroke()
    context.setLineWidth(1)
    if metrics.frozenColumns > 0 {
      let x = header.width + metrics.frozenWidth
      context.move(to: CGPoint(x: x, y: header.height))
      context.addLine(to: CGPoint(x: x, y: bounds.height))
    }
    if metrics.frozenRows > 0 {
      let y = header.height + metrics.frozenHeight
      context.move(to: CGPoint(x: header.width, y: y))
      context.addLine(to: CGPoint(x: bounds.width, y: y))
    }
    context.strokePath()
  }

  private var selectedColumns: ClosedRange<Int> {
    let n = range.normalized
    return n.minCol...n.maxCol
  }

  private var selectedRows: ClosedRange<Int> {
    let n = range.normalized
    return n.minRow...n.maxRow
  }

  /// The headers alone, for the cover drawn over the charts.
  func drawHeadersOnly(context: CGContext) {
    drawHeaders(context: context, panes: visiblePanes())
  }

  /// Two short amber bars across the edge where columns (vertical) or rows are hidden, as the
  /// Mac marks them; a tap there shows them again.
  private func drawHiddenMark(context: CGContext, at point: CGPoint, vertical: Bool) {
    context.saveGState()
    UIColor(SparkColors.amber).setFill()
    let long: CGFloat = 12
    let thick: CGFloat = 2
    let gap: CGFloat = 2
    let rects =
      vertical
      ? [
        CGRect(x: point.x - gap - thick, y: point.y - long / 2, width: thick, height: long),
        CGRect(x: point.x + gap, y: point.y - long / 2, width: thick, height: long),
      ]
      : [
        CGRect(x: point.x - long / 2, y: point.y - gap - thick, width: long, height: thick),
        CGRect(x: point.x - long / 2, y: point.y + gap, width: long, height: thick),
      ]
    for rect in rects { context.fill(rect) }
    context.restoreGState()
  }

  static let outlineButtonSide: CGFloat = 16

  /// A group's +/− box at the start of a header cell, centered across it.
  static func outlineButtonRect(x: CGFloat, y: CGFloat, height: CGFloat) -> CGRect {
    let side = min(outlineButtonSide - 4, max(height - 4, 6))
    return CGRect(x: x + 3, y: y + (height - side) / 2, width: side, height: side)
  }

  private func drawOutlineButton(context: CGContext, in rect: CGRect, collapsed: Bool) {
    context.saveGState()
    UIColor.systemBackground.setFill()
    context.fill(rect)
    UIColor.secondaryLabel.setStroke()
    context.setLineWidth(1)
    context.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
    let inset = rect.width * 0.25
    context.move(to: CGPoint(x: rect.minX + inset, y: rect.midY))
    context.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.midY))
    if collapsed {
      context.move(to: CGPoint(x: rect.midX, y: rect.minY + inset))
      context.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - inset))
    }
    context.strokePath()
    context.restoreGState()
  }

  private func drawHeaders(context: CGContext, panes: [Pane]) {
    let chrome = UIColor.secondarySystemBackground
    let line = UIColor.separator
    let sheet = document?.activeSheet
    let font = UIFont.systemFont(ofSize: 12, weight: .medium)
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    func attributes(selected: Bool) -> [NSAttributedString.Key: Any] {
      [
        .font: font, .paragraphStyle: paragraph,
        .foregroundColor: selected ? UIColor(SparkColors.amber) : UIColor.secondaryLabel,
      ]
    }

    chrome.setFill()
    context.fill(CGRect(x: 0, y: 0, width: bounds.width, height: header.height))
    context.fill(CGRect(x: 0, y: 0, width: header.width, height: bounds.height))

    // Group buttons: +/− at the start of the header just past each group (Nov 25).
    let rowButtons = document?.outlineButtons(.rows) ?? [:]
    let columnButtons = document?.outlineButtons(.columns) ?? [:]
    // Each pane's columns along the top, and each pane's rows down the side, once each.
    var columnsDone = Set<Int>()
    var rowsDone = Set<Int>()
    for pane in panes {
      context.saveGState()
      context.clip(
        to: CGRect(x: pane.clip.minX, y: 0, width: pane.clip.width, height: header.height))
      for col in pane.cols where !columnsDone.contains(col) {
        let x = metrics.columnStarts[col] + header.width - pane.scroll.x
        let width = metrics.columnStarts[col + 1] - metrics.columnStarts[col]
        if width == 0, sheet?.isColumnHidden(col) == true,
          col == 0 || sheet?.isColumnHidden(col - 1) == false
        {
          drawHiddenMark(context: context, at: CGPoint(x: x, y: header.height / 2), vertical: true)
        }
        guard width > 0 else { continue }
        let label = A1Notation.columnLabel(for: col) as NSString
        var frame = CGRect(
          x: x, y: (header.height - font.lineHeight) / 2, width: width, height: font.lineHeight)
        if let group = columnButtons[col] {
          drawOutlineButton(
            context: context, in: Self.outlineButtonRect(x: x, y: 0, height: header.height),
            collapsed: document?.isCollapsed(group, .columns) == true)
          frame = frame.inset(
            by: UIEdgeInsets(top: 0, left: Self.outlineButtonSide, bottom: 0, right: 0))
        }
        label.draw(in: frame, withAttributes: attributes(selected: selectedColumns.contains(col)))
      }
      context.restoreGState()
      context.saveGState()
      context.clip(
        to: CGRect(x: 0, y: pane.clip.minY, width: header.width, height: pane.clip.height))
      for row in pane.rows where !rowsDone.contains(row) {
        let y = metrics.rowStarts[row] + header.height - pane.scroll.y
        let height = metrics.rowStarts[row + 1] - metrics.rowStarts[row]
        // Rows a filter leaves out aren't marked; the filter button says so.
        if height == 0, sheet?.isRowHidden(row) == true,
          row == 0 || sheet?.isRowHidden(row - 1) == false
        {
          drawHiddenMark(context: context, at: CGPoint(x: header.width / 2, y: y), vertical: false)
        }
        guard height > 0 else { continue }
        let label = "\(row + 1)" as NSString
        var frame = CGRect(
          x: 0, y: y + (height - font.lineHeight) / 2, width: header.width,
          height: font.lineHeight)
        if let group = rowButtons[row] {
          drawOutlineButton(
            context: context, in: Self.outlineButtonRect(x: 0, y: y, height: height),
            collapsed: document?.isCollapsed(group, .rows) == true)
          frame = frame.inset(
            by: UIEdgeInsets(top: 0, left: Self.outlineButtonSide, bottom: 0, right: 0))
        }
        label.draw(in: frame, withAttributes: attributes(selected: selectedRows.contains(row)))
      }
      context.restoreGState()
      columnsDone.formUnion(pane.cols)
      rowsDone.formUnion(pane.rows)
    }

    line.setStroke()
    context.setLineWidth(1 / max(1, traitCollection.displayScale))
    context.move(to: CGPoint(x: 0, y: header.height))
    context.addLine(to: CGPoint(x: bounds.width, y: header.height))
    context.move(to: CGPoint(x: header.width, y: 0))
    context.addLine(to: CGPoint(x: header.width, y: bounds.height))
    context.strokePath()
  }
}

extension GridScrollView: UIEditMenuInteractionDelegate {
  /// Cut, Copy, Paste and Clear for the selection, from a long press.
  func editMenuInteraction(
    _ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
    suggestedActions: [UIMenuElement]
  ) -> UIMenu? {
    func action(
      _ title: String, _ symbol: String, _ kind: GridMenuAction, destructive: Bool = false
    )
      -> UIAction
    {
      UIAction(
        title: title.localized, image: UIImage(systemName: symbol),
        attributes: destructive ? .destructive : []
      ) { [weak self] _ in self?.onMenu?(kind) }
    }
    var items: [UIMenuElement] = []
    if canEdit { items.append(action("Cut", "scissors", .cut)) }
    items.append(action("Copy", "doc.on.doc", .copy))
    guard canEdit else { return UIMenu(children: items) }
    items.append(action("Paste", "doc.on.clipboard", .paste))
    // Paste Special needs cells copied in Spark Grid (here or on a Mac); Values also takes text.
    let board = UIPasteboard.general
    let hasCells = board.contains(pasteboardTypes: [CopiedCells.cellsType])
    if hasCells || board.hasStrings {
      var special: [UIMenuElement] = [action("Paste Values", "textformat.123", .pasteValues)]
      if hasCells {
        special.append(action("Paste Formulas", "function", .pasteFormulas))
        special.append(action("Paste Formats", "paintbrush", .pasteFormats))
        special.append(action("Paste Transposed", "arrow.left.arrow.right", .pasteTransposed))
      }
      items.append(
        UIMenu(
          title: "Paste Special", image: UIImage(systemName: "doc.on.clipboard.fill"),
          children: special))
    }
    items.append(
      UIMenu(
        title: "Fill", image: UIImage(systemName: "arrow.down.to.line"),
        children: [
          action("Fill Down", "arrow.down", .fillDown),
          action("Fill Right", "arrow.right", .fillRight),
        ]))
    items.append(action("Clear", "eraser", .clear, destructive: true))
    // A whole row or column selected: insert and delete it, as the Mac's header menu does.
    let n = canvas.range.normalized
    let rows = n.maxRow - n.minRow + 1
    let cols = n.maxCol - n.minCol + 1
    var structure: [UIMenuElement] = []
    if !canvas.otherRanges.isEmpty {
      // Select Blank Cells: the rows that hold them, as the Mac's Delete Rows removes.
      let count = BlankCells.rowRuns([canvas.range] + canvas.otherRanges).reduce(0) {
        $0 + $1.count
      }
      structure.append(
        action(
          count == 1 ? String(localized: "Delete Row") : String(localized: "Delete \(count) Rows"),
          "minus", .deleteRows,
          destructive: true))
    } else if headerSelection == .rows, n.minCol == 0 {
      structure.append(
        action(
          rows == 1
            ? String(localized: "Insert Row Above")
            : String(localized: "Insert \(rows) Rows Above"), "plus", .insertRows))
      structure.append(
        action(
          rows == 1 ? String(localized: "Delete Row") : String(localized: "Delete \(rows) Rows"),
          "minus", .deleteRows, destructive: true)
      )
    } else if headerSelection == .columns, n.minRow == 0 {
      structure.append(
        action(
          cols == 1
            ? String(localized: "Insert Column Left")
            : String(localized: "Insert \(cols) Columns Left"), "plus", .insertColumns))
      structure.append(
        action(
          cols == 1
            ? String(localized: "Delete Column") : String(localized: "Delete \(cols) Columns"),
          "minus", .deleteColumns,
          destructive: true))
    } else {
      structure.append(action("Insert Row Above", "plus", .insertRows))
      structure.append(action("Insert Column Left", "plus", .insertColumns))
    }
    // Hide and Unhide, as the Mac's Format menu has them.
    var visibility: [UIMenuElement] = []
    if headerSelection != .columns {
      visibility.append(action(rows == 1 ? "Hide Row" : "Hide Rows", "eye.slash", .hideRows))
    }
    if headerSelection != .rows {
      visibility.append(
        action(cols == 1 ? "Hide Column" : "Hide Columns", "eye.slash", .hideColumns))
    }
    if document?.canUnhide(.rows, around: canvas.range) == true {
      visibility.append(action("Unhide Rows", "eye", .unhideRows))
    }
    if document?.canUnhide(.columns, around: canvas.range) == true {
      visibility.append(action("Unhide Columns", "eye", .unhideColumns))
    }
    structure.append(UIMenu(options: .displayInline, children: visibility))
    items.append(
      UIMenu(title: "Rows & Columns", image: UIImage(systemName: "tablecells"), children: structure)
    )
    let hasNote = document?.note(at: canvas.selection) != nil
    items.append(action(hasNote ? "Edit Note…" : "Add Note…", "note.text", .note))
    if document?.filter == nil {
      items.append(action("Filter", "line.3.horizontal.decrease.circle", .createFilter))
    } else {
      items.append(action("Remove Filter", "line.3.horizontal.decrease.circle", .removeFilter))
    }
    items.append(
      UIMenu(
        title: "Sort", image: UIImage(systemName: "arrow.up.arrow.down"),
        children: [
          action("Sort A to Z", "arrow.up", .sortAscending),
          action("Sort Z to A", "arrow.down", .sortDescending),
        ]))
    return UIMenu(children: items)
  }
}

extension GridScrollView {
  /// The resize drag starts only on a line in the headers, and only where the sheet can change.
  override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
    if gesture === fillGesture {
      // Only from the dot, within a finger's reach.
      guard let pan = gesture as? UIPanGestureRecognizer, let handle = fillHandleCenter()
      else { return false }
      let start = pan.location(in: self) - pan.translation(in: self)
      return hypot(start.x - handle.x, start.y - handle.y) <= 24
    }
    guard gesture === resizeGesture else { return super.gestureRecognizerShouldBegin(gesture) }
    // Where the finger went down: by the time a drag is recognized it has moved on.
    guard let pan = gesture as? UIPanGestureRecognizer else { return false }
    let start = pan.location(in: self) - pan.translation(in: self)
    guard canEdit, let edge = edge(at: start) else { return false }
    let metrics = canvas.metrics
    let starts = edge.isColumn ? metrics.columnStarts : metrics.rowStarts
    // Kept for the drag: by its first event the finger is already past the edge's reach.
    resizing = (
      edge.isColumn, edge.index, (starts[edge.index + 1] - starts[edge.index]) / metrics.zoom,
      edge.isColumn ? start.x : start.y
    )
    return true
  }
}

extension CGPoint {
  fileprivate static func - (point: CGPoint, offset: CGPoint) -> CGPoint {
    CGPoint(x: point.x - offset.x, y: point.y - offset.y)
  }
}

/// The column letters and row numbers again, over the charts layer, so a chart scrolled toward
/// the top or left goes under them. It takes no touches.
final class HeaderCoverView: UIView {
  weak var canvas: GridCanvasView?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    backgroundColor = .clear
    isUserInteractionEnabled = false
    contentMode = .redraw
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override func draw(_ rect: CGRect) {
    guard let canvas, let context = UIGraphicsGetCurrentContext() else { return }
    canvas.drawHeadersOnly(context: context)
  }
}
