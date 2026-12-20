import AVFoundation
import Testing

@testable import Keetra

struct CaptureStoreTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
  private let startedAt = Date(timeIntervalSince1970: 1_797_750_000)

  @Test func finishedCaptureSurvivesARestart() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    #expect(try await store.finish(capture))

    let listed = try #require(try await CaptureStore(root: store.root).captures().first)
    #expect(listed.id == capture.id)
    #expect(listed.startedAt == startedAt)
    #expect(abs(try #require(duration(of: listed)) - 2) < 0.1)
    #expect(try files(in: capture) == ["audio.m4a", "capture.json"])
    #expect(try AVAudioFile(forReading: capture.savedAudio).length > 90_000)
  }

  @Test func recoversACaptureInterruptedWhileSaving() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    try Data("cut short".utf8).write(to: capture.savedAudio)

    #expect(try await store.recoverInterrupted().isEmpty)
    let listed = try #require(try await store.captures().first)
    #expect(abs(try #require(duration(of: listed)) - 2) < 0.1)
    #expect(try files(in: capture) == ["audio.m4a", "capture.json"])
  }

  @Test func leavesACaptureThatIsStillRecording() async throws {
    let capture = try store.create(startedAt: startedAt)
    let writer = try recordTwoSeconds(into: capture)

    #expect(try await store.recoverInterrupted().isEmpty)
    #expect(try files(in: capture) == ["capture.json", "recording.caf"])
    writer.close()
  }

  @Test func doesNotFinishACaptureThatAnotherCopyHolds() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    let lock = try FileHandle.recordingLock(on: capture.workingAudio)

    await #expect(throws: POSIXError.self) { try await store.finish(capture) }
    #expect(try files(in: capture) == ["capture.json", "recording.caf"])
    withExtendedLifetime(lock) {}
  }

  @Test func twoCopiesCanRecoverAtOnce() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()

    async let first = store.recoverInterrupted()
    async let second = store.recoverInterrupted()
    let failures = try await first + second
    #expect(failures.isEmpty)
    #expect(try files(in: capture) == ["audio.m4a", "capture.json"])
  }

  @Test(arguments: ["", "not audio"])
  func keepsARecordingThatCannotBeRead(contents: String) async throws {
    let capture = try store.create(startedAt: startedAt)
    try Data(contents.utf8).write(to: capture.workingAudio)

    let failures = try await store.recoverInterrupted()
    #expect(failures.count == 1 && failures.first is CaptureStore.UnreadableRecording)
    #expect(try files(in: capture).contains("recording.caf"))
    #expect(try await store.captures().first?.audio == .unfinished)
  }

  @Test func keepsARecordingThatWasCutShort() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    let file = try FileHandle(forUpdating: capture.workingAudio)
    let half = try file.seekToEnd() / 2
    try file.truncate(atOffset: half)
    try file.close()

    let failures = try await store.recoverInterrupted()
    #expect(failures.count == 1 && failures.first is CaptureStore.UnreadableRecording)
    #expect(try files(in: capture) == ["capture.json", "recording.caf"])
  }

  @Test(arguments: ["1e19", "1e300", "-5"])
  func ignoresADurationThatCannotBeReal(duration: String) async throws {
    let capture = try store.create(startedAt: startedAt)
    try Data().write(to: capture.savedAudio)
    try Data(#"{"startedAt": "2026-12-20T10:00:00Z", "duration": \#(duration)}"#.utf8)
      .write(to: capture.folder.appending(path: "capture.json"))

    #expect(try await store.captures().first?.audio == .saved(duration: nil))
  }

  @Test func listsACaptureWhoseRecordingNeverStarted() async throws {
    let capture = try store.create(startedAt: startedAt)

    #expect(try await store.recoverInterrupted().isEmpty)
    #expect(try await store.captures().map(\.audio) == [.missing])
    #expect(try files(in: capture) == ["capture.json"])
  }

  @Test func removesACaptureWithoutAudio() async throws {
    let capture = try store.create(startedAt: startedAt)
    try AudioWriter(file: capture.workingAudio).close()

    #expect(try await !store.finish(capture))
    #expect(try await store.captures().isEmpty)
  }

  @Test func skipsFoldersThatAreNotCaptures() async throws {
    try FileManager.default.createDirectory(
      at: store.root.appending(path: "Other"), withIntermediateDirectories: true)
    let capture = try store.create(startedAt: startedAt)

    #expect(try await store.captures().map(\.id) == [capture.id])
  }

  @Test func reportsAFolderThatCannotBeRead() async throws {
    try FileManager.default.createDirectory(
      at: store.root.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: store.root)

    await #expect(throws: (any Error).self) { try await store.captures() }
  }

  private func recordTwoSeconds(into capture: Capture) throws -> AudioWriter {
    let writer = try AudioWriter(file: capture.workingAudio)
    for _ in 0..<20 { _ = try writer.append(tone(seconds: 0.1)) }
    return writer
  }

  private func duration(of capture: Capture) -> TimeInterval? {
    if case .saved(let duration) = capture.audio { duration } else { nil }
  }

  private func files(in capture: Capture) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: capture.folder.path).sorted()
  }
}
