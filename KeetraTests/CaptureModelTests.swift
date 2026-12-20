import Foundation
import Testing

@testable import Keetra

@MainActor
struct CaptureModelTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))

  @Test func aFileThatCannotBeCopiedDoesNotStopTheOthers() async throws {
    let model = try await modelWithOpenCapture()
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)

    await model.addFiles([URL(filePath: "/missing.txt"), file])

    #expect(
      model.selectedCapture?.entries.map(\.content) == [
        .file(path: "files/\(file.lastPathComponent)", size: 3)
      ])
    guard case .cannotAddFiles(let reasons) = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(reasons.count == 1 && reasons[0].contains("missing.txt"))
  }

  @Test func aFileWhoseEntryCannotBeSavedIsNotKept() async throws {
    let model = try await modelWithOpenCapture()
    let folder = try #require(model.selectedCapture).folder
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)
    let files = folder.appending(path: "files")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    }

    await model.addFiles([file])

    #expect(try FileManager.default.contentsOfDirectory(atPath: files.path).isEmpty)
    guard case .cannotAddFiles(let reasons) = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(reasons.count == 1 && reasons[0].contains(file.lastPathComponent))
  }

  @Test func aNoteThatCannotBeSavedIsReported() async throws {
    let model = try await modelWithOpenCapture()
    #expect(model.addNote("a"))
    try FileManager.default.removeItem(at: store.root)

    #expect(!model.addNote("b"))
    #expect(model.problem == .cannotAddNote)
    #expect(model.selectedCapture?.entries.count == 1)
  }

  @Test func aPendingCaptureIsTranscribedAfterARestart() async throws {
    let capture = try await pendingCapture()
    let model = model(FakeRecognizer())

    await model.load()

    #expect(model.captures.first?.entries == [final])
    #expect(model.captures.first?.isTranscriptPending == false)
    #expect(try await store.captures().first?.entries == [final])
    #expect(!FileManager.default.fileExists(atPath: pendingMark(of: capture).path))
  }

  @Test func aFailedFinalPassKeepsTheChunksAndCanRunAgain() async throws {
    let capture = try await pendingCapture()
    let chunk = Entry(time: 0, content: .transcript(text: "chunk"))
    try store.saveChunks([chunk], to: capture)
    let model = model(FakeRecognizer(failingPasses: 1))

    await model.load()
    let failed = try #require(model.captures.first)
    #expect(failed.entries == [chunk])
    #expect(model.transcriptStep(of: failed) == .failed)

    await model.retryTranscripts()
    #expect(model.captures.first?.entries == [final])
  }

  @Test func withoutAModelTheCaptureStaysPendingUntilARetry() async throws {
    let capture = try await pendingCapture()
    // The download at launch and the pending capture can each try once.
    let model = model(FakeRecognizer(isDownloaded: false, failingLoads: 2))

    await model.load()
    while model.speech.status != .failed { await Task.yield() }
    #expect(model.transcriptStep(of: try #require(model.captures.first)) == .waitingForModel)
    #expect(FileManager.default.fileExists(atPath: pendingMark(of: capture).path))

    while model.captures.first?.isTranscriptPending == true { await model.retryTranscripts() }
    #expect(model.captures.first?.entries == [final])
  }

  private let final = Entry(time: 1, content: .transcript(text: "Final."))

  private func model(_ recognizer: FakeRecognizer) -> CaptureModel {
    CaptureModel(
      store: store, speech: SpeechModel(recognizer: recognizer, idleTime: .seconds(60)))
  }

  private func pendingMark(of capture: Capture) -> URL {
    capture.folder.appending(path: ".transcript-pending")
  }

  private func pendingCapture() async throws -> Capture {
    let capture = try store.create(startedAt: .now)
    let writer = try AudioWriter(file: capture.workingAudio)
    for _ in 0..<10 { _ = try writer.append(tone(seconds: 0.1)) }
    writer.close()
    #expect(try await store.finish(capture))
    return capture
  }

  private func modelWithOpenCapture() async throws -> CaptureModel {
    let capture = try store.create(startedAt: .now)
    let model = model(FakeRecognizer())
    await model.load()
    model.selection = capture.id
    return model
  }
}
