import Foundation
import Testing

@testable import Keetra

@MainActor
struct LatestCaptureTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
  private let hotkeys = GlobalHotkeys()

  @Test func theNewestCaptureIsCopiedWhicheverIsOpenOrFound() async throws {
    let older = try finishedCapture("The login is slow.", secondsAgo: 60)
    let newer = try finishedCapture("The checkout fails.", secondsAgo: 30)
    let model = model()
    await model.load()
    model.selection = older.id
    await model.search.answer(to: "login")
    var clipboard = "Before"

    #expect(model.obstacle(to: .copyLatest, hotkeys: hotkeys) == nil)
    #expect(model.copyLatest { put($0, on: &clipboard) })

    #expect(try clipboard == #require(model.capture(newer.id)).markdown(root: newer.folder))
    #expect(clipboard.contains("The checkout fails."))
    #expect(model.feedback?.text == "Copied “The checkout fails”" && model.selection == older.id)
  }

  @Test func aCopyBeforeTheFinalTranscriptHoldsTheTextSoFar() async throws {
    let recognizer = FakeRecognizer()
    await recognizer.holdPasses()
    let model = model(recognizer)
    await model.load()
    let recording = Task { await model.record() }
    while model.recordingCapture?.entries.isEmpty != false {
      try await Task.sleep(for: .milliseconds(5))
    }
    let stop = Task { await model.stop() }
    while model.stoppedCapture == nil { try await Task.sleep(for: .milliseconds(5)) }
    var clipboard = "Before"

    #expect(model.copyLatest { put($0, on: &clipboard) })
    #expect(clipboard.contains("live") && model.feedback?.text == "Copied the text so far")

    await recognizer.releasePasses()
    await stop.value
    await recording.value
    #expect(clipboard.contains("live"))
    #expect(model.copyLatest { put($0, on: &clipboard) })
    #expect(clipboard.contains("Final.") && model.feedback?.text == "Copied “Final”")
  }

  @Test func aCopyWhileFilesAreAddedSaysThatItHoldsWhatIsReady() async throws {
    let capture = try finishedCapture("The checkout fails.", secondsAgo: 30)
    let model = model()
    await model.load()
    let adding = Task {
      await model.addFiles((0..<500).map { URL(filePath: "/missing-\($0).txt") })
    }
    while !model.isAddingFiles(to: capture.id) { await Task.yield() }

    #expect(model.copyLatest { _ in true })

    #expect(model.feedback?.text == "Copied what's ready")
    await adding.value
  }

  /// The older capture has text all along, and never takes the place of the recording.
  @Test func whatStopsACopyIsSaidFromTheMicrophonesStartUntilThereIsText() async throws {
    _ = try finishedCapture("The login is slow.", secondsAgo: 60)
    let recognizer = FakeRecognizer(holdsLiveText: true)
    await recognizer.holdPasses()
    let (answers, answer) = AsyncStream<Bool>.makeStream()
    let microphone = SlowMicrophone(answers: answers, recording: try SlowRecording())
    let model = model(recognizer, microphone: microphone)
    func obstacle() -> String? { model.obstacle(to: .copyLatest, hotkeys: hotkeys) }
    #expect(obstacle() == "Keetra is still reading your captures")
    await model.load()
    #expect(obstacle() == nil)

    let recording = Task { await model.record() }
    while model.phase != .starting { try await Task.sleep(for: .milliseconds(5)) }
    #expect(obstacle() == "The microphone is still starting")

    answer.yield(true)
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    #expect(obstacle() == "Stop the recording to copy it")
    #expect(model.star())

    let stop = Task { await model.stop() }
    while model.phase != .saving { try await Task.sleep(for: .milliseconds(5)) }
    #expect(obstacle() == "Keetra is still saving your recording")

    microphone.recording.mayStop.signal()
    while model.phase != .idle { try await Task.sleep(for: .milliseconds(5)) }
    // A star is no text.
    #expect(model.stoppedCapture?.entries.count == 1)
    #expect(obstacle() == "Your recording has no text to copy yet")

    await recognizer.releaseLiveText()
    await recognizer.releasePasses()
    await stop.value
    await recording.value
    #expect(obstacle() == nil)
  }

  @Test func withoutAnythingToCopyTheReasonIsSaid() async throws {
    _ = try finishedCapture("The login is slow.", secondsAgo: 60)
    let model = model()
    await model.load()
    model.startNewCapture()
    #expect(
      model.obstacle(to: .copyLatest, hotkeys: hotkeys)
        == "Your latest capture has nothing to copy yet")

    let empty = CaptureModel(
      store: CaptureStore(root: .temporaryDirectory.appending(path: UUID().uuidString)),
      speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: FakeMicrophone(), firstAudioLimit: .seconds(1))
    await empty.load()
    #expect(
      empty.obstacle(to: .copyLatest, hotkeys: hotkeys) == "There are no captures to copy")
  }

  @Test func aCaptureThatCannotBeReadIsNotCalledEmpty() async throws {
    let capture = try finishedCapture("The checkout fails.", secondsAgo: 30)
    try Data("cut short".utf8).write(to: capture.folder.appending(path: "entries.json"))
    let damaged = model()
    await damaged.load()
    #expect(
      damaged.obstacle(to: .copyLatest, hotkeys: hotkeys)
        == "Your latest capture is damaged, so it can't be copied")

    try FileManager.default.removeItem(at: store.root)
    try Data().write(to: store.root)
    let unreadable = model()
    await unreadable.load()
    #expect(
      unreadable.obstacle(to: .copyLatest, hotkeys: hotkeys) == "Keetra can't read your captures")
  }

  @Test func aPasteboardThatRefusesIsNotCalledCopied() async throws {
    _ = try finishedCapture("The checkout fails.", secondsAgo: 30)
    let model = model()
    await model.load()

    #expect(!model.copyLatest { _ in false })

    #expect(model.feedback?.text == "The clipboard didn't take the copy")
  }

  @Test func aCorrectionThatCannotBeSavedStopsTheCopy() async throws {
    let capture = try finishedCapture("The checkout fails.", secondsAgo: 30)
    let model = model()
    await model.load()
    model.startTranscriptEdit(at: 1, text: "The checkout fails.", in: capture)
    model.transcriptDraft = "The checkout hangs."
    let folder = capture.folder.path
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
    }
    var clipboard = "Before"

    #expect(!model.copyLatest { put($0, on: &clipboard) })

    #expect(clipboard == "Before" && model.feedback == nil)
    guard case .cannotEditTranscript = model.problem else {
      Issue.record("No problem is shown")
      return
    }
  }

  private func put(_ text: String, on clipboard: inout String) -> Bool {
    clipboard = text
    return true
  }

  private func finishedCapture(_ text: String, secondsAgo: TimeInterval) throws -> Capture {
    let capture = try store.create(startedAt: .now.addingTimeInterval(-secondsAgo))
    _ = try store.saveTranscript(
      [Entry(time: 1, content: .transcript(text: text))], to: capture)
    return capture
  }

  private func model(
    _ recognizer: FakeRecognizer = FakeRecognizer(),
    microphone: any Microphone = FakeMicrophone()
  ) -> CaptureModel {
    CaptureModel(
      store: store, speech: SpeechModel(recognizer: recognizer, idleTime: .seconds(60)),
      microphone: microphone, firstAudioLimit: .seconds(1))
  }
}

private struct SlowMicrophone: Microphone {
  let inputName: String? = nil
  let answers: AsyncStream<Bool>
  let recording: SlowRecording

  func requestAccess() async -> Bool { await answers.first { _ in true } ?? false }
  func start() async throws -> any Recording { recording }
}

/// Stops once the test lets it.
private actor SlowRecording: Recording {
  nonisolated let levels: AsyncThrowingStream<Float, any Error>
  nonisolated let audio = RecordedAudio()
  nonisolated let mayStop = DispatchSemaphore(value: 0)
  private let continuation: AsyncThrowingStream<Float, any Error>.Continuation

  init() throws {
    (levels, continuation) = AsyncThrowingStream.makeStream()
    continuation.yield(try audio.append(tone(seconds: 0.1)))
  }

  func stop() {
    mayStop.wait()
    continuation.finish()
  }
}
