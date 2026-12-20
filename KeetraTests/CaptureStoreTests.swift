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
    #expect(abs(try #require(listed.duration) - 2) < 0.1)
    #expect(try files(in: capture) == ["audio.m4a", "capture.json"])
    #expect(try AVAudioFile(forReading: capture.audio).length > 90_000)
  }

  @Test func recoversACaptureInterruptedWhileSaving() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    try Data("cut short".utf8).write(to: capture.audio)

    #expect(try await store.recoverInterrupted())
    #expect(abs(try #require(try await store.captures().first?.duration) - 2) < 0.1)
    #expect(try files(in: capture) == ["audio.m4a", "capture.json"])
  }

  @Test func leavesACaptureThatIsStillRecording() async throws {
    let capture = try store.create(startedAt: startedAt)
    let writer = try recordTwoSeconds(into: capture)

    #expect(try await store.recoverInterrupted())
    #expect(try files(in: capture) == ["capture.json", "recording.caf"])
    writer.close()
  }

  @Test func keepsAudioThatCannotBeRecovered() async throws {
    let capture = try store.create(startedAt: startedAt)
    try Data("not audio".utf8).write(to: capture.workingAudio)

    #expect(try await !store.recoverInterrupted())
    #expect(try files(in: capture).contains("recording.caf"))
    #expect(try await store.captures().first?.duration == nil)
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

  private func files(in capture: Capture) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: capture.folder.path).sorted()
  }
}
