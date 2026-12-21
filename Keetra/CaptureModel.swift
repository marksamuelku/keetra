import AVFoundation
import AppKit
import Observation
import os

@MainActor
@Observable
final class CaptureModel {
  enum Phase: Equatable {
    /// Finishing interrupted captures and reading the folders. Recording waits, so that recovery
    /// never sees a capture from this launch.
    case loading
    case idle
    case starting
    case recording(since: Date)
    case saving
  }

  enum Problem: Equatable {
    case microphoneRefused
    case noMicrophone
    case cannotStart
    case nothingRecorded
    case recordingInterrupted
    case cannotSave
    case cannotRecover
    case unreadableRecording
    case cannotReadCaptures
    case cannotAddNote
    case cannotEditTranscript
    /// One message per file. Each names its file.
    case cannotAddFiles([String])
    case cannotExport(String)
    case screenRecordingAsked
    case screenRecordingRefused
    case cannotAddScreenshot
    case cannotStar
    case hotkeysTaken([Hotkey])
  }

  /// What has to happen before a capture has its final transcript.
  enum TranscriptStep: Equatable {
    case waitingForModel
    case waitingForOtherCaptures
    case transcribing
    case failed
  }

  /// The microphone started but sent no audio.
  private struct NoAudio: Error {}

  /// The transcript entry the person is correcting.
  struct TranscriptEdit: Equatable {
    let capture: Capture.ID
    let time: TimeInterval
  }

  static let levelCount = 32

  private(set) var phase = Phase.loading
  private(set) var problem: Problem?
  private(set) var captures: [Capture] = []
  /// Outlives the notice, so a dismissed one doesn't make the captures look gone.
  private(set) var isListUnreadable = false
  /// The newest level is last.
  private(set) var levels: [Float] = []
  var selection: Capture.ID? {
    didSet { if selection != oldValue { finishTranscriptEdit() } }
  }
  /// Here and not in the view, because the view goes away when another capture opens or the app quits.
  private(set) var transcriptEdit: TranscriptEdit?
  /// The text of the open correction. Apart from `transcriptEdit`, which every line reads: together,
  /// each typed key would redraw them all.
  var transcriptDraft = ""
  let speech: SpeechModel

  /// The live chunks of the current recording.
  private var chunks: [Entry] = []
  private var transcribing: Capture.ID?
  private var failedTranscripts: Set<Capture.ID> = []
  @ObservationIgnored private var isWorkingThroughPending = false
  @ObservationIgnored private var following: Task<Void, Never>?
  private var filesBeingAdded = 0
  private(set) var isTakingScreenshot = false
  @ObservationIgnored private var runningExports = 0
  private var current: (capture: Capture, recorder: any Recording)?
  private let store: CaptureStore
  private let microphone: any Microphone
  private let firstAudioLimit: Duration
  private let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "recording")

  /// Recording stops with `nothingRecorded` when no audio arrives within `firstAudioLimit`.
  init(
    store: CaptureStore, speech: SpeechModel, microphone: any Microphone, firstAudioLimit: Duration
  ) {
    self.store = store
    self.speech = speech
    self.microphone = microphone
    self.firstAudioLimit = firstAudioLimit
  }

  var selectedCapture: Capture? { captures.first { $0.id == selection } }
  var recordingCapture: Capture? {
    guard var capture = current?.capture else { return nil }
    capture.entries = capture.entries.replacingTranscript(with: chunks)
    return capture
  }
  /// The capture that notes and files go to: the recording, even while another one is open.
  var additionTarget: Capture? { recordingCapture ?? selectedCapture }
  var isCopyingFiles: Bool { filesBeingAdded > 0 }

  /// Nil when nothing is pending.
  func transcriptStep(of capture: Capture) -> TranscriptStep? {
    if !capture.isTranscriptPending { return nil }
    if capture.id == transcribing { return .transcribing }
    if failedTranscripts.contains(capture.id) { return .failed }
    switch speech.status {
    case .downloading, .preparing, .failed: return .waitingForModel
    case .ready, .unloaded: return .waitingForOtherCaptures
    }
  }

  var isRecording: Bool {
    if case .recording = phase { true } else { false }
  }

  /// Does nothing after the first time, because a window that is opened again asks for it again.
  func load() async {
    guard phase == .loading else { return }
    // Not after the recovery below, which can take a while.
    if case .downloading = speech.status { Task { try? await speech.use { _ in } } }
    Task { await MicrophoneRecorder.warmUp() }
    do {
      let failures = try await store.recoverInterrupted()
      if !failures.isEmpty {
        let allUnreadable = failures.allSatisfy { $0 is CaptureStore.UnreadableRecording }
        problem = allUnreadable ? .unreadableRecording : .cannotRecover
      }
    } catch {
      logger.error("Couldn't look for interrupted captures: \(error)")
    }
    await reload()
    phase = .idle
    // In its own task, because closing the window cancels this one, and a window that comes back
    // doesn't load again.
    await Task { await transcribePending() }.value
  }

  func record() async {
    guard phase == .idle else { return }
    phase = .starting
    clearProblem()
    guard await microphone.requestAccess() else {
      problem = .microphoneRefused
      phase = .idle
      return
    }
    // Or the open capture would hide that the microphone is starting.
    selection = nil
    let pressed = ContinuousClock.now
    do {
      let capture = try store.create(startedAt: .now)
      do {
        current = (capture, try await startRecording(into: capture.workingAudio))
      } catch {
        // Nothing was recorded, so the folder holds no audio to keep.
        try FileManager.default.removeItem(at: capture.folder)
        throw error
      }
      logger.notice(
        "The first audio was saved \(pressed.duration(to: .now), privacy: .public) after Record")
      levels = []
      chunks = []
      // The microphone can take seconds to start, and the clock has to match the saved audio.
      phase = .recording(since: .now)
      following = Task { await followSpeech(in: capture) }
      // The recording loads the model, which captures from a failed load still wait for.
      Task { await transcribePending() }
    } catch {
      logger.error("Couldn't start recording: \(error)")
      problem =
        switch error {
        case is MicrophoneRecorder.NoMicrophone: .noMicrophone
        case is NoAudio: .nothingRecorded
        default: .cannotStart
        }
      phase = .idle
      return
    }
    await followLevels()
  }

  func stop() async {
    guard let (capture, recorder) = current else { return }
    current = nil
    phase = .saving
    // Or notes meant for this capture would go to another one that is open until the save ends.
    selection = nil
    await recorder.stop()
    following?.cancel()
    do {
      if !chunks.isEmpty { try store.saveChunks(chunks, to: capture) }
    } catch {
      // The final pass makes them again from the audio.
      logger.error("Couldn't save the live chunks: \(error)")
    }
    do {
      if try await !store.finish(capture) { problem = .nothingRecorded }
    } catch {
      logger.error("Couldn't save a capture: \(error)")
      problem = error is CaptureStore.UnreadableRecording ? .unreadableRecording : .cannotSave
    }
    await reload()
    // The person may have opened another capture during the save, and be writing a note in it.
    if selection == nil { selection = capture.id }
    phase = .idle
    await transcribePending()
  }

  /// Downloads the model again if that failed, and runs the final passes that failed.
  func retryTranscripts() async {
    failedTranscripts = []
    // `speech.status` shows a failure, and the pending captures would load the model again at once.
    guard (try? await speech.use { _ in }) != nil else { return }
    await transcribePending()
  }

  func dismissProblem() { problem = nil }

  /// Returns false when the note couldn't be saved, so the person's text isn't cleared.
  func addNote(_ text: String) -> Bool {
    guard let capture = additionTarget else { return false }
    clearProblem()
    showRecording()
    do {
      try add(Entry(time: timeOfNewEntry(in: capture), content: .note(text: text)), to: capture)
      return true
    } catch {
      logger.error("Couldn't add a note: \(error)")
      problem = .cannotAddNote
      return false
    }
  }

  /// Opens a transcript entry for correction. An open correction is saved first, and stays open when
  /// that fails.
  func startTranscriptEdit(at time: TimeInterval, text: String, in capture: Capture) {
    guard finishTranscriptEdit() else { return }
    transcriptDraft = text
    transcriptEdit = TranscriptEdit(capture: capture.id, time: time)
  }

  func cancelTranscriptEdit() {
    transcriptEdit = nil
    if problem == .cannotEditTranscript { problem = nil }
  }

  /// Saves the open correction. Returns false when that fails, and keeps it open so the person's text
  /// isn't lost. Blank text is dropped: an empty entry would leave nothing to click.
  @discardableResult
  func finishTranscriptEdit() -> Bool {
    guard let edit = transcriptEdit else { return true }
    if let capture = captures.first(where: { $0.id == edit.capture }),
      !transcriptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !capture.entries.contains(
        Entry(time: edit.time, content: .transcript(text: transcriptDraft))),
      !saveTranscriptText(transcriptDraft, at: edit.time, in: capture)
    {
      return false
    }
    cancelTranscriptEdit()
    return true
  }

  func restoreRawText(at time: TimeInterval, in capture: Capture) {
    guard let raw = capture.rawText(at: time) else { return }
    clearProblem()
    _ = saveTranscriptText(raw, at: time, in: capture)
  }

  /// Nil when the capture has a correction that can't be saved, because the copy would miss it.
  func markdown(of capture: Capture) -> String? {
    guard finishTranscriptEdit() || transcriptEdit?.capture != capture.id else { return nil }
    return captures.first { $0.id == capture.id }?.markdown(root: capture.folder)
  }

  private func saveTranscriptText(_ text: String, at time: TimeInterval, in capture: Capture)
    -> Bool
  {
    do {
      let entries = try store.editTranscript(at: time, to: text, in: capture)
      if let index = captures.firstIndex(where: { $0.id == capture.id }) {
        captures[index].entries = entries
      }
      return true
    } catch {
      logger.error("Couldn't save corrected transcript text: \(error)")
      problem = .cannotEditTranscript
      return false
    }
  }

  /// Called when the person starts something new. A correction that couldn't be saved is tried again,
  /// so its notice only goes away once it is saved.
  private func clearProblem() {
    problem = nil
    finishTranscriptEdit()
  }

  func addFiles(_ files: [URL]) async {
    guard let capture = additionTarget else { return }
    clearProblem()
    showRecording()
    // Read before copying, which can take a while.
    let time = timeOfNewEntry(in: capture)
    filesBeingAdded += files.count
    defer { filesBeingAdded -= files.count }
    var failures: [String] = []
    for file in files {
      do {
        let content = try await store.copyFile(file, into: capture)
        do {
          try add(Entry(time: time, content: content), to: capture)
        } catch {
          store.removeCopy(content, from: capture)
          throw error
        }
      } catch {
        logger.error("Couldn't add a file: \(error)")
        // The system's message can name another file, such as one inside an added folder.
        failures.append(
          "“\(file.lastPathComponent)” couldn't be added. \(error.localizedDescription)")
      }
    }
    if !failures.isEmpty { problem = .cannotAddFiles(failures) }
  }

  /// Lets the person select a region of the screen, and adds it at the time this was called.
  /// Cancelling the selection adds nothing.
  func takeScreenshot() async {
    guard let capture = additionTarget, !isTakingScreenshot else { return }
    clearProblem()
    guard CGPreflightScreenCaptureAccess() else {
      // macOS asks the person only the first time, and no public API tells that first time from an
      // earlier refusal: asking returns false at once in both. So the first notice fits both, and
      // System Settings opens only from the second press, when macOS no longer asks.
      let hasAsked = UserDefaults.standard.bool(forKey: "hasAskedForScreenRecording")
      UserDefaults.standard.set(true, forKey: "hasAskedForScreenRecording")
      CGRequestScreenCaptureAccess()
      if hasAsked {
        problem = .screenRecordingRefused
        NSWorkspace.shared.open(.screenRecordingSettings)
      } else {
        problem = .screenRecordingAsked
      }
      return
    }
    showRecording()
    let time = timeOfNewEntry(in: capture)
    isTakingScreenshot = true
    defer { isTakingScreenshot = false }
    // Its own folder, so the copy in the capture is named "Screenshot.png".
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let image = folder.appending(path: "Screenshot.png")
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
      try await selectRegion(into: image)
      // Escape cancels the selection, and then no image is written.
      guard FileManager.default.fileExists(atPath: image.path) else { return }
      let content = try store.copyScreenshot(image, into: capture)
      do {
        try add(Entry(time: time, content: content), to: capture)
      } catch {
        store.removeCopy(content, from: capture)
        throw error
      }
    } catch {
      logger.error("Couldn't add a screenshot: \(error)")
      problem = .cannotAddScreenshot
    }
  }

  /// Marks the current moment of the recording.
  func star() {
    guard case .recording = phase, let capture = current?.capture else { return }
    do {
      try add(Entry(time: timeOfNewEntry(in: capture), content: .star), to: capture)
    } catch {
      logger.error("Couldn't add a star: \(error)")
      problem = .cannotStar
    }
  }

  func showTakenHotkeys(_ hotkeys: [Hotkey]) { problem = .hotkeysTaken(hotkeys) }

  func export(_ capture: Capture, to directory: URL) async -> Bool {
    problem = nil
    guard finishTranscriptEdit() || transcriptEdit?.capture != capture.id else { return false }
    runningExports += 1
    defer { runningExports -= 1 }
    do {
      try await store.export(capture, to: directory)
      return true
    } catch {
      logger.error("Couldn't export a capture: \(error)")
      problem = .cannotExport(error.localizedDescription)
      return false
    }
  }

  /// Called when the person adds something, so they see where it goes. A copy that ends later must
  /// not take them away from what they opened since.
  private func showRecording() {
    if recordingCapture != nil { selection = nil }
  }

  /// The system's own region selection, the same as ⇧⌘4.
  private func selectRegion(into image: URL) async throws {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/sbin/screencapture")
    process.arguments = ["-i", "-x", image.path]
    try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<Void, any Error>) in
      process.terminationHandler = { _ in continuation.resume() }
      do {
        try process.run()
      } catch {
        continuation.resume(throwing: error)
      }
    }
  }

  /// While recording, the length of the saved audio, which the transcript's times come from too. A
  /// clock would run on while no audio is saved, after sleep or a microphone change.
  private func timeOfNewEntry(in capture: Capture) -> TimeInterval {
    current?.recorder.duration ?? capture.endTime
  }

  private func add(_ entry: Entry, to capture: Capture) throws {
    let entries = try store.add(entry, to: capture)
    if capture.id == current?.capture.id {
      current?.capture.entries = entries
    } else if let index = captures.firstIndex(where: { $0.id == capture.id }) {
      captures[index].entries = entries
    }
  }

  private func followSpeech(in capture: Capture) async {
    do {
      try await speech.follow(capture.workingAudio) { [weak self] words in
        guard let self, current?.capture.id == capture.id else { return }
        chunks = .transcript(from: words)
      }
    } catch is CancellationError {
    } catch {
      // The chunks so far stay, and the final pass covers the whole recording.
      logger.error("Live text stopped: \(error)")
    }
  }

  /// Runs the final pass over every capture that waits for one, newest first. Without a model they
  /// stay pending.
  private func transcribePending() async {
    guard !isWorkingThroughPending else { return }
    isWorkingThroughPending = true
    defer { isWorkingThroughPending = false }
    while let capture = captures.filter({
      $0.isTranscriptPending && !failedTranscripts.contains($0.id)
    }).max(by: { $0.startedAt < $1.startedAt }) {
      do {
        let words = try await speech.use { recognizer in
          transcribing = capture.id
          defer { transcribing = nil }
          let words = try await recognizer.transcribe(capture.savedAudio)
          // Files that change during an export's copy can make it fail.
          while runningExports > 0 { try await Task.sleep(for: .milliseconds(100)) }
          return words
        }
        let transcript = [Entry].transcript(from: words)
        let entries = try store.saveTranscript(transcript, to: capture)
        if let index = captures.firstIndex(where: { $0.id == capture.id }) {
          captures[index].entries = entries
          captures[index].rawTranscript = transcript
          captures[index].isTranscriptPending = false
        }
      } catch is SpeechModel.LoadFailure {
        return
      } catch is CancellationError {
        return
      } catch {
        logger.error("A final pass failed: \(error)")
        failedTranscripts.insert(capture.id)
      }
    }
  }

  /// Returns once the first audio is in the file.
  private func startRecording(into file: URL) async throws -> any Recording {
    let recording = try await microphone.start(recordingInto: file)
    let limit = firstAudioLimit
    do {
      try await withThrowingTaskGroup { group in
        group.addTask {
          var firstLevel = recording.levels.makeAsyncIterator()
          _ = try await firstLevel.next()
        }
        group.addTask {
          try await Task.sleep(for: limit)
          throw NoAudio()
        }
        try await group.next()
        group.cancelAll()
      }
    } catch {
      await recording.stop()
      throw error
    }
    return recording
  }

  private func followLevels() async {
    guard let recorder = current?.recorder else { return }
    do {
      for try await level in recorder.levels {
        levels = (levels + [level]).suffix(Self.levelCount)
      }
    } catch {
      logger.error("Recording was interrupted: \(error)")
      problem = .recordingInterrupted
      await stop()
    }
  }

  private func reload() async {
    do {
      captures = try await store.captures()
      isListUnreadable = false
    } catch {
      logger.error("Couldn't read the captures folder: \(error)")
      problem = .cannotReadCaptures
      isListUnreadable = true
    }
  }
}
