import AppKit
import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct QuitQuestionTests {
  /// Only Cancel has a key, so a key that does something cancels.
  @Test(arguments: ["\r", "\u{1B}"])
  func returnAndEscapeCancel(key: String) async throws {
    let model = CaptureModel(
      store: CaptureStore(root: .temporaryDirectory.appending(path: UUID().uuidString)),
      speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: SystemMicrophone(), firstAudioLimit: .seconds(1))
    let window = NSWindow(
      contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: QuitQuestion(model: model))
    // SwiftUI adds the shortcuts in a later update.
    try await Task.sleep(for: .milliseconds(200))

    #expect(window.performKeyEquivalent(with: try keyDown(key)))
  }
}
