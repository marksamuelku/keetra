import AppKit
import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct ScreenshotViewerTests {
  @Test(arguments: [
    // Past the edges.
    (
      CGSize(width: 900, height: -900), CGSize(width: 1500, height: 900),
      CGSize(width: 250, height: -100)
    ),
    // Within them.
    (
      CGSize(width: -40, height: 30), CGSize(width: 1500, height: 900),
      CGSize(width: -40, height: 30)
    ),
    // The height fits, so only the width moves.
    (
      CGSize(width: 100, height: 100), CGSize(width: 1500, height: 300),
      CGSize(width: 100, height: 0)
    ),
  ])
  func panStopsAtThePicturesEdges(pan: CGSize, picture: CGSize, expected: CGSize) {
    let area = CGSize(width: 1000, height: 700)
    #expect(ScreenshotViewer.clampedPan(pan, picture: picture, area: area) == expected)
  }

  @Test(arguments: [(3, "Screenshot 2 of 3"), (0, "Screenshot 2")])
  func titleLeavesOutACountThatIsNotKnownYet(count: Int, title: String) {
    #expect(ScreenshotViewer.title(index: 1, count: count) == title)
  }

  /// The model has no such capture for a moment, while Stop saves it.
  @Test func opensWhileTheCaptureIsBeingSaved() async throws {
    let model = CaptureModel(
      store: CaptureStore(root: .temporaryDirectory.appending(path: UUID().uuidString)),
      speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: SystemMicrophone(), firstAudioLimit: .seconds(1))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView = NSHostingView(
      rootView: ScreenshotViewer(model: model, opening: .init(capture: "Saving", index: 0)) {})
    window.orderBack(nil)

    // Reading past the end of the empty list would end the test run here.
    try await Task.sleep(for: .milliseconds(200))
    #expect(model.capture("Saving") == nil)
  }
}
