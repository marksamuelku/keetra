import AppKit
import SwiftUI

/// Takes files dropped anywhere on the window. SwiftUI's `dropDestination` loses them to a focused
/// text field, which types the file's path instead. This view lies above the field, accepts only
/// files, and lets clicks and text drags through.
struct FileDropTarget: NSViewRepresentable {
  let isEnabled: Bool
  @Binding var isTargeted: Bool
  let drop: ([URL]) -> Void

  func makeNSView(context: Context) -> DropView { DropView(target: self) }

  func updateNSView(_ view: DropView, context: Context) { view.target = self }

  final class DropView: NSView {
    var target: FileDropTarget

    init(target: FileDropTarget) {
      self.target = target
      super.init(frame: .zero)
      registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
      draggingUpdated(sender)
    }

    /// Without it, a file that enters with Command held stays refused once the key is released.
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
      let isAccepted = target.isEnabled && sender.draggingSourceOperationMask.contains(.copy)
      target.isTargeted = isAccepted
      return isAccepted ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { target.isTargeted = false }

    override func draggingEnded(_ sender: any NSDraggingInfo) { target.isTargeted = false }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
      let objects = sender.draggingPasteboard.readObjects(
        forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
      guard target.isEnabled, let files = objects as? [URL], !files.isEmpty else { return false }
      target.drop(files)
      return true
    }
  }
}
