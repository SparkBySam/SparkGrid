import SparkGridCore
import UIKit

/// Pictures on iPad (Nov 25), as the Mac's Insert › Picture: the same `SheetImage`, saved in the
/// file as other apps keep pictures.
extension WorkbookDocument {
  /// Adds a picture at `cell`, four columns wide and as tall as its shape. One Undo step.
  func insertPicture(_ data: Data, at cell: CellAddress, undoManager: UndoManager?) {
    guard refusal([], structural: true, permission: .formatCells) == nil,
      let image = UIImage(data: data), image.size.width > 1, image.size.height > 1
    else { return }
    // Saved as PNG or JPEG, which every app reads; photos often come as HEIC.
    let choices = [
      image.jpegData(compressionQuality: 0.85).map { ($0, "image/jpeg") },
      image.pngData().map { ($0, "image/png") },
    ].compactMap { $0 }
    guard let (stored, type) = choices.min(by: { $0.0.count < $1.0.count }) else { return }
    let width = Workbook.defaultColumnWidth * 4
    let height = max(Workbook.defaultRowHeight, width * image.size.height / image.size.width)
    var copy = workbook
    copy.activeSheet.images.append(
      SheetImage(
        anchorRow: cell.row, anchorCol: cell.col, widthEMU: SheetImage.emu(fromPoints: width),
        heightEMU: SheetImage.emu(fromPoints: height), imageData: stored, contentType: type))
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Insert Picture"))
  }

  /// Moves a picture so its top left is at `cell` plus an offset in points.
  func movePicture(
    _ id: UUID, to cell: CellAddress, offset: CGPoint, undoManager: UndoManager?
  ) {
    guard let index = activeSheet.images.firstIndex(where: { $0.id == id }),
      refusal([], structural: true, permission: .formatCells) == nil
    else { return }
    var copy = workbook
    copy.activeSheet.images[index].anchorRow = cell.row
    copy.activeSheet.images[index].anchorCol = cell.col
    copy.activeSheet.images[index].colOffsetEMU = SheetImage.emu(fromPoints: max(0, offset.x))
    copy.activeSheet.images[index].rowOffsetEMU = SheetImage.emu(fromPoints: max(0, offset.y))
    guard copy.activeSheet.images[index] != activeSheet.images[index] else { return }
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Move Picture"))
  }

  /// Makes a picture bigger or smaller by `factor`, keeping its shape.
  func resizePicture(_ id: UUID, by factor: CGFloat, undoManager: UndoManager?) {
    guard let index = activeSheet.images.firstIndex(where: { $0.id == id }) else { return }
    var copy = workbook
    let picture = copy.activeSheet.images[index]
    copy.activeSheet.images[index].widthEMU = max(
      SheetImage.emu(fromPoints: 24), Int(CGFloat(picture.widthEMU) * factor))
    copy.activeSheet.images[index].heightEMU = max(
      SheetImage.emu(fromPoints: 24), Int(CGFloat(picture.heightEMU) * factor))
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Resize Picture"))
  }

  func deletePicture(_ id: UUID, undoManager: UndoManager?) {
    guard refusal([], structural: true, permission: .formatCells) == nil else { return }
    var copy = workbook
    copy.activeSheet.images.removeAll { $0.id == id }
    replaceKeepingCells(with: copy, undoManager: undoManager)
    undoManager?.setActionName(String(localized: "Delete Picture"))
  }
}
