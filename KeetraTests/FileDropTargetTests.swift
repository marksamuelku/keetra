import AppKit
import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct FileDropTargetTests {
  /// Finder offers no copy while Command is held.
  @Test func aFileIsAcceptedOnceCommandIsReleased() {
    var isTargeted = false
    let view = FileDropTarget.DropView(
      target: FileDropTarget(
        isEnabled: true, isTargeted: Binding(get: { isTargeted }, set: { isTargeted = $0 })
      ) { _ in })
    let drag = Drag()

    drag.draggingSourceOperationMask = .generic
    #expect(view.draggingEntered(drag) == [])
    #expect(!isTargeted)

    drag.draggingSourceOperationMask = .copy
    #expect(view.draggingUpdated(drag) == .copy)
    #expect(isTargeted)
  }
}

private final class Drag: NSObject, NSDraggingInfo {
  var draggingSourceOperationMask: NSDragOperation = []
  let draggingDestinationWindow: NSWindow? = nil
  let draggingLocation = NSPoint.zero
  let draggedImageLocation = NSPoint.zero
  let draggedImage: NSImage? = nil
  let draggingPasteboard = NSPasteboard(name: .drag)
  let draggingSource: Any? = nil
  let draggingSequenceNumber = 0
  var draggingFormation = NSDraggingFormation.default
  var animatesToDestination = false
  var numberOfValidItemsForDrop = 1
  let springLoadingHighlight = NSSpringLoadingHighlight.none
  func slideDraggedImage(to screenPoint: NSPoint) {}
  func resetSpringLoading() {}
  func enumerateDraggingItems(
    options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
    searchOptions: [NSPasteboard.ReadingOptionKey: Any],
    using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
  ) {}
}
