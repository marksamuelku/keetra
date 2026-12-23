import Foundation
import Testing

@testable import Keetra

@MainActor
struct CopyButtonTests {
  /// The menu bar's item takes this title too.
  @Test func theTitleSaysWhenOnlyTheTextSoFarIsCopied() async throws {
    let model = CaptureModel(
      store: CaptureStore(
        root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures")),
      // The download at launch, the live text and the final pass can each try once.
      speech: SpeechModel(
        recognizer: FakeRecognizer(isDownloaded: false, failingLoads: 4), idleTime: .seconds(60)),
      microphone: FakeMicrophone(), firstAudioLimit: .seconds(1))
    await model.load()
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    await model.stop()
    await recording.value
    let capture = try #require(model.selectedCapture)
    let button = CopyButton(model: model, capture: capture, isCopied: .constant(false))
    #expect(button.title == "Copy text so far")

    while model.quitRisk != nil { await model.retryTranscripts() }

    #expect(button.title == "Copy as Markdown")
  }
}
