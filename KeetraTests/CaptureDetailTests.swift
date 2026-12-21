import AppKit
import SwiftUI
import Testing

@testable import Keetra

struct CaptureDetailTests {
  @Test func aScreenshotKeepsItsRowWhenTextArrivesAboveIt() {
    let text = Entry(time: 1, content: .transcript(text: "Hello."))
    let one = Entry(time: 2, content: .screenshot(path: "screenshots/one.png"))
    let two = Entry(time: 3, content: .screenshot(path: "screenshots/two.png"))

    let before = TimelineItem.items(of: [one, two]).map(\.id)
    let after = TimelineItem.items(of: [text, one, two]).map(\.id)

    #expect(Array(after.dropFirst()) == before)
    #expect(Set(after).count == 3)
  }

  /// Taking the focus selects all of the text, sometimes late, so one click proves little.
  @MainActor
  @Test func clickingALineAlwaysPutsTheCaretAtItsEnd() async throws {
    let store = CaptureStore(
      root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
    _ = try store.saveTranscript(
      [Entry(time: 1, content: .transcript(text: "Hello."))], to: store.create(startedAt: .now))
    let model = CaptureModel(
      store: store, speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: SystemMicrophone(), firstAudioLimit: .seconds(1))
    await model.load()
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
      rootView: CaptureDetail(model: model, capture: try #require(model.captures.first)))
    window.orderBack(nil)
    defer { window.close() }

    for _ in 0..<30 {
      while model.transcriptEdit == nil {
        for y in stride(from: 20, to: 280, by: 8) where model.transcriptEdit == nil {
          try click(NSPoint(x: 200, y: y), in: window)
        }
        try await Task.sleep(for: .milliseconds(5))
      }
      while !(window.firstResponder is NSTextView) { try await Task.sleep(for: .milliseconds(5)) }
      try await Task.sleep(for: .milliseconds(50))

      let editor = try #require(window.firstResponder as? NSTextView)
      #expect(editor.selectedRange() == NSRange(location: 6, length: 0))
      model.cancelTranscriptEdit()
      while window.firstResponder is NSTextView { try await Task.sleep(for: .milliseconds(5)) }
    }
  }

  /// Sent to the window itself, so the person's pointer doesn't move.
  @MainActor
  private func click(_ point: NSPoint, in window: NSWindow) throws {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      window.sendEvent(
        try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    }
  }
}
