import Foundation
import Testing

@testable import Keetra

@MainActor
struct HUDFeedbackTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))

  @Test func aHotkeyThatCannotActSaysWhy() async throws {
    let (answers, answer) = AsyncStream<Bool>.makeStream()
    let model = model(microphone: FakeMicrophone(answers: answers))
    for hotkey in Hotkey.allCases {
      #expect(model.obstacle(to: hotkey) == "Keetra is still reading your captures")
    }

    await model.load()
    #expect(model.obstacle(to: .record) == nil)
    #expect(
      model.obstacle(to: .screenshot) == "Open a capture or start recording to add a screenshot")
    #expect(model.obstacle(to: .star) == "Start recording to star a moment")

    let recording = Task { await model.record() }
    while model.phase != .starting { try await Task.sleep(for: .milliseconds(5)) }
    for hotkey in Hotkey.allCases {
      #expect(model.obstacle(to: hotkey) == "The microphone is still starting")
    }

    answer.yield(true)
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    #expect(Hotkey.allCases.allSatisfy { model.obstacle(to: $0) == nil })
    await model.stop()
    await recording.value
    #expect(model.obstacle(to: .screenshot) == nil)
  }

  @Test func aScreenshotForADamagedCaptureSaysWhyItCannotBeAdded() async throws {
    let capture = try store.create(startedAt: .now)
    try Data("cut short".utf8).write(to: capture.folder.appending(path: "entries.json"))
    let model = model()
    await model.load()

    #expect(
      model.obstacle(to: .screenshot) == "This capture is damaged, so nothing can be added to it")
  }

  @Test(arguments: [
    (String(repeating: "a", count: 40), String(repeating: "a", count: 40)),
    (String(repeating: "a", count: 41), String(repeating: "a", count: 40) + "…"),
  ])
  func aLongHeadingIsCutInTheMessage(heading: String, shown: String) {
    #expect(
      CaptureModel.Feedback(kind: .screenshot(in: heading)).text
        == "Screenshot added to “\(shown)”")
  }

  @Test func stopIsFollowedUntilTheTranscriptIsReady() async throws {
    let recognizer = FakeRecognizer()
    await recognizer.holdPasses()
    let model = model(recognizer)
    await model.load()
    let recording = Task { await model.record() }
    while model.recordingCapture?.entries.isEmpty != false {
      try await Task.sleep(for: .milliseconds(5))
    }
    #expect(model.feedback?.kind == .recording && model.hudStatus == nil)
    #expect(model.star() && model.feedback?.kind == .starred)

    let stop = Task { await model.stop() }
    while model.stoppedCapture == nil { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.feedback == nil)
    #expect(model.hudStatus == "Transcribing the whole recording…" && !model.isStoppedCaptureDone)

    await recognizer.releasePasses()
    await stop.value
    await recording.value
    #expect(model.hudStatus == "Your transcript is ready" && model.isStoppedCaptureDone)

    let next = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.stoppedCapture == nil)
    await model.stop()
    await next.value
    #expect(model.hudStatus != nil)
    model.dismissStoppedCapture()
    #expect(model.hudStatus == nil && !model.isStoppedCaptureDone)
  }

  private func model(
    _ recognizer: FakeRecognizer = FakeRecognizer(),
    microphone: any Microphone = FakeMicrophone()
  ) -> CaptureModel {
    CaptureModel(
      store: store, speech: SpeechModel(recognizer: recognizer, idleTime: .seconds(60)),
      microphone: microphone, firstAudioLimit: .milliseconds(50))
  }
}
