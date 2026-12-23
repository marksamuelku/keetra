import AppKit
import SwiftUI

/// What the HUD's two windows share.
@MainActor
@Observable
final class HUDState {
  let model: CaptureModel
  fileprivate(set) var edge: HUDPosition.Edge
  fileprivate(set) var isHovered = false
  /// Whether the pointer is on the messages beside the capsule.
  fileprivate(set) var isMessageHovered = false
  fileprivate(set) var isDragging = false
  @ObservationIgnored var openMainWindow: () -> Void = {}
  /// How long the HUD offers to copy a finished transcript once the pointer isn't on it.
  let offerTime: Duration

  init(model: CaptureModel, edge: HUDPosition.Edge, offerTime: Duration) {
    self.model = model
    self.edge = edge
    self.offerTime = offerTime
  }

  var isOpen: Bool {
    isHovered || isDragging || model.problem != nil || model.feedback != nil
      || model.hudStatus != nil
  }

  var isOfferEnding: Bool {
    model.isStoppedCaptureDone && !isHovered && !isMessageHovered && !isDragging
  }

  func showMainWindow() {
    NSApp.activate()
    // It can be closed, or not open yet while the Welcome window of a first launch is.
    openMainWindow()
    let window = NSApp.windows.first(where: \.isMainKeetraWindow)
    // Or Settings keeps the keyboard, and comes back in front when Keetra becomes active.
    window?.makeKeyAndOrderFront(nil)
    // macOS can turn activation down. Ordering the window front still puts the notice in view.
    window?.orderFrontRegardless()
  }
}

/// A non-activating panel that can't become key, so its buttons work without taking the focus from the
/// app in front. It shows on every Space, full-screen apps included.
class HUDWindow: NSPanel {
  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isFloatingPanel = true
    level = .statusBar
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    // A panel hides when its app is inactive, and Keetra is inactive while the person works.
    hidesOnDeactivate = false
    canHide = false
    allowsToolTipsWhenApplicationIsInactive = true
    isOpaque = false
    // Clicks go through where the window is fully transparent.
    backgroundColor = .clear
  }

  fileprivate func show(_ view: some View) {
    let content = NSHostingView(rootView: view)
    // The panel sets both frames, from the sizes the views report.
    content.sizingOptions = []
    contentView = content
  }
}

/// The line at the edge of the screen, which opens into the capsule. The transcript text and a problem
/// are in a window of their own, because near a corner they don't line up with the capsule.
final class HUDPanel: HUDWindow {
  private static let positionKey = "hud.position"

  let state: HUDState
  private let beside = HUDWindow()
  private let defaults: UserDefaults
  /// In screen coordinates, like `NSEvent.mouseLocation`.
  private let pointer: () -> CGPoint
  private var position: HUDPosition
  private var size = CGSize.zero
  private var besideSize = CGSize.zero
  /// The display's room without the menu bar and the Dock.
  private var area = CGRect.zero
  /// Where the pointer and the panel were when the button went down.
  private var press: (pointer: CGPoint, origin: CGPoint)?

  init(
    model: CaptureModel, hotkeys: GlobalHotkeys, defaults: UserDefaults = .standard,
    offerTime: Duration = .seconds(10), pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }
  ) {
    self.defaults = defaults
    self.pointer = pointer
    position =
      defaults.data(forKey: Self.positionKey).flatMap {
        try? JSONDecoder().decode(HUDPosition.self, from: $0)
      } ?? HUDPosition()
    state = HUDState(model: model, edge: position.edge, offerTime: offerTime)
    super.init()
    title = "Keetra HUD"
    beside.title = "Keetra HUD message"
    show(
      HUD(state: state) { [weak self] in
        self?.size = $0
        self?.place()
      } hide: { [weak self] in
        self?.alphaValue = $0 ? 0 : 1
        self?.beside.alphaValue = $0 ? 0 : 1
        // The pointer can have left while macOS's region selection covered the screen.
        self?.updateHover()
      }
      .environment(hotkeys))
    beside.show(
      HUDMessages(state: state) { [weak self] in
        self?.besideSize = $0
        self?.placeBeside()
        self?.updateHover()
      })
    for window in [self, beside] {
      // `activeAlways`, because Keetra is inactive while the person works.
      window.contentView?.addTrackingArea(
        NSTrackingArea(
          rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
          owner: self))
    }
    moveToActiveDisplay()
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.moveToActiveDisplay() }
    }
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.moveToActiveDisplay() }
    }
  }

  /// To its place on the display that holds the pointer.
  func moveToActiveDisplay() {
    let pointer = pointer()
    guard !state.isDragging,
      let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
        ?? NSScreen.main
    else { return }
    area = screen.visibleFrame
    place()
  }

  override func mouseEntered(with event: NSEvent) { updateHover() }
  override func mouseExited(with event: NSEvent) { updateHover() }

  /// Moves the panel with the pointer once the button is down, and leaves clicks to the buttons.
  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown:
      press = (pointer(), frame.origin)
      updateHover()
      super.sendEvent(event)
    case .leftMouseDragged:
      guard let press else { return }
      let pointer = pointer()
      let move = CGVector(dx: pointer.x - press.pointer.x, dy: pointer.y - press.pointer.y)
      if !state.isDragging {
        // A hand moves a little during a click.
        guard hypot(move.dx, move.dy) >= 4 else { return }
        releaseOutside(event)
        state.isDragging = true
      }
      setFrameOrigin(CGPoint(x: press.origin.x + move.dx, y: press.origin.y + move.dy))
    case .leftMouseUp:
      press = nil
      if state.isDragging { drop() } else { super.sendEvent(event) }
    default: super.sendEvent(event)
    }
  }

  /// Lets go of the button that the drag began on without pressing it.
  private func releaseOutside(_ event: NSEvent) {
    let release = NSEvent.mouseEvent(
      with: .leftMouseUp, location: CGPoint(x: -10_000, y: -10_000), modifierFlags: [],
      timestamp: event.timestamp, windowNumber: windowNumber, context: nil,
      eventNumber: event.eventNumber, clickCount: 1, pressure: 0)
    if let release { super.sendEvent(release) }
  }

  private func drop() {
    let pointer = pointer()
    let center = CGPoint(x: frame.midX, y: frame.midY)
    state.isDragging = false
    // Also finds the display it was dropped on.
    moveToActiveDisplay()
    position = HUDPosition(pointer: pointer, center: center, in: area)
    defaults.set(try? JSONEncoder().encode(position), forKey: Self.positionKey)
    state.edge = position.edge
    place()
  }

  private func place() {
    if state.isDragging {
      setContentSize(size)
      return
    }
    setFrame(position.frame(for: size, in: area), display: true)
    // The line has none. The system draws it outside the window, where it takes no clicks.
    hasShadow = state.isOpen
    invalidateShadow()
    placeBeside()
    updateHover()
  }

  private func placeBeside() {
    // The window follows the capsule only after a drag, and `HUDMessages` is empty during one.
    guard isVisible, besideSize.height > 0 else {
      beside.orderOut(nil)
      return
    }
    beside.setFrame(
      position.frame(for: besideSize, beside: frame, in: area), display: true)
    beside.invalidateShadow()
    beside.orderFrontRegardless()
  }

  /// Reads the pointer, because the panel also moves and changes its size under one that is still.
  private func updateHover() {
    // Not `contains`: at the top of the screen, the pointer is on the panel's upper border.
    let isHovered = NSMouseInRect(pointer(), frame, false)
    if isHovered != state.isHovered { state.isHovered = isHovered }
    let isMessageHovered = beside.isVisible && NSMouseInRect(pointer(), beside.frame, false)
    if isMessageHovered != state.isMessageHovered { state.isMessageHovered = isMessageHovered }
  }
}
