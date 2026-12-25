import AVFoundation
import AppKit
import Observation
import os

@MainActor
@Observable
final class CaptureModel {
  enum Phase: Equatable {
    /// Reading the folders.
    case loading
    case idle
    case starting
    case recording
    case saving
  }

  /// Why something couldn't be saved in a capture, which decides what the person can do about it.
  enum SaveFailure: Equatable {
    case cannotWrite
    case damagedFile
    /// Another capture's folder has this one's name.
    case otherCapture

    init(_ error: any Error) {
      self =
        switch error {
        case is CaptureStore.UnreadableEntries: .damagedFile
        case is CaptureStore.OtherCapture: .otherCapture
        default: .cannotWrite
        }
    }
  }

  enum Problem: Equatable {
    case permissionRefused(Permission)
    case noMicrophone
    case cannotStart
    case cannotMakeCapture
    case nothingRecorded
    /// The recording goes on. Nil when macOS doesn't name the input.
    case silentMicrophone(input: String?)
    case recordingInterrupted
    case cannotSave(SaveFailure)
    case cannotReadCaptures
    case cannotAddNote(SaveFailure)
    /// Says where the text is, because it can be in another capture than the one on screen.
    case cannotEditTranscript(time: TimeInterval, startedAt: Date, SaveFailure)
    /// The capture turned out to be damaged or gone, so the open correction was closed. The notice is
    /// all that still has the person's text.
    case correctionDropped(time: TimeInterval, startedAt: Date, text: String)
    /// One message per file. Each names its file.
    case cannotAddFiles([String])
    case cannotExport(String)
    case cannotRename(SaveFailure)
    case cannotMoveToTrash(String)
    case cannotAddScreenshot(SaveFailure)
    case cannotStar(SaveFailure)
    case hotkeysTaken(byTheMac: [KeyCombination], byAnotherApp: [KeyCombination])
  }

  /// What has to happen before a capture has its final transcript.
  enum TranscriptStep: Equatable {
    case waitingForModel
    case waitingForOtherCaptures
    case transcribing
    case failed
  }

  /// What the person loses when Keetra quits now.
  enum QuitRisk {
    /// Live text is saved while recording, so only what isn't saved yet.
    case endOfRecording
    case wholeRecording
    /// The recording has stopped, and waits for its final pass.
    case finalTranscript
    /// The recording has stopped, and its live text or length is only in memory.
    case unsavedText
  }

  /// A recording that has stopped. Its audio exists only here, until the final pass has run.
  private struct PendingTranscript: Identifiable {
    /// Stays the same when the capture's ID changes with its folder's name.
    let id = UUID()
    /// With the live text, and everything added since.
    var capture: Capture
    let duration: TimeInterval
    let samples: [Float]
    /// Where the capture's folder was last seen.
    var place: CaptureStore.Place
    /// Whether the live text and the length are on disk.
    var isSaved: Bool
    var hasFailed = false
  }

  /// The microphone started but sent no audio.
  private struct NoAudio: Error {}

  /// The transcript entry the person is correcting.
  struct TranscriptEdit: Equatable {
    let capture: Capture.ID
    let time: TimeInterval
  }

  static let levelCount = 32
  /// How long a recording can start without any sound before a notice says so.
  private static let silenceLimit: TimeInterval = 10

  private(set) var phase = Phase.loading
  private var notices = Notices()
  /// The notice on screen.
  private(set) var problem: Problem? {
    get { notices.current }
    set {
      if let newValue { notices.show(newValue) } else { notices.latest = nil }
    }
  }
  var hasDroppedCorrection: Bool { notices.hasDroppedCorrection }
  private(set) var captures: [Capture] = [] {
    didSet { search.update(captures) }
  }
  let search: CaptureSearch
  /// Outlives the notice, so a dismissed one doesn't make the captures look gone.
  private(set) var isListUnreadable = false
  /// The newest level is last.
  private(set) var levels: [Float] = []
  /// The length of the current recording's audio, which is the time a new entry gets.
  private(set) var recordedTime: TimeInterval = 0
  var selection: Capture.ID? {
    didSet {
      guard selection != oldValue else { return }
      finishTranscriptEdit()
      discardEmptyCaptures(keeping: selection)
    }
  }
  /// The selected row of the list. The recording has a row too, and is what no selection shows.
  var selectedRow: Capture.ID? {
    get { selection ?? current?.capture.id }
    set { selection = newValue == current?.capture.id ? nil : newValue }
  }
  /// Here and not in the view, because the view goes away when another capture opens or the app quits.
  private(set) var transcriptEdit: TranscriptEdit?
  /// The text of the open correction. Apart from `transcriptEdit`, which every line reads: together,
  /// each typed key would redraw them all.
  var transcriptDraft = ""
  /// What the HUD says about the last action. The HUD removes it.
  var feedback: Feedback?
  private var stoppedID: Capture.ID?
  /// Whether the last Stop saved its recording. A save that works later doesn't change it.
  private(set) var isLastRecordingSaved = false
  /// The capture whose name is being edited. Here, like the correction, so that a quit can save it.
  private(set) var renaming: Capture.ID?
  var nameDraft = ""
  /// What the name field opened with. The automatic heading can change while it is open.
  @ObservationIgnored private var openedName = ""
  /// The names that couldn't be saved, for the next time the person opens the field.
  @ObservationIgnored private var unsavedNames: [Capture.ID: String] = [:]
  /// The notes that aren't added yet, by the capture they were typed in. A quit saves them.
  var drafts: [Capture.ID: String] = [:]
  /// Or Add files and Export folder could each open one, and the window shows them one at a time. The
  /// menu bar observes it, to turn its commands off meanwhile.
  var isFilePanelOpen = false
  /// What the screenshot viewer shows over the main window. The menu bar observes it too.
  var openScreenshot: ScreenshotViewer.Opening?
  /// While the main window is closed, no capture is open, although `selection` keeps the one it shows next.
  var isWindowClosed = false
  /// The captures without a recording that this launch made. Another running copy of Keetra can have the
  /// others open, with a note that only it knows of.
  private var madeHere: Set<Capture.ID> = []
  /// Set for a new capture until the composer has put the cursor in its note field, which can be later:
  /// the window may still have to open.
  var isNoteFieldWanted = false
  /// Whether the Welcome window is open on a screen before Get Parakeet, which says that the person can
  /// record while the model downloads.
  var isWelcomeBeforeParakeet = false
  let speech: SpeechModel

  /// The live chunks of the current recording.
  private var chunks: [Entry] = []
  private var hasSavedChunks = false
  private var transcribing: PendingTranscript.ID?
  /// Oldest first.
  private var pending: [PendingTranscript] = []
  @ObservationIgnored private var isWorkingThroughPending = false
  @ObservationIgnored private var following: Task<Void, Never>?
  /// The capture that each batch of files is being added to.
  private var addingFiles: [UUID: Capture.ID] = [:]
  private(set) var isTakingScreenshot = false
  /// The captures whose folders are being copied by an export.
  private(set) var exporting: Set<Capture.ID> = []
  /// The captures that move to the Trash once no copy runs.
  private(set) var waitingForTrash: Set<Capture.ID> = []
  private var current: (capture: Capture, recorder: any Recording, place: CaptureStore.Place)?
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
    search = CaptureSearch(
      file: store.root.deletingLastPathComponent().appending(path: "Search.sqlite"))
    self.microphone = microphone
    self.firstAudioLimit = firstAudioLimit
  }

  var listedCaptures: [Capture] {
    captures.filter { !isOutsideSearch($0) }
  }
  /// False while the captures aren't read, when nobody can say that none match.
  var hasNoMatches: Bool {
    search.matches != nil && listedCaptures.isEmpty && phase != .loading && !isListUnreadable
  }
  func isOutsideSearch(_ capture: Capture) -> Bool {
    guard let matches = search.matches else { return false }
    return matches.searched.contains(capture.id) && !matches.ids.contains(capture.id)
  }
  /// The capture that the last Stop ended, until the person dismisses it or records again. Nil once its
  /// folder is gone.
  var stoppedCapture: Capture? { stoppedID.flatMap(capture) }
  var selectedCapture: Capture? { captures.first { $0.id == selection } }
  var recordingCapture: Capture? {
    guard var capture = current?.capture else { return nil }
    capture.entries = capture.entries.replacingTranscript(with: chunks)
    return capture
  }

  /// Nil while Stop saves the capture, and once its folder is gone.
  func capture(_ id: Capture.ID) -> Capture? {
    if let recordingCapture, recordingCapture.id == id { return recordingCapture }
    return captures.first { $0.id == id }
  }

  /// The capture that notes and files go to: the recording, even while another one is open. Nil for a
  /// damaged capture: an addition rewrites `capture.md`, which can be the only good copy left.
  var additionTarget: Capture? {
    recordingCapture ?? selectedCapture.flatMap { $0.damagedFiles.isEmpty ? $0 : nil }
  }
  func isAddingFiles(to id: Capture.ID) -> Bool { addingFiles.values.contains(id) }

  /// Nil when nothing is pending.
  func transcriptStep(of capture: Capture) -> TranscriptStep? {
    guard let transcript = pending.first(where: { $0.capture.id == capture.id }) else { return nil }
    if transcript.id == transcribing { return .transcribing }
    if transcript.hasFailed { return .failed }
    switch speech.status {
    case .downloading, .preparing, .loading, .failed: return .waitingForModel
    // With none at work, this one is next.
    case .ready, .unloaded: return transcribing == nil ? .transcribing : .waitingForOtherCaptures
    }
  }

  var isRecording: Bool {
    if case .recording = phase { true } else { false }
  }

  /// Nil when nothing is lost.
  var quitRisk: QuitRisk? {
    if isRecording { return hasSavedChunks ? .endOfRecording : .wholeRecording }
    if hasUnsavedText { return .unsavedText }
    return phase == .saving || !pending.isEmpty ? .finalTranscript : nil
  }

  /// Whether Stop couldn't save a recording, and nothing has saved it since.
  var hasUnsavedText: Bool { pending.contains { !$0.isSaved } }

  /// Whether a quit during a recording also loses the audio of recordings before it.
  var quitLosesEarlierRecordings: Bool { isRecording && !pending.isEmpty }

  /// Whether the HUD's Record works. Before the Welcome window has reached Get Parakeet, a new person
  /// isn't asked for a recording that can't be transcribed yet.
  var hudOffersRecording: Bool {
    phase == .idle && (speech.status.isUsable || !isWelcomeBeforeParakeet)
  }

  /// Called once, at launch.
  func load() async {
    if !speech.status.isUsable { Task { try? await speech.use { _ in } } }
    Task { await MicrophoneRecorder.warmUp() }
    await reload()
    selection = captures.max { $0.startedAt < $1.startedAt }?.id
    phase = .idle
    // Not before, because it can take seconds and the person may want to record at once.
    await store.removeCutOffCopies()
  }

  /// Not behind what covers the main window. The files of an open panel would go to the new capture.
  var canStartNewCapture: Bool { phase == .idle && !isFilePanelOpen && openScreenshot == nil }

  /// Opens a new capture without a recording, with the cursor in the note field. When nothing was put into
  /// the open one yet, that one stays.
  func startNewCapture() {
    guard canStartNewCapture else { return }
    clearProblem()
    finishRename()
    guard isListUnreadable else { return openNewCapture() }
    phase = .loading
    Task {
      // Or the new capture would be alone in the list, as if the others were gone.
      await reload()
      phase = .idle
      openNewCapture()
    }
  }

  private func openNewCapture() {
    let isOpenOneUsable = selectedCapture.map {
      // The person can have deleted or renamed the folder in Finder.
      isEmpty($0) && FileManager.default.fileExists(atPath: $0.folder.path)
    }
    if isOpenOneUsable != true {
      do {
        selection = try makeCapture(startedAt: .now).id
      } catch {
        logger.error("Couldn't make a capture: \(error)")
        problem = .cannotMakeCapture
        return
      }
    }
    isNoteFieldWanted = true
  }

  private func makeCapture(startedAt: Date) throws -> Capture {
    let capture = try store.create(startedAt: startedAt, hasRecording: false)
    captures.append(capture)
    madeHere.insert(capture.id)
    return capture
  }

  /// Whether nothing was put into a capture without a recording. What the person is still adding, typing or
  /// naming counts as something.
  private func isEmpty(_ capture: Capture) -> Bool {
    !capture.hasRecording && capture.entries.isEmpty && capture.name == nil
      && capture.damagedFiles.isEmpty && drafts[capture.id, default: ""].isBlank
      && renaming != capture.id && unsavedNames[capture.id] == nil
      && !isAddingFiles(to: capture.id) && !isTakingScreenshot
  }

  /// For when something ends that kept a capture which the person has left since.
  private func discardLeftCaptures() {
    discardEmptyCaptures(keeping: isWindowClosed ? nil : selection)
  }

  /// Removes the captures of this launch that nothing was put into, from the list and the disk, but not
  /// `open`.
  func discardEmptyCaptures(keeping open: Capture.ID? = nil) {
    for capture in captures
    where capture.id != open && madeHere.contains(capture.id) && isEmpty(capture) {
      do {
        guard try store.removeEmpty(capture) else { continue }
      } catch {
        // Deleted in Finder, for example. One that was only renamed there stays.
        let isDeleted = try? capture.place.map { try store.isDeleted(capture, lastAt: $0) }
        guard isDeleted == true else {
          logger.error("Couldn't remove an empty capture: \(error)")
          continue
        }
      }
      drafts[capture.id] = nil
      captures.removeAll { $0.id == capture.id }
      if selection == capture.id { selection = nil }
    }
  }

  /// Returns once the recording has ended.
  func record() async {
    guard phase == .idle else { return }
    phase = .starting
    stoppedID = nil
    clearProblem()
    guard await microphone.requestAccess() else {
      problem = .permissionRefused(.microphone)
      phase = .idle
      return
    }
    // Or the open capture would hide that the microphone is starting.
    selection = nil
    let pressed = ContinuousClock.now
    let startedAt = Date.now
    do {
      // Before the folder exists, or a quit while the microphone starts would leave an empty capture.
      let recorder = try await startRecording()
      let capture: Capture
      let place: CaptureStore.Place
      do {
        capture = try store.create(startedAt: startedAt)
        place = try store.place(of: capture)
      } catch {
        await recorder.stop()
        throw error
      }
      current = (capture, recorder, place)
      logger.notice(
        "The first audio arrived \(pressed.duration(to: .now), privacy: .public) after Record")
      levels = []
      recordedTime = 0
      chunks = []
      hasSavedChunks = false
      phase = .recording
      feedback = Feedback(kind: .recording)
      following = Task { await followSpeech(in: capture.id, audio: recorder.audio) }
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
    guard let (_, recorder, place) = current, var capture = recordingCapture else { return }
    current = nil
    phase = .saving
    feedback = nil
    notices.silentMicrophone = nil
    // Or notes meant for this capture would go to another one that is open until the save ends.
    selection = nil
    await recorder.stop()
    following?.cancel()
    // Before the save, so what is read here can't replace a capture that Stop couldn't save.
    if isListUnreadable { await reload() }
    let duration = recorder.audio.duration
    var isSaved = false
    var isOtherCapture = false
    do {
      capture.entries = try saveRecording(capture, duration: duration)
      isSaved = true
    } catch {
      isOtherCapture = error is CaptureStore.OtherCapture
      logger.error("Couldn't save a capture: \(error)")
    }
    capture.duration = duration
    // Only the listed copy is marked: the final pass still knows the start, and writes it.
    var listed = capture
    listed.damagedFiles = store.damagedFiles(in: capture.folder)
    let transcript = PendingTranscript(
      capture: capture, duration: duration, samples: recorder.audio.samples,
      place: place, isSaved: isSaved)
    pending.append(transcript)
    if isSaved { notices.clearUnsaved(capture.id) }
    showStopped(listed)
    // Read again, because the capture can have moved to its renamed folder, and be saved there.
    let waiting = pending.first { $0.id == transcript.id }
    let id = waiting?.capture.id ?? capture.id
    stoppedID = id
    isLastRecordingSaved = isSaved || waiting?.isSaved == true
    // Last, because this matters more than a dropped correction. Also for a damaged capture: the
    // HUD shows only the notice.
    if !isLastRecordingSaved {
      let isDamaged = self.capture(id)?.damagedFiles.isEmpty == false
      let failure: SaveFailure =
        isOtherCapture && id == capture.id
        ? .otherCapture : isDamaged ? .damagedFile : .cannotWrite
      if waiting != nil {
        notices.showUnsaved(id, failure)
      } else {
        // Its folder was deleted, so nothing can save it later and end a notice that comes back.
        problem = .cannotSave(failure)
      }
    }
    // The person may have opened another capture during the save, and be writing a note in it.
    if selection == nil { selection = id }
    phase = .idle
    await transcribePending()
  }

  /// Puts the capture in the list, follows folders that were renamed in Finder, and drops those that
  /// were deleted there. Reading the others' entries again could bring back text from before a final
  /// pass that ends meanwhile.
  private func showStopped(_ stopped: Capture) {
    dropDeletedRecordings()
    var listed = captures.filter { $0.id != stopped.id } + [stopped]
    for transcript in pending {
      if let index = listed.firstIndex(where: { $0.id == transcript.capture.id }) {
        listed[index].place = transcript.place
      }
    }
    let folders: [Capture.ID: URL]
    do {
      folders = try store.currentFolders(
        of: listed, waiting: Set(pending.map(\.capture.id) + [stopped.id]))
    } catch {
      logger.error("Couldn't look for renamed and deleted captures: \(error)")
      list(listed)
      return
    }
    listed = listed.compactMap { capture in
      guard let folder = folders[capture.id] else { return nil }
      var capture = capture
      capture.folder = folder
      return capture
    }
    let newIDs = folders.mapValues(\.lastPathComponent)
    let moved = pending.indices.filter { index in
      let id = pending[index].capture.id
      return newIDs[id].map { $0 != id } ?? false
    }
    notices.follow(newIDs)
    for index in moved {
      if let folder = folders[pending[index].capture.id] { pending[index].capture.folder = folder }
      // Its pass can have failed only because another capture has its old name.
      pending[index].hasFailed = false
    }
    // Before the selection, which saves the open correction when it changes.
    list(listed, newIDs: newIDs)
    renaming = renaming.flatMap { newIDs[$0] }
    unsavedNames = unsavedNames.reduce(into: [:]) { names, name in
      if let id = newIDs[name.key] { names[id] = name.value }
    }
    drafts = drafts.reduce(into: [:]) { drafts, draft in
      if let id = newIDs[draft.key] { drafts[id] = draft.value }
    }
    addingFiles = addingFiles.mapValues { newIDs[$0] ?? $0 }
    if let open = selection, newIDs[open] != open { selection = newIDs[open] }
    for index in moved { checkDamage(of: pending[index].capture) }
  }

  /// Closes the open correction when its capture is gone or damaged, because it can't be saved then.
  /// `newIDs` has the ID of each listed capture by its old one, when folders were renamed: a name can
  /// have gone from one capture to another.
  private func list(_ listed: [Capture], newIDs: [Capture.ID: Capture.ID]? = nil) {
    let corrected = captureToCorrect
    captures = listed
    guard let edit = transcriptEdit else { return }
    let id = newIDs.map { $0[edit.capture] } ?? edit.capture
    let capture = listed.first { $0.id == id }
    if let capture, capture.damagedFiles.isEmpty {
      transcriptEdit = TranscriptEdit(capture: capture.id, time: edit.time)
      return
    }
    cancelTranscriptEdit()
    if let corrected {
      // The list shows a damaged capture by another date.
      let startedAt = (capture ?? corrected).startedAt
      notices.addDroppedCorrection(
        .correctionDropped(time: edit.time, startedAt: startedAt, text: transcriptDraft))
    }
  }

  /// Saves the live text and the length of a recording that a quit ends, and of those that wait for
  /// their final pass. No later launch can find them out, and an older `entries.json` can have been
  /// restored since the last save. Also saves the notes that aren't added yet, and removes the captures
  /// that nothing was put into.
  func saveBeforeQuit() {
    finishRename()
    discardEmptyCaptures()
    var unsaved = pending.map { ($0.capture, $0.duration) }
    if let capture = recordingCapture, let recorder = current?.recorder {
      unsaved.append((capture, recorder.audio.duration))
    }
    for (capture, duration) in unsaved {
      do {
        _ = try saveRecording(capture, duration: duration)
      } catch {
        logger.error("Couldn't save a recording before a quit: \(error)")
      }
    }
    let typed = drafts.keys.compactMap(capture)
    // Finder can have renamed a folder since the last Stop.
    let folders = (try? store.currentFolders(of: typed, waiting: [])) ?? [:]
    for var capture in typed {
      let draft = drafts[capture.id, default: ""]
      capture.folder = folders[capture.id] ?? capture.folder
      saveDraft(draft, of: capture)
    }
  }

  private func saveDraft(_ text: String, of capture: Capture) {
    do {
      try store.saveDraft(text, of: capture)
    } catch {
      logger.error("Couldn't save an unsent note: \(error)")
    }
  }

  /// Downloads the model again if that failed, and runs the final passes that failed.
  func retryTranscripts() async {
    notices.forgetDismissedSwaps()
    // First, because nothing below runs when the model can't load.
    checkPendingFiles()
    for index in pending.indices { pending[index].hasFailed = false }
    // `speech.status` shows a failure, and the pending captures would load the model again at once.
    guard (try? await speech.use { _ in }) != nil else { return }
    await transcribePending()
  }

  func dismissProblem() { notices.dismiss() }

  func dismissStoppedCapture() { stoppedID = nil }

  /// The person can have granted the permission in System Settings since the notice appeared.
  func clearPermissionProblem(isGranted: (Permission) -> Bool) {
    if case .permissionRefused(let permission) = notices.latest, isGranted(permission) {
      notices.latest = nil
    }
  }

  /// Returns false when the note couldn't be saved, so the person's text isn't cleared.
  func addNote(_ text: String) -> Bool {
    guard let capture = additionTarget else { return false }
    clearProblem()
    showRecording()
    do {
      try add(Entry(time: timeOfNewEntry(in: capture), content: .note(text: text)), to: capture)
      drafts[capture.id] = ""
      // Now and not at the quit, or a crash would bring the note back as unsent.
      saveDraft("", of: capture)
      return true
    } catch {
      logger.error("Couldn't add a note: \(error)")
      problem = .cannotAddNote(SaveFailure(error))
      return false
    }
  }

  /// The final pass's text of the transcript entry at `time`, or nil when the text can't be corrected.
  /// The pass can still replace the text, and so a correction, while it is pending. Reading the folders
  /// can finish a pass that was saved only halfway. In a damaged capture, a correction rewrites
  /// `capture.md`, which can be the only good copy left.
  func rawText(at time: TimeInterval, in capture: Capture) -> String? {
    guard capture.damagedFiles.isEmpty, !pending.contains(where: { $0.capture.id == capture.id })
    else { return nil }
    return capture.rawTranscript?.first { $0.time == time }.flatMap {
      if case .transcript(let text) = $0.content { text } else { nil }
    }
  }

  /// Opens a transcript entry for correction. An open correction is saved first, and stays open when
  /// that fails.
  func startTranscriptEdit(at time: TimeInterval, text: String, in capture: Capture) {
    guard submitTranscriptEdit() else { return }
    transcriptDraft = text
    transcriptEdit = TranscriptEdit(capture: capture.id, time: time)
  }

  func cancelTranscriptEdit() {
    transcriptEdit = nil
    notices.clearOpenCorrection()
    // One about raw text that couldn't be put back.
    if case .cannotEditTranscript = notices.latest { notices.latest = nil }
  }

  /// Saves the open correction. Returns false when that fails, and keeps it open so the person's text
  /// isn't lost. Blank text is dropped: an empty entry would leave nothing to click.
  @discardableResult
  func finishTranscriptEdit() -> Bool {
    guard let edit = transcriptEdit else { return true }
    if let capture = captureToCorrect,
      let failure = saveTranscriptText(transcriptDraft, at: edit.time, in: capture)
    {
      notices.openCorrection = failure
      return false
    }
    cancelTranscriptEdit()
    return true
  }

  /// Saves the open correction for something the person asked for that can't happen without it. A
  /// failure shows its notice in front of any other, or nothing would say why nothing happened.
  @discardableResult
  func submitTranscriptEdit() -> Bool {
    if finishTranscriptEdit() { return true }
    notices.isCorrectionFirst = true
    return false
  }

  /// Like `submitTranscriptEdit`, for a quit. Also false while a notice is all that has the text of a
  /// closed correction, which then shows in front of any other.
  func submitCorrectionsBeforeQuit() -> Bool {
    guard submitTranscriptEdit() else { return false }
    notices.isCorrectionFirst = hasDroppedCorrection
    return !hasDroppedCorrection
  }

  /// Saves the correction that was open when a click outside its field began, with `notice` on screen.
  func finishTranscriptEdit(_ edit: TranscriptEdit, afterClickOver notice: Problem?) {
    // The click can have opened another line.
    guard transcriptEdit == edit else { return }
    let isDismissed = notices.openCorrection == nil
    // Or the notice that the click dismissed would come back at once.
    if !finishTranscriptEdit(), isDismissed, notices.openCorrection == notice {
      notices.clearOpenCorrection()
    }
  }

  /// The capture whose text the open correction changes. Nil when there is nothing to save.
  private var captureToCorrect: Capture? {
    guard let edit = transcriptEdit,
      !transcriptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    let corrected = Entry(time: edit.time, content: .transcript(text: transcriptDraft))
    return captures.first { $0.id == edit.capture && !$0.entries.contains(corrected) }
  }

  func restoreRawText(at time: TimeInterval, in capture: Capture) {
    guard let raw = rawText(at: time, in: capture) else { return }
    clearProblem()
    if let failure = saveTranscriptText(raw, at: time, in: capture) { problem = failure }
  }

  /// Nil when the capture has a correction that can't be saved, because the copy would miss it.
  func markdown(of capture: Capture) -> String? {
    finishRename()
    guard finishTranscriptEdit() || transcriptEdit?.capture != capture.id else {
      notices.isCorrectionFirst = true
      return nil
    }
    return captures.first { $0.id == capture.id }?.markdown(root: capture.folder)
  }

  /// Returns what went wrong, or nil once the text is saved.
  private func saveTranscriptText(_ text: String, at time: TimeInterval, in capture: Capture)
    -> Problem?
  {
    do {
      // `capture` can be from before the last change.
      let entries = try store.editTranscript(
        at: time, to: text, in: self.capture(capture.id) ?? capture)
      if let index = captures.firstIndex(where: { $0.id == capture.id }) {
        captures[index].entries = entries
      }
      return nil
    } catch {
      logger.error("Couldn't save corrected transcript text: \(error)")
      return .cannotEditTranscript(
        time: time, startedAt: capture.startedAt, SaveFailure(error))
    }
  }

  /// Called when the person starts something new. A correction that couldn't be saved is tried again,
  /// so its notice only goes away once it is saved.
  private func clearProblem() {
    problem = nil
    finishTranscriptEdit()
  }

  func addFiles(_ files: [URL]) async {
    guard let capture = additionTarget else {
      // The file panel stays open while a recording starts or Stop saves, and no capture is open then.
      problem = .cannotAddFiles(
        files.map { "“\($0.lastPathComponent)” couldn't be added, because no capture was open." })
      return
    }
    // The failures of a batch that ran alongside one still copying stay in the notice.
    if case .cannotAddFiles = notices.latest, !addingFiles.isEmpty {} else { problem = nil }
    finishTranscriptEdit()
    showRecording()
    // Read before copying, which can take a while.
    let time = timeOfNewEntry(in: capture)
    let batch = UUID()
    addingFiles[batch] = capture.id
    defer {
      addingFiles[batch] = nil
      discardLeftCaptures()
    }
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
    if failures.isEmpty { return }
    // Failures of batches that ended before this one started were cleared then.
    if case .cannotAddFiles(let earlier) = notices.latest { failures = earlier + failures }
    problem = .cannotAddFiles(failures)
  }

  /// Lets the person select a region of the screen, and adds it at the time this was called.
  /// Cancelling the selection adds nothing. Returns whether a screenshot was added.
  @discardableResult
  func takeScreenshot() async -> Bool {
    guard let capture = additionTarget else { return false }
    return await addScreenshot(at: timeOfNewEntry(in: capture)) { capture }
  }

  /// Like `takeScreenshot`, but the screenshot goes into a new capture, which opens.
  func takeScreenshotInNewCapture() async -> Bool {
    guard phase == .idle else { return false }
    let startedAt = Date.now
    var made: Capture.ID?
    let isAdded = await addScreenshot(at: 0) {
      // As in `startNewCapture`.
      if isListUnreadable { await reload() }
      let capture = try makeCapture(startedAt: startedAt)
      made = capture.id
      return capture
    }
    if isAdded {
      // Or the new capture would open behind the viewer.
      openScreenshot = nil
      selection = made
    }
    return isAdded
  }

  /// Asks for `target` only once there is a screenshot, so a cancelled one makes no capture.
  private func addScreenshot(at time: TimeInterval, to target: () async throws -> Capture) async
    -> Bool
  {
    guard !isTakingScreenshot else { return false }
    clearProblem()
    guard Permission.screenRecording.isGranted else {
      problem = .permissionRefused(.screenRecording)
      Permission.screenRecording.openSettings()
      return false
    }
    showRecording()
    isTakingScreenshot = true
    defer {
      isTakingScreenshot = false
      discardLeftCaptures()
    }
    // Its own folder, so the copy in the capture is named "Screenshot.png".
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let image = folder.appending(path: "Screenshot.png")
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
      try await selectRegion(into: image)
      // Escape cancels the selection, and then no image is written.
      guard FileManager.default.fileExists(atPath: image.path) else { return false }
      let capture = try await target()
      let content = try store.copyScreenshot(image, into: capture)
      do {
        try add(Entry(time: time, content: content), to: capture)
      } catch {
        store.removeCopy(content, from: capture)
        throw error
      }
      let changed = self.capture(capture.id) ?? capture
      feedback = Feedback(
        kind: .screenshot(
          in: recordingCapture?.id == changed.id ? nil : changed.excerpt.heading))
      return true
    } catch {
      logger.error("Couldn't add a screenshot: \(error)")
      problem = .cannotAddScreenshot(SaveFailure(error))
      return false
    }
  }

  /// Marks the current moment of the recording. Returns whether the star was added.
  @discardableResult
  func star() -> Bool {
    guard case .recording = phase, let capture = current?.capture else { return false }
    do {
      try add(Entry(time: timeOfNewEntry(in: capture), content: .star), to: capture)
      feedback = Feedback(kind: .starred)
      return true
    } catch {
      logger.error("Couldn't add a star: \(error)")
      problem = .cannotStar(SaveFailure(error))
      return false
    }
  }

  func showTakenHotkeys(byTheMac: [KeyCombination], byAnotherApp: [KeyCombination]) {
    problem = .hotkeysTaken(byTheMac: byTheMac, byAnotherApp: byAnotherApp)
  }

  /// Changes only a notice that is still shown: a dismissed one doesn't come back.
  func updateTakenHotkeys(byTheMac: [KeyCombination], byAnotherApp: [KeyCombination]) {
    guard case .hotkeysTaken = notices.latest else { return }
    notices.latest =
      byTheMac.isEmpty && byAnotherApp.isEmpty
      ? nil : .hotkeysTaken(byTheMac: byTheMac, byAnotherApp: byAnotherApp)
  }

  /// Returns false without a notice while another export of the same capture runs.
  func export(_ capture: Capture, to directory: URL) async -> Bool {
    guard !exporting.contains(capture.id) else { return false }
    problem = nil
    finishRename()
    guard finishTranscriptEdit() || transcriptEdit?.capture != capture.id else {
      notices.isCorrectionFirst = true
      return false
    }
    exporting.insert(capture.id)
    defer { exporting.remove(capture.id) }
    do {
      // Or the copy would miss live text that is on screen.
      if let waiting = pending.firstIndex(where: { $0.capture.id == capture.id && !$0.isSaved }) {
        do {
          _ = try savePending(at: waiting)
        } catch is CaptureStore.UnreadableEntries {
          // The text can't be saved, but `capture.md` can still have some of it.
          checkDamage(of: capture)
        }
      }
      while true {
        let copied = self.capture(capture.id)
        do {
          try await store.export(capture, to: directory)
          return true
        } catch {
          // A change saved during the copy, such as a correction, can make it fail.
          let current = self.capture(capture.id)
          guard current?.entries != copied?.entries || current?.name != copied?.name else {
            throw error
          }
        }
      }
    } catch {
      logger.error("Couldn't export a capture: \(error)")
      problem = .cannotExport(error.localizedDescription)
      return false
    }
  }

  /// Opens the capture's heading for editing. Does nothing when it is open, so the typed name stays.
  func startRename(of capture: Capture) {
    guard renaming != capture.id else { return }
    finishRename()
    openedName = capture.name ?? capture.excerpt.heading
    nameDraft = unsavedNames[capture.id] ?? openedName
    renaming = capture.id
  }

  func cancelRename() {
    closeNameField()
    discardLeftCaptures()
  }

  private func closeNameField() {
    if let renaming { unsavedNames[renaming] = nil }
    renaming = nil
    // It says that the typed name is still there.
    if unsavedNames.isEmpty, case .cannotRename = notices.latest { notices.latest = nil }
  }

  /// Saves the open name. An empty one brings back the automatic heading. Does nothing for a heading
  /// left as it was: only a name the person typed is saved.
  func finishRename() {
    guard let id = renaming else { return }
    closeNameField()
    defer { discardLeftCaptures() }
    guard nameDraft != openedName, let index = captures.firstIndex(where: { $0.id == id })
    else { return }
    let name = Capture.name(from: nameDraft)
    guard name != captures[index].name else { return }
    if case .cannotRename = notices.latest { notices.latest = nil }
    do {
      let waiting = pending.firstIndex { $0.capture.id == id }
      // Or `capture.md` could lose live text that only it holds.
      if let waiting { _ = try savePending(at: waiting) }
      captures[index].entries = try store.rename(captures[index], to: name)
      captures[index].name = name
      if let waiting { pending[waiting].capture.name = name }
    } catch {
      logger.error("Couldn't rename a capture: \(error)")
      unsavedNames[id] = nameDraft
      let isDamaged = !store.damagedFiles(in: captures[index].folder).isEmpty
      problem = .cannotRename(isDamaged ? .damagedFile : SaveFailure(error))
    }
  }

  /// Moves the capture's whole folder to the Trash, and lets go of the audio of one that waits for its
  /// final pass. Returns where the folder is now, or nil when it wasn't moved.
  @discardableResult
  func moveToTrash(_ id: Capture.ID) async -> URL? {
    problem = nil
    // A folder that moves during a copy cuts that copy off.
    waitingForTrash.insert(id)
    while !exporting.isEmpty || isAddingFiles(to: id) {
      try? await Task.sleep(for: .milliseconds(100))
    }
    waitingForTrash.remove(id)
    guard var capture = captures.first(where: { $0.id == id }) else { return nil }
    capture.draft = drafts[id, default: ""]
    let trashed: URL?
    do {
      trashed = try store.moveToTrash(capture)
    } catch {
      // Deleted in Finder, for example. One that was only renamed there stays.
      let isDeleted = try? capture.place.map { try store.isDeleted(capture, lastAt: $0) }
      guard isDeleted == true else {
        logger.error("Couldn't move a capture to the Trash: \(error)")
        problem = .cannotMoveToTrash(error.localizedDescription)
        return nil
      }
      trashed = nil
    }
    // Before the selection changes, which would try to save it.
    if transcriptEdit?.capture == id { cancelTranscriptEdit() }
    pending.removeAll { $0.capture.id == id }
    notices.clearUnsaved(id)
    drafts[id] = nil
    captures.removeAll { $0.id == id }
    if selection == id { selection = nil }
    return trashed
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

  /// While recording, the length of the audio, which the transcript's times come from too. A
  /// clock would run on while no audio arrives, after sleep or a microphone change.
  private func timeOfNewEntry(in capture: Capture) -> TimeInterval {
    current?.recorder.audio.duration ?? capture.endTime
  }

  private func add(_ entry: Entry, to capture: Capture) throws {
    // `capture` can be from before a long copy, and miss a name given since.
    let added = capture
    let capture = self.capture(added.id) ?? added
    // Stop can have given the ID to another capture meanwhile. A file has whole seconds.
    guard abs(capture.startedAt.timeIntervalSince(added.startedAt)) < 1 else {
      throw CaptureStore.OtherCapture()
    }
    // Or a quit would still ask about text that is saved below.
    let waiting = pending.firstIndex { $0.capture.id == capture.id }
    if let waiting {
      _ = try savePending(at: waiting)
    } else if let recording = current?.capture, recording.id == capture.id {
      try saveChunks(to: recording)
    }
    let entries = try store.add(entry, to: capture)
    if let waiting { pending[waiting].capture.entries = entries }
    if capture.id == current?.capture.id {
      current?.capture.entries = entries
    } else if let index = captures.firstIndex(where: { $0.id == capture.id }) {
      captures[index].entries = entries
    }
  }

  /// Returns all of the capture's entries.
  private func saveRecording(_ capture: Capture, duration: TimeInterval) throws -> [Entry] {
    try store.finish(capture, duration: duration)
    return try store.saveChunks(capture.entries.filter(\.isTranscript), to: capture)
  }

  /// Saves the live text and the length of a recording that waits for its final pass. Returns all of
  /// the capture's entries.
  private func savePending(at index: Int) throws -> [Entry] {
    // Or a quit after a failure here would neither warn nor try again.
    pending[index].isSaved = false
    let entries = try saveRecording(pending[index].capture, duration: pending[index].duration)
    pending[index].isSaved = true
    notices.clearUnsaved(pending[index].capture.id)
    return entries
  }

  /// Saves the live text of the current recording, and what was added to it.
  private func saveChunks(to recording: Capture) throws {
    try store.saveChunks(chunks, to: recording)
    hasSavedChunks = !chunks.isEmpty
    notices.clearUnsaved(recording.id)
  }

  /// Saves the live text as it changes, because it is all that a crash leaves of the recording.
  private func followSpeech(in id: Capture.ID, audio: RecordedAudio) async {
    do {
      try await speech.follow(audio) { [weak self] words in
        // Read again, because it holds what was added since.
        guard let self, let capture = current?.capture, capture.id == id else { return }
        chunks = .transcript(from: words)
        do {
          try saveChunks(to: capture)
        } catch {
          // The next update saves them all again.
          logger.error("Couldn't save the live chunks: \(error)")
          notices.showUnsaved(id, SaveFailure(error))
        }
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
    while let id = pending.last(where: { !$0.hasFailed })?.id {
      do {
        let transcript: [Entry]? = try await speech.use { recognizer in
          // Read here, or a capture deleted while the model loads would keep its audio in memory.
          guard let samples = pending.first(where: { $0.id == id })?.samples
          else { return nil }
          transcribing = id
          defer { transcribing = nil }
          let words = try await recognizer.transcribe(samples)
          // Files that change during an export's copy can make it fail.
          while !exporting.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
          return .transcript(from: words)
        }
        // Read again, for what was added during the pass. Nil once the capture is deleted.
        guard let transcript, let waiting = pending.first(where: { $0.id == id }) else { continue }
        if !waiting.isSaved { try store.finish(waiting.capture, duration: waiting.duration) }
        let entries = try store.saveTranscript(transcript, to: waiting.capture)
        if let index = captures.firstIndex(where: { $0.id == waiting.capture.id }) {
          captures[index].entries = entries
          captures[index].rawTranscript = transcript
        }
        pending.removeAll { $0.id == id }
        notices.clearUnsaved(waiting.capture.id)
        checkDamage(of: waiting.capture)
      } catch is SpeechModel.LoadFailure {
        return
      } catch is CancellationError {
        return
      } catch {
        logger.error("A final pass failed: \(error)")
        guard let index = pending.firstIndex(where: { $0.id == id }) else { continue }
        pending[index].hasFailed = true
        let capture = pending[index].capture
        if error is CaptureStore.OtherCapture { notices.showUnsaved(capture.id, .otherCapture) }
        dropDeletedRecordings()
        checkDamage(of: capture)
      }
    }
  }

  /// Looks again at the captures that wait for their final pass. The pass looks too, but it
  /// can't run while the model doesn't load.
  func checkPendingFiles() {
    dropDeletedRecordings()
    for transcript in pending { checkDamage(of: transcript.capture) }
  }

  /// Lets go of the audio of recordings whose folder was deleted in Finder. Their transcript can't be
  /// saved, and every quit would ask about them. A folder that can come back drops nothing: one that was
  /// renamed, or whose captures folder is away.
  private func dropDeletedRecordings() {
    guard !pending.isEmpty else { return }
    do {
      for index in pending.indices {
        // Fails while the folder is away, and the last place then still counts.
        if let place = try? store.place(of: pending[index].capture) { pending[index].place = place }
      }
      let deleted = try pending.filter { try store.isDeleted($0.capture, lastAt: $0.place) }
        .map(\.capture.id)
      guard !deleted.isEmpty else { return }
      pending.removeAll { deleted.contains($0.capture.id) }
      for id in deleted { notices.clearUnsaved(id) }
    } catch {
      logger.error("Couldn't look for deleted recordings: \(error)")
    }
  }

  /// A person can repair or damage a file, or make a folder that couldn't be written to writable again,
  /// while the capture waits for its final pass.
  private func checkDamage(of capture: Capture) {
    guard let index = captures.firstIndex(where: { $0.id == capture.id }) else { return }
    let wasDamaged = !captures[index].damagedFiles.isEmpty
    captures[index].damagedFiles = store.damagedFiles(in: capture.folder)
    guard captures[index].damagedFiles.isEmpty,
      let waiting = pending.firstIndex(where: { $0.capture.id == capture.id }),
      wasDamaged || !pending[waiting].isSaved
    else { return }
    // The restored file can be older than the recording's live text.
    do {
      captures[index].entries = try savePending(at: waiting)
    } catch {
      logger.error("Couldn't save a waiting capture: \(error)")
      notices.showUnsaved(capture.id, SaveFailure(error))
    }
  }

  /// Returns once the first audio has arrived.
  private func startRecording() async throws -> any Recording {
    let recording = try await microphone.start()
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
    var hasWarned = false
    do {
      for try await level in recorder.levels {
        levels = (levels + [level]).suffix(Self.levelCount)
        recordedTime = recorder.audio.duration
        // Not the level, which is also 0 while the person is only quiet.
        if recorder.audio.hasSound {
          // Only then, or every level would update the views that show a notice.
          if notices.silentMicrophone != nil { notices.silentMicrophone = nil }
        } else if !hasWarned, recordedTime >= Self.silenceLimit {
          hasWarned = true
          notices.showSilentMicrophone(input: microphone.inputName)
        }
      }
    } catch {
      logger.error("Recording was interrupted: \(error)")
      problem = .recordingInterrupted
      await stop()
    }
  }

  private func reload() async {
    // Before the read, because a final pass can end during it.
    let waiting = Set(pending.map(\.capture.id))
    do {
      let saved = try await store.captures()
      // The list can hold text that isn't on disk. The read can also finish a transcript that was saved
      // only halfway, and that one replaces the live text. A finished capture can be damaged since.
      let listed = saved.map { capture in
        let isOnDisk =
          waiting.contains(capture.id)
          ? capture.rawTranscript != nil : !capture.damagedFiles.isEmpty
        return isOnDisk ? capture : captures.first { $0.id == capture.id } ?? capture
      }
      // The folder of a recording that still waits can be away, and only the list offers a retry.
      let missing = Set(pending.map(\.capture.id)).subtracting(saved.map(\.id))
      list(listed + captures.filter { missing.contains($0.id) })
      for capture in saved where !capture.draft.isEmpty && drafts[capture.id] == nil {
        drafts[capture.id] = capture.draft
      }
      isListUnreadable = false
    } catch {
      logger.error("Couldn't read the captures folder: \(error)")
      problem = .cannotReadCaptures
      isListUnreadable = true
    }
  }
}
