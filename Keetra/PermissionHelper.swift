import AppKit
import SwiftUI

/// The panel on System Settings that helps the person add Keetra to the Screen Recording list: with a
/// tile to drag there, or with words where the list takes no drops. One shows at a time; it closes
/// itself on the grant or after 5 minutes, and its back button closes it too.
@MainActor
final class PermissionHelper {
  private static let settingsBundleID = "com.apple.systempreferences"
  private static var current: PermissionHelper?
  /// From macOS 27.3 on, the lists in Privacy & Security ignore a dropped app.
  fileprivate static let listTakesDrops = if #available(macOS 27.3, *) { false } else { true }
  /// Brings a window to the front, because Keetra can have none open and macOS can turn its activation
  /// down.
  static var showKeetraWindow: () -> Void = {}

  static func show() {
    current?.close()
    current = PermissionHelper()
  }

  static func dismiss() { current?.close() }

  /// In the window's lower trailing corner, beside its sidebar, and always inside `visible`. All
  /// rectangles in AppKit's bottom-left screen coordinates.
  nonisolated static func panelFrame(
    over window: CGRect, within visible: CGRect, height: CGFloat
  ) -> CGRect {
    let margin = 8.0
    // Its width on macOS 27. Reading the real one would need the Accessibility permission.
    let sidebar = 240.0
    let size = CGSize(width: min(530, window.width - sidebar - 2 * margin), height: height)
    return CGRect(
      x: min(max(window.maxX - margin - size.width, visible.minX), visible.maxX - size.width),
      y: min(max(window.minY + margin, visible.minY), visible.maxY - size.height),
      width: size.width, height: size.height)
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
  private let content = NSHostingView(rootView: HelperContent { current?.returnToKeetra() })
  private var tasks: [Task<Void, Never>] = []

  private init() {
    // `follow` sets the panel's size.
    content.sizingOptions = []
    panel.contentView = content
    panel.hidesOnDeactivate = false
    panel.allowsToolTipsWhenApplicationIsInactive = true
    // Above the HUD, which can sit in the same spot and would take the press meant for the tile.
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false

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
          if Permission.screenRecording.isGranted { return returnToKeetra() }
        }
        close()
      },
    ]
  }

  private func follow() {
    guard
      NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.settingsBundleID,
      let window = Self.settingsWindow(),
      let frame = Self.screenFrame(for: window, among: NSScreen.screens.map(\.frame)),
      let screen = NSScreen.screens.first(where: { $0.frame == frame })
    else {
      if panel.isVisible {
        content.rootView.isShown = false
        panel.orderOut(nil)
      }
      return
    }
    panel.setFrame(
      Self.panelFrame(
        over: window, within: screen.visibleFrame, height: Self.listTakesDrops ? 110 : 68),
      display: false)
    if !panel.isVisible {
      content.rootView.isShown = true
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

  private func returnToKeetra() {
    // The cooperative activate() is refused while System Settings is frontmost (tried on macOS 27.2, as
    // was NSRunningApplication.activate). macOS turns this deprecated call down too while Keetra hasn't
    // been in front since it started.
    NSApp.activate(ignoringOtherApps: true)
    Self.showKeetraWindow()
    close()
  }

  private func close() {
    for task in tasks { task.cancel() }
    panel.orderOut(nil)
    Self.current = nil
  }
}

private struct HelperContent: View {
  let back: () -> Void
  /// SwiftUI goes on animating in a window that is ordered out, which took 6% of a core.
  var isShown = false
  @State private var isDragging = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(alignment: .bottom, spacing: 12) {
      Button("Back to Keetra", systemImage: "chevron.left", action: back)
        .buttonStyle(IconButtonStyle())
        .background(Color.surface, in: .circle)
        .overlay { Circle().strokeBorder(Color.outline) }
        .help("Back to Keetra")
        .frame(height: DragSource.tileHeight)
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          arrow
          instruction.font(.bodySmall).foregroundStyle(Color.onSurfaceMuted)
        }
        // Two lines, which the text needs while dragging. The tile must not move under the pointer.
        .frame(height: PermissionHelper.listTakesDrops ? 34 : DragSource.tileHeight)
        if PermissionHelper.listTakesDrops { tile }
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .background(Color.surfaceCard, in: .rect(cornerRadius: Radius.large))
    .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(Color.outlineStrong) }
  }

  private var instruction: Text {
    // The page has a second list, for system audio only.
    let name = Text("Keetra").foregroundStyle(Color.onSurface)
    guard PermissionHelper.listTakesDrops else {
      return Text("Click + under the top list, then choose \(name) in your Applications folder")
    }
    return isDragging
      ? Text("Now drop it on the top list, then confirm with Touch ID or your password.")
      : Text("Drag \(name) into the top list")
  }

  @ViewBuilder private var arrow: some View {
    let arrow = Image(systemName: "arrowshape.up.fill")
      .font(.system(size: 20))
      .foregroundStyle(Color.accent)
      .accessibilityHidden(true)
    if !isShown || isDragging || reduceMotion {
      arrow
    } else {
      arrow.phaseAnimator([2, -2]) { arrow, offset in
        arrow.offset(y: offset)
      } animation: { _ in
        .easeInOut(duration: 0.7)
      }
    }
  }

  private var tile: some View {
    HStack(spacing: 8) {
      Image(nsImage: DragSource.icon)
        .resizable()
        .frame(width: DragSource.iconFrame.width, height: DragSource.iconFrame.height)
      Text("Keetra").font(.titleText).foregroundStyle(Color.onSurface)
      Spacer(minLength: 0)
      Image(systemName: "line.3.horizontal").foregroundStyle(Color.onSurfaceMuted)
    }
    .padding(.horizontal, DragSource.iconFrame.minX)
    .frame(height: DragSource.tileHeight)
    .background(Color.surface, in: .rect(cornerRadius: Radius.medium))
    .overlay {
      RoundedRectangle(cornerRadius: Radius.medium)
        .strokeBorder(Color.onSurfaceMuted, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    }
    .opacity(isDragging ? 0.5 : 1)
    .accessibilityHidden(true)
    .overlay { DragSource(isDragging: $isDragging) }
  }
}

/// Lies over the tile and drags the app bundle's file URL: what System Settings' lists take from + too.
/// On macOS 15, SwiftUI's own drag can't be limited to a copy, or to other apps.
private struct DragSource: NSViewRepresentable {
  static let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
  static let tileHeight = 44.0
  static let iconFrame = CGRect(x: 6, y: 6, width: 32, height: 32)

  @Binding var isDragging: Bool

  func makeNSView(context: Context) -> DragSourceView { DragSourceView() }

  func updateNSView(_ view: DragSourceView, context: Context) {
    view.onDragChange = { isDragging = $0 }
  }
}

private final class DragSourceView: NSView, NSDraggingSource {
  var onDragChange: (Bool) -> Void = { _ in }

  init() {
    super.init(frame: .zero)
    toolTip = "Drag Keetra into System Settings"
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("Drag Keetra into System Settings")
  }

  required init?(coder: NSCoder) { fatalError("not used from a nib") }

  // One press starts the drag although Keetra isn't the active app.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {}

  override func mouseDragged(with event: NSEvent) {
    let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
    item.setDraggingFrame(DragSource.iconFrame, contents: DragSource.icon)
    beginDraggingSession(with: [item], event: event, source: self)
    onDragChange(true)
  }

  // Copy only: a stray drop in Finder must never move the app bundle. Nothing inside Keetra: its own
  // window would add the whole app to the open capture.
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation { context == .outsideApplication ? .copy : [] }

  // Also after a drop the list took: nothing tells Keetra when the person cancels macOS's Touch ID or
  // password prompt, and the tile has to be dragged again then.
  func draggingSession(
    _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
  ) { onDragChange(false) }
}
