import SparkGridCore
import UIKit

/// Pictures on the sheet (Nov 25): drawn where the file anchors them, over the cells and under
/// the headers, like charts. Drag one to move it; press and hold for Bigger, Smaller and Delete.
/// They were saved and kept before, but not shown on iPad.
final class PicturesLayer: UIView {
  private var views: [UUID: UIImageView] = [:]
  private var images: [UUID: Data] = [:]
  /// A picture dragged to `point` (in this layer), or let go there.
  var onMove: ((UUID, CGPoint, Bool) -> Void)?
  var menu: ((UUID) -> UIMenu?)?
  /// Where each picture's top left is drawn, for a drag to start from.
  private var dragStart: [UUID: CGPoint] = [:]

  override init(frame: CGRect) {
    super.init(frame: frame)
    clipsToBounds = true
    backgroundColor = .clear
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    for view in views.values where !view.isHidden && view.frame.contains(point) { return view }
    return nil
  }

  func update(_ pictures: [SheetImage], frame: (SheetImage) -> CGRect, canEdit: Bool) {
    let live = Set(pictures.map(\.id))
    for id in views.keys where !live.contains(id) {
      views[id]?.removeFromSuperview()
      views[id] = nil
      images[id] = nil
    }
    for picture in pictures {
      let view: UIImageView
      if let existing = views[picture.id] {
        view = existing
      } else {
        view = UIImageView()
        view.contentMode = .scaleToFill
        view.isUserInteractionEnabled = true
        view.accessibilityLabel = "Picture"
        addSubview(view)
        views[picture.id] = view
        let pan = UIPanGestureRecognizer(target: self, action: #selector(didPan(_:)))
        view.addGestureRecognizer(pan)
        view.addInteraction(UIContextMenuInteraction(delegate: self))
      }
      if images[picture.id] != picture.imageData {
        images[picture.id] = picture.imageData
        view.image = UIImage(data: picture.imageData)
      }
      view.gestureRecognizers?.forEach { $0.isEnabled = canEdit }
      let rect = frame(picture)
      view.isHidden = !rect.intersects(bounds)
      if view.frame != rect { view.frame = rect }
    }
  }

  private func id(of view: UIView?) -> UUID? {
    views.first { $0.value === view }?.key
  }

  @objc private func didPan(_ gesture: UIPanGestureRecognizer) {
    guard let view = gesture.view, let id = id(of: view) else { return }
    switch gesture.state {
    case .began:
      dragStart[id] = view.frame.origin
    case .changed, .ended:
      guard let start = dragStart[id] else { return }
      let moved = gesture.translation(in: self)
      let point = CGPoint(x: start.x + moved.x, y: start.y + moved.y)
      view.frame.origin = point
      onMove?(id, point, gesture.state == .ended)
      if gesture.state == .ended { dragStart[id] = nil }
    default:
      dragStart[id] = nil
    }
  }
}

extension PicturesLayer: UIContextMenuInteractionDelegate {
  func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
  ) -> UIContextMenuConfiguration? {
    guard let id = id(of: interaction.view), let menu = menu?(id) else { return nil }
    return UIContextMenuConfiguration(actionProvider: { _ in menu })
  }
}
