import AppKit
import SwiftUI

/// The panel beside System Settings that holds a tile the person drags into the Screen Recording
/// list, in place of finding Keetra with +. One shows at a time; it closes itself on the grant,
/// after 5 minutes, or on Close.
@MainActor
final class PermissionHelper {
  private static let settingsBundleID = "com.apple.systempreferences"
  private static var current: PermissionHelper?

  static func show() {
    current?.close()
    current = PermissionHelper()
  }

  static func dismiss() { current?.close() }

  /// 24 pt right of the window, else left, else centred over its lower edge; always inside
  /// `visible`. All rectangles in AppKit's bottom-left screen coordinates.
  nonisolated static func panelFrame(size: CGSize, beside window: CGRect, within visible: CGRect)
    -> CGRect
  {
    let gap = 24.0
    var origin =
      if window.maxX + gap + size.width <= visible.maxX {
        CGPoint(x: window.maxX + gap, y: window.midY - size.height / 2)
      } else if window.minX - gap - size.width >= visible.minX {
        CGPoint(x: window.minX - gap - size.width, y: window.midY - size.height / 2)
      } else {
        CGPoint(x: window.midX - size.width / 2, y: window.minY - size.height / 2)
      }
    origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
    origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
    return CGRect(origin: origin, size: size)
  }

  /// The screen holding most of the window, so a window dragged half off one still has a helper;
  /// nil when it is on none.
  nonisolated static func screenFrame(for window: CGRect, among screens: [CGRect]) -> CGRect? {
    let area = { (screen: CGRect) in
      let overlap = screen.intersection(window)
      return overlap.width * overlap.height
    }
    return screens.filter { area($0) > 0 }.max { area($0) < area($1) }
  }

  private let panel = NSPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: true)
  private let dim = NSWindow(
    contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
  private let cutout = CutoutView()
  private let title = NSTextField(labelWithString: "")
  private let subtitle = NSTextField(labelWithString: "")
  private let tile = DragTile()
  private var settingsFrame = CGRect.null
  private var tasks: [Task<Void, Never>] = []

  private init() {
    title.font = NSFont(name: "Geist-SemiBold", size: 14)
    title.textColor = NSColor(.onSurface)
    subtitle.font = NSFont(name: "Geist-Regular", size: 13)
    subtitle.textColor = NSColor(.onSurfaceMuted)
    let closeButton = NSHostingView(
      rootView: Button { [unowned self] in
        close()
      } label: {
        Image(systemName: "xmark")
          .accessibilityLabel("Close")
          .frame(width: 28, height: 28)
          .contentShape(.rect)
      }
      .buttonStyle(.borderless)
      .help("Close"))

    let text = NSStackView(views: [title, subtitle])
    text.orientation = .vertical
    text.alignment = .leading
    text.spacing = 4
    let header = NSStackView(views: [text])
    header.addView(closeButton, in: .trailing)
    header.alignment = .top
    let content = NSStackView(views: [header, tile])
    content.orientation = .vertical
    content.spacing = 16
    content.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
    NSLayoutConstraint.activate([
      content.widthAnchor.constraint(equalToConstant: 352),
      header.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -32),
      tile.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -32),
    ])
    let size = content.fittingSize

    let background = NSBox()
    background.boxType = .custom
    background.titlePosition = .noTitle
    background.fillColor = NSColor(.surfaceCard)
    background.borderColor = NSColor(.outline)
    background.borderWidth = 1
    background.cornerRadius = Radius.large
    background.contentViewMargins = .zero
    background.contentView = content
    panel.contentView = background
    panel.setContentSize(size)
    panel.hidesOnDeactivate = false
    // Above the HUD, which can sit in the same spot and would take the press meant for the tile.
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false

    dim.contentView = cutout
    dim.ignoresMouseEvents = true
    dim.level = .floating
    dim.isOpaque = false
    dim.backgroundColor = .clear
    dim.hasShadow = false

    show(dragging: false)
    tile.onDragStart = { [unowned self] in show(dragging: true) }
    // A drop the list took keeps the confirm copy up while macOS asks for Touch ID. Weak: the
    // drag session outlives the helper when the timeout closes it mid-drag.
    tile.onDragEnd = { [weak self] point, operation in
      guard let self else { return }
      tile.alphaValue = 1
      if !settingsFrame.contains(point) || operation.isEmpty { show(dragging: false) }
    }

    tasks = [
      Task {
        // Another app's window sends no move events, so its frame is polled. A sleep that ended
        // just before close() still returns normally, and a follow() then would show the closed
        // helper again, so cancellation is checked after it too.
        while (try? await Task.sleep(for: .seconds(0.15))) != nil, !Task.isCancelled { follow() }
      },
      Task {
        // A deadline, not a count of sleeps: under load each sleep ran long, and 300 of them kept
        // the helper up for over half an hour.
        let deadline = ContinuousClock.now + .seconds(300)
        while ContinuousClock.now < deadline {
          guard (try? await Task.sleep(for: .seconds(1))) != nil, !Task.isCancelled else { return }
          if Permission.screenRecording.isGranted {
            // The cooperative activate() is refused while System Settings is frontmost (tried on
            // macOS 27.2, as was NSRunningApplication.activate); only this deprecated call works.
            NSApp.activate(ignoringOtherApps: true)
            break
          }
        }
        close()
      },
    ]
  }

  private func show(dragging: Bool) {
    title.stringValue = dragging ? "Now drop it here" : "Drag Keetra into Settings"
    // The page has a second list below, for system audio only.
    subtitle.stringValue =
      dragging ? "Then confirm with Touch ID or your password." : "Drop it on the upper list."
    tile.alphaValue = dragging ? 0.5 : 1
  }

  private func follow() {
    guard
      NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.settingsBundleID,
      let window = Self.settingsWindow(),
      let frame = Self.screenFrame(for: window, among: NSScreen.screens.map(\.frame)),
      let screen = NSScreen.screens.first(where: { $0.frame == frame })
    else {
      panel.orderOut(nil)
      dim.orderOut(nil)
      return
    }
    settingsFrame = window
    dim.setFrame(screen.frame, display: false)
    cutout.cutout = window.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
    panel.setFrame(
      Self.panelFrame(size: panel.frame.size, beside: window, within: screen.visibleFrame),
      display: false)
    if !panel.isVisible {
      dim.orderFrontRegardless()
      panel.orderFrontRegardless()
    }
  }

  /// System Settings' largest normal window, in AppKit screen coordinates.
  private static func settingsWindow() -> CGRect? {
    guard
      let pid = NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID)
        .first?.processIdentifier,
      let primary = NSScreen.screens.first
    else { return nil }
    // Reading other windows' frames needs no permission. Reading their titles would.
    let windows =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    return windows.compactMap { window in
      guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
        window[kCGWindowLayer as String] as? Int == 0,
        let bounds = window[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: bounds),
        rect.width >= 320, rect.height >= 240
      else { return nil }
      // From CG's coordinates, whose origin is the primary screen's top left, to AppKit's.
      return CGRect(
        x: rect.minX, y: primary.frame.height - rect.maxY, width: rect.width, height: rect.height)
    }
    .max { $0.width * $0.height < $1.width * $1.height }
  }

  private func close() {
    for task in tasks { task.cancel() }
    panel.orderOut(nil)
    dim.orderOut(nil)
    Self.current = nil
  }
}

/// Dims the screen except a rounded hole over System Settings, so its list stays the focus. The
/// window ignores the mouse, so the drop lands on the list beneath.
private final class CutoutView: NSView {
  var cutout = CGRect.zero {
    didSet { if cutout != oldValue { needsDisplay = true } }
  }

  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(rect: bounds)
    path.append(NSBezierPath(roundedRect: cutout, xRadius: 12, yRadius: 12))
    path.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(0.4).setFill()
    path.fill()
  }
}

/// Keetra's icon and name, dragged as the app bundle's file URL: what System Settings' lists
/// take from + too.
private final class DragTile: NSStackView, NSDraggingSource {
  var onDragStart: () -> Void = {}
  var onDragEnd: (NSPoint, NSDragOperation) -> Void = { _, _ in }
  private let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))

  init() {
    super.init(frame: .zero)
    let name = NSTextField(labelWithString: "Keetra")
    name.font = NSFont(name: "Geist-SemiBold", size: 14)
    name.textColor = NSColor(.onSurface)
    let grip = NSImageView(
      image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: nil)!)
    grip.contentTintColor = NSColor(.onSurfaceMuted)
    icon.widthAnchor.constraint(equalToConstant: 40).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 40).isActive = true
    // The file icon is a 32 pt image, and an image view only scales down by default.
    icon.imageScaling = .scaleProportionallyUpOrDown
    addView(icon, in: .leading)
    addView(name, in: .leading)
    addView(grip, in: .trailing)
    spacing = 8
    edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
    // The stack view ignores top and bottom insets here, so the height keeps 8 pt around the icon.
    heightAnchor.constraint(equalToConstant: 56).isActive = true
    toolTip = "Drag Keetra into System Settings"
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("Drag Keetra into System Settings")
  }

  required init?(coder: NSCoder) { fatalError("not used from a nib") }

  override func draw(_ dirtyRect: NSRect) {
    let border = NSBezierPath(
      roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Radius.medium, yRadius: Radius.medium)
    NSColor(.surface).setFill()
    border.fill()
    border.setLineDash([4, 3], count: 2, phase: 0)
    NSColor(.onSurfaceMuted).setStroke()
    border.stroke()
  }

  // One press starts the drag although Keetra isn't the active app.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  // The icon and name would otherwise take the press.
  override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

  override func mouseDown(with event: NSEvent) {}

  override func mouseDragged(with event: NSEvent) {
    let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
    item.setDraggingFrame(icon.convert(icon.bounds, to: self), contents: icon.image)
    beginDraggingSession(with: [item], event: event, source: self)
    onDragStart()
  }

  // Copy only: a stray drop in Finder must never move the app bundle. Nothing inside Keetra: its own
  // window would add the whole app to the open capture.
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation { context == .outsideApplication ? .copy : [] }

  func draggingSession(
    _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
  ) { onDragEnd(screenPoint, operation) }
}
