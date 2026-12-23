import AppKit
import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct CaptureCommandsTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))

  @Test func onlyAListedCaptureThatIsNotDamagedCanBeRenamed() async throws {
    let model = try await modelWithCaptures(2)
    let (found, leftOut) = (model.captures[0], model.captures[1])
    var damaged = found
    damaged.damagedFiles = [.entries]
    #expect(model.canRename(found) && model.canRename(leftOut) && !model.canRename(damaged))

    await model.search.answer(to: try #require(found.name))

    #expect(model.canRename(found) && !model.canRename(leftOut))
  }

  /// The menu bar's Rename acts on the open capture, wherever its row is.
  @Test func renamingACaptureOutOfViewScrollsToItsNameField() async throws {
    let model = try await modelWithCaptures(60)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 312, height: 400), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView = NSHostingView(
      rootView: CaptureList(model: model).environment(GlobalHotkeys()))
    window.orderBack(nil)
    try await Task.sleep(for: .milliseconds(200))
    let oldest = try #require(model.captures.min { $0.startedAt < $1.startedAt })

    model.startRename(of: oldest)
    for _ in 0..<200 where !(window.firstResponder is NSTextView) {
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect((window.firstResponder as? NSTextView)?.string == oldest.name)
  }

  private func modelWithCaptures(_ count: Int) async throws -> CaptureModel {
    for number in 0..<count {
      let capture = try store.create(startedAt: .now.addingTimeInterval(-60 * Double(number)))
      _ = try store.rename(capture, to: "Capture\(number)")
    }
    let model = CaptureModel(
      store: store, speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: SystemMicrophone(), firstAudioLimit: .seconds(1))
    await model.load()
    return model
  }
}
