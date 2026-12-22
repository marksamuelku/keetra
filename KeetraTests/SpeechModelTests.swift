import FluidAudio
import Foundation
import Testing

@testable import Keetra

/// Stands in for Parakeet, which is a 483 MB download.
actor FakeRecognizer: SpeechRecognizer {
  struct Failure: Error {}

  nonisolated let isDownloaded: Bool
  private(set) var loads = 0
  private(set) var isLoaded = false
  private var failingLoads: Int
  private var failingPasses: Int
  private var holdsLiveText: Bool
  private var holdsPasses = false
  private var holdsLoad: Bool

  init(
    isDownloaded: Bool = true, holdsLoad: Bool = false, failingLoads: Int = 0,
    failingPasses: Int = 0,
    holdsLiveText: Bool = false
  ) {
    self.holdsLiveText = holdsLiveText
    self.holdsLoad = holdsLoad
    self.isDownloaded = isDownloaded
    self.failingLoads = failingLoads
    self.failingPasses = failingPasses
  }

  func load(progress: @escaping @Sendable (Double?) -> Void) async throws {
    loads += 1
    // Parakeet reports this for a model on disk too.
    progress(nil)
    await Task.yield()
    while holdsLoad { try await Task.sleep(for: .milliseconds(5)) }
    if failingLoads > 0 {
      failingLoads -= 1
      throw Failure()
    }
    isLoaded = true
  }

  func unload() { isLoaded = false }

  func transcribe(_ samples: [Float]) async throws -> [WordTiming] {
    while holdsPasses { try await Task.sleep(for: .milliseconds(5)) }
    if failingPasses > 0 {
      failingPasses -= 1
      throw Failure()
    }
    return [WordTiming(word: "Final.", startTime: 1, endTime: 2)]
  }

  func releaseLoad() { holdsLoad = false }
  func holdPasses() { holdsPasses = true }
  func releasePasses() { holdsPasses = false }
  func releaseLiveText() { holdsLiveText = false }

  func follow(_ audio: RecordedAudio, onUpdate: @escaping @MainActor ([WordTiming]) -> Void) async {
    while holdsLiveText { try? await Task.sleep(for: .milliseconds(5)) }
    await onUpdate([WordTiming(word: "live", startTime: 0, endTime: 1)])
  }
}

@MainActor
struct SpeechModelTests {
  @Test func unloadsWhenIdleAndLoadsAgain() async throws {
    let recognizer = FakeRecognizer()
    let model = SpeechModel(recognizer: recognizer, idleTime: .milliseconds(20))

    for load in 1...2 {
      #expect(try await model.use { await ($0 as? FakeRecognizer)?.isLoaded } == true)
      #expect(model.status == .ready)
      while await recognizer.isLoaded { try await Task.sleep(for: .milliseconds(5)) }
      #expect(model.status == .unloaded)
      #expect(await recognizer.loads == load)
    }
  }

  @Test func staysLoadedWhileItIsUsed() async throws {
    let recognizer = FakeRecognizer()
    let model = SpeechModel(recognizer: recognizer, idleTime: .milliseconds(1))

    try await model.use { _ in }
    try await model.use { _ in
      try await model.use { _ in }
      try await Task.sleep(for: .milliseconds(50))
      #expect(await recognizer.isLoaded)
    }
  }

  @Test func twoUsersShareOneLoad() async throws {
    let recognizer = FakeRecognizer()
    let model = SpeechModel(recognizer: recognizer, idleTime: .seconds(60))

    async let first: Void = model.use { _ in }
    async let second: Void = model.use { _ in }
    _ = try await (first, second)
    #expect(await recognizer.loads == 1)
  }

  @Test(arguments: [
    (isDownloaded: true, isPrepared: true, status: SpeechModel.Status.loading),
    (true, false, .preparing),
    (false, true, .preparing),
  ])
  func onlyAPreparedModelIsUsableWhileItLoads(
    isDownloaded: Bool, isPrepared: Bool, status: SpeechModel.Status
  ) async throws {
    let recognizer = FakeRecognizer(isDownloaded: isDownloaded, holdsLoad: true)
    let model = SpeechModel(
      recognizer: recognizer, idleTime: .seconds(60), isPrepared: isPrepared)
    #expect(model.status.isUsable == (isDownloaded && isPrepared))

    let use = Task { try await model.use { _ in } }
    while await recognizer.loads == 0 { await Task.yield() }
    try await Task.sleep(for: .milliseconds(50))
    #expect(model.status == status)

    await recognizer.releaseLoad()
    try await use.value
    #expect(model.status == .ready)
  }

  @Test func aFailedLoadCanBeRetried() async throws {
    let model = SpeechModel(
      recognizer: FakeRecognizer(isDownloaded: false, failingLoads: 1), idleTime: .seconds(60))

    await #expect(throws: SpeechModel.LoadFailure.self) { try await model.use { _ in } }
    #expect(model.status == .failed)
    try await model.use { _ in }
    #expect(model.status == .ready)
  }

  @Test func liveTextStartsWhenARetryLoadsTheModel() async throws {
    let model = SpeechModel(
      recognizer: FakeRecognizer(isDownloaded: false, failingLoads: 1), idleTime: .seconds(60))
    var words: [String] = []
    let following = Task {
      try await model.follow(RecordedAudio()) { words = $0.map(\.word) }
    }
    while model.status != .failed { await Task.yield() }

    try await model.use { _ in }
    try await following.value
    #expect(words == ["live"])
  }

  @Test func stoppingEndsLiveTextThatWaitsForARetry() async throws {
    let model = SpeechModel(
      recognizer: FakeRecognizer(isDownloaded: false, failingLoads: 1), idleTime: .seconds(60))
    let following = Task {
      try await model.follow(RecordedAudio()) { _ in }
    }
    while model.status != .failed { await Task.yield() }
    try await Task.sleep(for: .milliseconds(20))

    following.cancel()
    await #expect(throws: CancellationError.self) { try await following.value }
  }
}
