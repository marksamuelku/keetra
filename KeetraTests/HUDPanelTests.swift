import AppKit
import Testing

@testable import Keetra

/// Drives a real panel with mouse events of its own. Nothing of it can be seen.
@MainActor
final class HUDPanelTests {
  private let model: CaptureModel
  private let panel: HUDPanel
  private let mouse: Mouse
  private let microphone = ChoosingMicrophone()
  private let suite = UUID().uuidString
  private let area: CGRect

  private final class Mouse { var location = CGPoint.zero }

  init() async throws {
    area = try #require(NSScreen.screens.first).visibleFrame
    let store = CaptureStore(
      root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
    model = CaptureModel(
      store: store, speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: microphone, firstAudioLimit: .milliseconds(50))
    await model.load()
    let mouse = Mouse()
    mouse.location = CGPoint(x: area.midX, y: area.midY)
    self.mouse = mouse
    let defaults = try #require(UserDefaults(suiteName: suite))
    panel = HUDPanel(
      model: model, hotkeys: GlobalHotkeys(defaults: defaults), defaults: defaults,
      offerTime: .milliseconds(300)
    ) {
      mouse.location
    }
    // SwiftUI's buttons take no clicks in a window that isn't on screen.
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    try await wait { panel.frame.height == 19 }
  }

  isolated deinit {
    panel.orderOut(nil)
    UserDefaults.standard.removePersistentDomain(forName: suite)
  }

  @Test func theLineOpensUnderThePointerAndClosesBehindIt() async throws {
    #expect(panel.frame.size == CGSize(width: 66, height: 19))
    #expect(panel.frame.midX == area.midX.rounded() && panel.frame.minY == area.minY)

    try await hover()
    #expect(panel.state.isOpen && panel.frame.height == 38)
    #expect(panel.frame.minY == area.minY)

    mouse.location = CGPoint(x: area.midX, y: area.midY)
    panel.mouseExited(with: try event(.mouseMoved))
    try await wait { panel.frame.height == 19 }
    #expect(!panel.state.isOpen)
  }

  @Test func theHUDClosesBehindAPointerThatLeavesSlowly() async throws {
    try await hover()

    mouse.location.y = panel.frame.maxY + 0.5
    panel.mouseExited(with: try event(.mouseMoved))

    #expect(!panel.state.isOpen)
  }

  @Test func aClickPressesTheButtonAndDoesNotMoveTheHUD() async throws {
    try await hover()
    let frame = panel.frame

    try click(at: recordButton, movingBy: CGVector(dx: 2, dy: 1))

    // The refused microphone shows that Record was pressed.
    try await wait { model.problem == .permissionRefused(.microphone) }
    model.dismissProblem()
    try await Task.sleep(for: .milliseconds(200))
    #expect(panel.frame == frame)
  }

  @Test func aDragFromAButtonMovesTheHUDAndPressesNothing() async throws {
    try await hover()

    try click(at: recordButton, movingBy: CGVector(dx: area.width / 2, dy: area.height / 4))
    try await wait { panel.frame.height > panel.frame.width }
    // Long enough for a press to show.
    try await Task.sleep(for: .milliseconds(200))

    #expect(model.problem == nil && model.phase == .idle)
    #expect(panel.state.edge == .right)
    #expect(panel.frame.maxX == area.maxX)

    // The next launch.
    let defaults = try #require(UserDefaults(suiteName: suite))
    let next = HUDPanel(
      model: model, hotkeys: GlobalHotkeys(defaults: defaults), defaults: defaults)
    #expect(next.state.edge == .right)
  }

  @Test func aProblemOpensTheHUDUntilItIsDismissed() async throws {
    model.showTakenHotkeys(byTheMac: [], byAnotherApp: [Hotkey.record.defaultKeys])
    try await wait { panel.frame.height == 38 }

    model.dismissProblem()
    try await wait { panel.frame.height == 19 }
  }

  @Test func whatHappenedOpensTheHUDForAMoment() async throws {
    model.feedback = CaptureModel.Feedback(kind: .starred)
    try await wait { panel.frame.height == 38 }

    try await wait { panel.frame.height == 19 }
    #expect(model.feedback == nil)
  }

  @Test func theHUDOffersTheTranscriptUntilThePointerHasLeftIt() async throws {
    microphone.isAllowed = true
    let recording = Task { await model.record() }
    // Not only once it records.
    try await wait { model.phase == .starting && panel.state.isOpen || model.isRecording }
    try await wait { model.isRecording }
    try await hover()
    await model.stop()
    await recording.value

    #expect(model.isStoppedCaptureDone)
    try await Task.sleep(for: .milliseconds(600))
    #expect(model.stoppedCapture != nil)

    mouse.location = CGPoint(x: area.midX, y: area.midY)
    panel.mouseExited(with: try event(.mouseMoved))
    try await wait { panel.frame.height == 19 }
    #expect(model.stoppedCapture == nil)
  }

  private var recordButton: CGPoint {
    CGPoint(x: panel.frame.minX + 19, y: panel.frame.midY)
  }

  private func hover() async throws {
    mouse.location = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
    panel.mouseEntered(with: try event(.mouseMoved))
    try await wait { panel.frame.height == 38 }
  }

  private func click(at point: CGPoint, movingBy move: CGVector) throws {
    mouse.location = point
    panel.sendEvent(try event(.leftMouseDown))
    for step in 1...10 {
      mouse.location = CGPoint(
        x: point.x + move.dx * CGFloat(step) / 10, y: point.y + move.dy * CGFloat(step) / 10)
      panel.sendEvent(try event(.leftMouseDragged))
    }
    panel.sendEvent(try event(.leftMouseUp))
  }

  private func event(_ type: NSEvent.EventType) throws -> NSEvent {
    try #require(
      NSEvent.mouseEvent(
        with: type, location: panel.convertPoint(fromScreen: mouse.location), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }

  /// SwiftUI updates its views in a later turn of the run loop, which takes long on a busy Mac.
  private func wait(until isDone: () -> Bool) async throws {
    let limit = ContinuousClock.now + .seconds(10)
    while !isDone(), .now < limit { try await Task.sleep(for: .milliseconds(10)) }
    try #require(isDone(), "\(panel.frame), \(panel.state.isOpen), \(model.phase)")
  }
}

/// Refuses until the test allows it.
private final class ChoosingMicrophone: Microphone, @unchecked Sendable {
  let inputName: String? = nil
  var isAllowed = false

  func requestAccess() async -> Bool { isAllowed }
  func start() async throws -> any Recording { try await FakeMicrophone().start() }
}
