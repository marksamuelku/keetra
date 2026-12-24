import AppKit
import SwiftUI

/// The capture row under the pointer. One for the whole list, because `onHover` says nothing when the
/// rows change under a still pointer, and then two of them stay hovered.
@MainActor @Observable
final class RowPointer {
  fileprivate(set) var row: Capture.ID?
  fileprivate(set) var isPressed = false
}

/// Goes behind the list, and follows the pointer over it.
struct RowPointerReader: NSViewRepresentable {
  let pointer: RowPointer
  /// All of the list's rows from the top. Nil for one that isn't a capture.
  let rows: [Capture.ID?]

  func makeNSView(context: Context) -> RowPointerView { RowPointerView(pointer: pointer) }

  func updateNSView(_ view: RowPointerView, context: Context) {
    view.rows = rows
    // In the next update, because the table gets these rows after this one.
    DispatchQueue.main.async { view.findRow() }
  }
}

final class RowPointerView: NSView {
  fileprivate(set) var rows: [Capture.ID?] = []
  let pointer: RowPointer
  /// In the window. Nil while the pointer is elsewhere.
  private var location: NSPoint?
  private weak var table: NSTableView?
  private var pressMonitor: Any?

  init(pointer: RowPointer) {
    self.pointer = pointer
    super.init(frame: .zero)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
        owner: self))
    // Any row's, because the table keeps its own frame when a row gets taller in a list that is shorter
    // than its pane.
    NotificationCenter.default.addObserver(
      self, selector: #selector(viewMoved), name: NSView.frameDidChangeNotification, object: nil)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { nil }

  override func viewDidMoveToWindow() {
    if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
    pressMonitor = nil
    guard window != nil else { return }
    // The table takes the press itself, and a gesture on a row would keep it from selecting.
    pressMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    ) { [weak self] event in
      if let self, event.window === window { followPress(event) }
      return event
    }
  }

  override func mouseEntered(with event: NSEvent) { move(to: event.locationInWindow) }
  override func mouseMoved(with event: NSEvent) { move(to: event.locationInWindow) }
  override func mouseExited(with event: NSEvent) { move(to: nil) }

  private func move(to location: NSPoint?) {
    self.location = location
    findRow()
  }

  private func followPress(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown where pointer.row != nil:
      pointer.isPressed = true
      // Before macOS 27, the table takes the release before a monitor sees it. The run loop is back in
      // this mode only after that.
      RunLoop.main.perform(inModes: [.default]) { [pointer] in
        MainActor.assumeIsolated {
          if NSEvent.pressedMouseButtons & 1 == 0 { pointer.isPressed = false }
        }
      }
    // The row where the press ends is the one that opens.
    case .leftMouseDragged where pointer.isPressed: move(to: event.locationInWindow)
    case .leftMouseUp: pointer.isPressed = false
    default: break
    }
  }

  @objc private func viewMoved(_ notification: Notification) {
    if let row = notification.object as? NSTableRowView, row.superview === table { findRow() }
  }

  @objc fileprivate func findRow() {
    var row: Capture.ID?
    if let location, let table = table ?? findTable() {
      let index = table.row(at: table.convert(location, from: nil))
      if rows.indices.contains(index) { row = rows[index] }
    }
    // Setting the same row again would draw the fills anew at every step of a scroll.
    if pointer.row != row { pointer.row = row }
  }

  /// The list's own. SwiftUI adds it beside this view, and only after it.
  private func findTable() -> NSTableView? {
    var ancestor = superview
    while let view = ancestor, table == nil {
      table = view.firstTable
      ancestor = view.superview
    }
    if let clip = table?.enclosingScrollView?.contentView {
      NotificationCenter.default.addObserver(
        self, selector: #selector(findRow), name: NSView.boundsDidChangeNotification, object: clip)
    }
    return table
  }
}

extension NSView {
  fileprivate var firstTable: NSTableView? {
    self as? NSTableView ?? subviews.lazy.compactMap(\.firstTable).first
  }
}
