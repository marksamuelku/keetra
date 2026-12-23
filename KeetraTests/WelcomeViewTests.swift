import AppKit
import SwiftUI
import Testing

@testable import Keetra

struct WelcomeViewTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))

  @Test func opensAtLaunchForANewPersonOnly() throws {
    #expect(WelcomeView.opensAtLaunch(isCompleted: false, store: store))
    #expect(!WelcomeView.opensAtLaunch(isCompleted: true, store: store))

    // What a launch that found no captures leaves.
    try FileManager.default.createDirectory(
      at: store.root.appending(path: ".copying"), withIntermediateDirectories: true)
    #expect(WelcomeView.opensAtLaunch(isCompleted: false, store: store))

    _ = try store.create(startedAt: .now)
    #expect(!WelcomeView.opensAtLaunch(isCompleted: false, store: store))
  }

  @Test func doesNotOpenOverCapturesThatCannotBeRead() throws {
    try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o300], ofItemAtPath: store.root.path)
    defer {
      try? FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: store.root.path)
    }

    #expect(!WelcomeView.opensAtLaunch(isCompleted: false, store: store))
  }

  @MainActor
  @Test func aRecordingStartedWithoutTheHotkeyCountsAsTried() async throws {
    let model = CaptureModel(
      store: store, speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: FakeMicrophone(), firstAudioLimit: .seconds(1))
    await model.load()
    let hotkeys = GlobalHotkeys()
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 720, height: 540), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
      rootView: WelcomeView(model: model, starts: 0).environment(hotkeys))
    window.orderBack(nil)
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(200))
    #expect(hotkeys.used.isEmpty)

    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    for _ in 0..<200 where hotkeys.used.isEmpty { try await Task.sleep(for: .milliseconds(10)) }

    #expect(hotkeys.used == [.record])
    await model.stop()
    await recording.value
  }
}
