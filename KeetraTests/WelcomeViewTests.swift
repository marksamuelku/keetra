import Foundation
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
}
