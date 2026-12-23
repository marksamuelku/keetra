import Foundation
import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct CopyButtonTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
  /// They can't be copied, one after the other, so adding them takes a while.
  private let files = (0..<500).map { URL(filePath: "/missing-\($0).txt") }

  /// The menu bar's item takes this title too.
  @Test func itSaysWhatACopyMissesUntilTheFinalTranscript() async throws {
    // The download at launch, the live text and the final pass can each try once.
    let model = model(FakeRecognizer(isDownloaded: false, failingLoads: 4))
    await model.load()
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    await model.stop()
    await recording.value
    let capture = try #require(model.selectedCapture)
    let button = button(for: capture, in: model)
    #expect(button.title == "Copy text so far")
    #expect(button.hint == "The final transcript isn't in the copy yet.")

    let adding = Task { await model.addFiles(files) }
    while !model.isAddingFiles(to: capture.id) { await Task.yield() }
    #expect(button.title == "Copy what's ready")
    #expect(
      button.hint == "The files still being added and the final transcript aren't in the copy yet.")

    await adding.value
    #expect(button.title == "Copy text so far")
    while model.quitRisk != nil { await model.retryTranscripts() }
    #expect(button.title == "Copy as Markdown")
    #expect(button.hint == "Files and screenshots are pasted as paths on this Mac.")
  }

  @Test func filesBeingAddedToOneCaptureLeaveTheOthersAlone() async throws {
    let one = try store.create(startedAt: .now)
    let other = try store.create(startedAt: .now - 60)
    let model = model(FakeRecognizer())
    await model.load()
    model.selection = one.id

    let adding = Task { await model.addFiles(files) }
    while !model.isAddingFiles(to: one.id) { await Task.yield() }
    model.selection = other.id
    #expect(button(for: one, in: model).title == "Copy what's ready")
    #expect(
      button(for: one, in: model).hint == "The files still being added aren't in the copy yet.")
    #expect(button(for: other, in: model).title == "Copy as Markdown")

    // None of the files could be added.
    await adding.value
    #expect(button(for: one, in: model).title == "Copy as Markdown")
  }

  @Test func copiedGoesAwayWhenACopyWouldHoldSomethingElse() async throws {
    let id = try store.create(startedAt: .now).id
    let model = model(FakeRecognizer())
    await model.load()
    #expect(model.addNote("One."))
    let before = try #require(model.capture(id))
    let copied = try #require(model.markdown(of: before))
    #expect(button(for: before, in: model, copied: copied).isCopied)

    #expect(model.addNote("Two."))

    let after = try #require(model.capture(id))
    #expect(!button(for: after, in: model, copied: copied).isCopied)
  }

  /// Or the heading beside it could wrap anew, and move the timeline.
  @Test func copiedLeavesTheButtonAsWideAsItWas() async throws {
    let id = try store.create(startedAt: .now).id
    let model = model(FakeRecognizer())
    await model.load()
    #expect(model.addNote("One."))
    let capture = try #require(model.capture(id))
    let copied = button(for: capture, in: model, copied: model.markdown(of: capture))
    try #require(copied.isCopied)

    let width = NSHostingView(rootView: button(for: capture, in: model)).fittingSize.width
    #expect(width > 100)
    #expect(NSHostingView(rootView: copied).fittingSize.width == width)
  }

  private func button(
    for capture: Capture, in model: CaptureModel, copied: String? = nil
  ) -> CopyButton {
    CopyButton(model: model, capture: capture, copied: .constant(copied))
  }

  private func model(_ recognizer: FakeRecognizer) -> CaptureModel {
    CaptureModel(
      store: store, speech: SpeechModel(recognizer: recognizer, idleTime: .seconds(60)),
      microphone: FakeMicrophone(), firstAudioLimit: .seconds(1))
  }
}
