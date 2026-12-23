import AppKit
import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct ComposerTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))

  @Test func theDestinationShowsOnlyWhileAnotherCaptureIsOpen() async throws {
    let (model, saved) = try await modelWithCapture()
    #expect(!model.addsToHiddenRecording)
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    #expect(!model.addsToHiddenRecording)

    model.selection = saved
    #expect(model.addsToHiddenRecording)
    model.selection = nil
    #expect(!model.addsToHiddenRecording)

    model.selection = saved
    await model.stop()
    await recording.value
    #expect(!model.addsToHiddenRecording)
  }

  @Test func theDraftCueShowsOnlyForTheOpenCapturesOwnNote() async throws {
    let (model, saved) = try await modelWithCapture()
    model.drafts[saved] = " \n"
    #expect(!model.showsDraftCue)
    model.drafts[saved] = "A note"
    #expect(model.showsDraftCue)

    // The composer now has the recording's note, whichever capture is open.
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    let recorded = try #require(model.recordingCapture).id
    model.drafts[recorded] = "Another note"
    #expect(!model.showsDraftCue)
    model.selection = saved
    #expect(!model.showsDraftCue)

    await model.stop()
    await recording.value
    #expect(model.selection == recorded && model.showsDraftCue)
    #expect(model.addNote("Another note"))
    #expect(!model.showsDraftCue)
  }

  /// The window's smallest pane is 400 pt wide, and 368 pt high under the title bar.
  @Test func stopFitsInTheSmallestWindowUnderALongNoteForTheRecording() async throws {
    let (model, saved) = try await modelWithCapture()
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    model.selection = saved
    let note = Array(repeating: "A line.", count: 8).joined(separator: "\n")
    let view = NSHostingView(
      rootView: Composer(model: model, draft: .constant(note))
        .environment(GlobalHotkeys())
        .frame(width: 400 - 2 * 16))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    window.orderBack(nil)
    defer { window.close() }
    // The note field shows an update after the composer.
    try await Task.sleep(for: .milliseconds(200))

    // Eight lines of 19 pt at least, or the note isn't in the measure.
    #expect(view.fittingSize.height > 8 * 19)
    #expect(view.fittingSize.height <= 368 - 8 - 16)
    await model.stop()
    await recording.value
  }

  private func modelWithCapture() async throws -> (CaptureModel, Capture.ID) {
    let saved = try store.create(startedAt: .now - 60).id
    let model = CaptureModel(
      store: store, speech: SpeechModel(recognizer: FakeRecognizer(), idleTime: .seconds(60)),
      microphone: FakeMicrophone(), firstAudioLimit: .seconds(1))
    await model.load()
    return (model, saved)
  }
}
