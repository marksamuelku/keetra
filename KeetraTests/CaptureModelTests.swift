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

  @Test func theNoticeNamesAnAddedFolderWithAnUnreadableFile() async throws {
    let model = try await modelWithOpenCapture()
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let inner = folder.appending(path: "inner.txt")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    try Data("one".utf8).write(to: inner)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: inner.path)

    await model.addFiles([folder])

    guard case .cannotAddFiles(let reasons) = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(reasons.count == 1 && reasons[0].hasPrefix("“\(folder.lastPathComponent)”"))
    #expect(model.selectedCapture?.entries.isEmpty == true)
  }

  @Test func anUnreadableListIsRememberedAfterTheNoticeIsDismissed() async throws {
    try FileManager.default.createDirectory(
      at: store.root.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: store.root)
    let model = model(FakeRecognizer())
    await model.load()
    #expect(model.problem == .cannotReadCaptures)

    model.dismissProblem()

    #expect(model.isListUnreadable)
  }

  @Test func aMicrophoneThatSendsNoAudioStopsAndEnablesRecordAgain() async throws {
    let microphone = SilentMicrophone()
    let model = model(FakeRecognizer(), microphone: microphone)
    await model.load()

    await model.record()

    #expect(model.problem == .nothingRecorded)
    #expect(model.phase == .idle)
    #expect(await microphone.recording.isStopped)
    #expect(try await store.captures().isEmpty)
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

  @Test func transcriptTextCanBeCorrectedAndPutBack() async throws {
    let (model, capture) = try await modelWithTranscript()

    correct(capture, in: model)
    #expect(model.finishTranscriptEdit())
    #expect(model.transcriptEdit == nil)
    #expect(model.captures.first?.entries == [corrected])

    model.restoreRawText(at: 1, in: try #require(model.captures.first))
    #expect(try await store.captures().first?.entries == [final])
  }

  @Test(arguments: ["Fixed.", " \n"])
  func openingAnotherCaptureEndsTheCorrection(text: String) async throws {
    let (model, capture) = try await modelWithTranscript()
    correct(capture, in: model, to: text)

    model.selection = nil

    #expect(model.transcriptEdit == nil)
    #expect(try await store.captures().first?.entries == [text == "Fixed." ? corrected : final])
  }

  @Test func loadingAgainForAReopenedWindowDoesNothing() async throws {
    let (model, _) = try await modelWithTranscript()
    try FileManager.default.removeItem(at: store.root)

    await model.load()

    #expect(model.captures.count == 1 && model.problem == nil)
  }

  @Test func waitingTranscriptsAreMadeAfterTheWindowThatLoadedThemCloses() async throws {
    _ = try await pendingCapture()
    let model = model(FakeRecognizer())

    let window = Task { await model.load() }
    window.cancel()
    await window.value

    #expect(model.captures.first?.entries == [final])
  }

  @Test func aCorrectionThatCannotBeSavedDoesNotBlockOtherCaptures() async throws {
    _ = try await pendingCapture()
    let (model, capture) = try await modelWithTranscript()
    let otherID = try #require(model.captures.map(\.id).first { $0 != capture.id })
    let folder = capture.folder.path
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
    }
    correct(capture, in: model)
    let edit = model.transcriptEdit
    let complete = try #require(model.captures.first { $0.id == otherID })
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    #expect(model.markdown(of: complete)?.contains("Final.") == true)
    #expect(await model.export(complete, to: directory))
    #expect(model.markdown(of: capture) == nil)
    #expect(await !model.export(capture, to: directory))
    #expect(
      model.transcriptEdit == edit && model.transcriptDraft == "Fixed."
        && model.problem == .cannotEditTranscript)
  }

  @Test func typingACorrectionDoesNotUpdateTheOtherLines() async throws {
    let (model, capture) = try await modelWithTranscript()
    correct(capture, in: model)

    await confirmation(expectedCount: 0) { otherLineUpdates in
      withObservationTracking {
        _ = model.transcriptEdit
      } onChange: {
        otherLineUpdates()
      }
      model.transcriptDraft = "Fixed again."
    }
  }

  @Test func aCancelledCorrectionIsNotSaved() async throws {
    let (model, capture) = try await modelWithTranscript()
    correct(capture, in: model)

    model.cancelTranscriptEdit()
    model.selection = nil

    #expect(try await store.captures().first?.entries == [final])
  }

  @Test func aCopyAndAnExportHoldTheOpenCorrection() async throws {
    let (model, capture) = try await modelWithTranscript()
    correct(capture, in: model)
    #expect(model.markdown(of: capture)?.contains("[0:01] Fixed.") == true)

    correct(capture, in: model, to: "Exported.")
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    #expect(await model.export(capture, to: directory))
    let markdown = try String(
      contentsOf: directory.appending(path: "\(capture.id)/capture.md"), encoding: .utf8)
    #expect(markdown.contains("[0:01] Exported."))
  }

  @Test func aCorrectionThatCannotBeSavedStaysOpenUntilItIs() async throws {
    let (model, capture) = try await modelWithTranscript()
    let folder = capture.folder.path
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
    }
    correct(capture, in: model)
    let edit = model.transcriptEdit

    model.selection = nil
    model.startTranscriptEdit(at: 5, text: "Other.", in: capture)
    #expect(model.markdown(of: capture) == nil)
    model.selection = capture.id
    #expect(!model.addNote("a"))
    #expect(model.transcriptEdit == edit && model.transcriptDraft == "Fixed.")
    #expect(model.captures.first?.entries == [final])

    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
    #expect(model.addNote("a"))
    #expect(model.transcriptEdit == nil && model.problem == nil)
    #expect(try await store.captures().first?.entries.contains(corrected) == true)
  }

  @Test func everyCopyOfACaptureHoldsItsEntriesInTimeOrder() async throws {
    let capture = try await pendingCapture()
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)
    let added = Entry(time: 2, content: try await store.copyFile(file, into: capture))
    let early = Entry(time: 0.2, content: .note(text: "early"))
    _ = try store.add(added, to: capture)
    _ = try store.add(early, to: capture)
    try store.saveChunks(
      [0, 3].map { Entry(time: $0, content: .transcript(text: "chunk")) }, to: capture)
    let model = model(FakeRecognizer())

    await model.load()
    model.selection = capture.id
    #expect(model.addNote("late"))

    let shown = try #require(model.selectedCapture)
    #expect(shown.entries == [early, final, added, Entry(time: 2, content: .note(text: "late"))])
    let path = "files/\(file.lastPathComponent)"
    let blocks = [
      "[0:00] Typed note:", "early", "[0:01] Final.", "[0:02] File: `\(path)`",
      "[0:02] Typed note:", "late\n",
    ]
    #expect(shown.markdown().components(separatedBy: "\n\n").dropFirst() == blocks[...])
    #expect(
      shown.markdown(root: shown.folder)
        == shown.markdown().replacing(path, with: "\(shown.folder.path)/\(path)"))

    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    #expect(await model.export(shown, to: directory))
    let exported = directory.appending(path: shown.id)
    #expect(
      try String(contentsOf: exported.appending(path: "capture.md"), encoding: .utf8)
        == shown.markdown())
    #expect(try await CaptureStore(root: directory).captures().first?.entries == shown.entries)
    #expect(FileManager.default.fileExists(atPath: exported.appending(path: path).path))
  }

  @Test func aRetryThatFailsDoesNotTryAgainByItself() async throws {
    _ = try await pendingCapture()
    let recognizer = FakeRecognizer(failingLoads: 3)
    let model = model(recognizer)
    await model.load()
    #expect(await recognizer.loads == 1)

    await model.retryTranscripts()

    #expect(await recognizer.loads == 2)
    #expect(model.speech.status == .failed)
  }

  @Test func theFinalPassWaitsForAnExport() async throws {
    let capture = try await pendingCapture()
    let files = capture.folder.appending(path: "files")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
    // Enough to keep the copy busy while the final pass ends.
    for number in 0..<2000 { try Data().write(to: files.appending(path: "\(number)")) }
    let model = model(FakeRecognizer(failingPasses: 1))
    await model.load()
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    let pending = try #require(model.captures.first)
    async let isExported = model.export(pending, to: directory)
    await model.retryTranscripts()

    #expect(await isExported)
    #expect(model.captures.first?.entries == [final])
    let copied = try FileManager.default.contentsOfDirectory(
      atPath: directory.appending(path: capture.id).path)
    #expect(copied.contains(".transcript-pending") != copied.contains("transcript.json"))
  }

  private let final = Entry(time: 1, content: .transcript(text: "Final."))
  private let corrected = Entry(time: 1, content: .transcript(text: "Fixed."))

  private func correct(_ capture: Capture, in model: CaptureModel, to text: String = "Fixed.") {
    model.startTranscriptEdit(at: 1, text: "Final.", in: capture)
    model.transcriptDraft = text
  }

  private func modelWithTranscript() async throws -> (CaptureModel, Capture) {
    _ = try await pendingCapture()
    let model = model(FakeRecognizer())
    await model.load()
    let capture = try #require(model.captures.first)
    model.selection = capture.id
    return (model, capture)
  }

  private func model(
    _ recognizer: FakeRecognizer, microphone: any Microphone = SilentMicrophone()
  ) -> CaptureModel {
    CaptureModel(
      store: store, speech: SpeechModel(recognizer: recognizer, idleTime: .seconds(60)),
      microphone: microphone, firstAudioLimit: .milliseconds(50))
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

/// Starts, then never sends audio.
private struct SilentMicrophone: Microphone {
  let recording = SilentRecording()

  func requestAccess() async -> Bool { true }
  func start(recordingInto file: URL) async throws -> any Recording { recording }
}

private actor SilentRecording: Recording {
  nonisolated let levels: AsyncThrowingStream<Float, any Error>
  nonisolated let duration: TimeInterval = 0
  private(set) var isStopped = false
  private let continuation: AsyncThrowingStream<Float, any Error>.Continuation

  init() { (levels, continuation) = AsyncThrowingStream.makeStream() }

  func stop() {
    isStopped = true
    continuation.finish()
  }
}
