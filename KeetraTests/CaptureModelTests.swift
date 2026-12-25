import Foundation
import Testing

@testable import Keetra

@MainActor
struct CaptureModelTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))

  @Test func aLaunchRemovesACopyThatWasCutOff() async throws {
    let copying = store.root.appending(path: ".copying")
    try FileManager.default.createDirectory(
      at: copying.appending(path: "cut-off"), withIntermediateDirectories: true)

    await model(FakeRecognizer()).load()

    #expect(try FileManager.default.contentsOfDirectory(atPath: copying.path).isEmpty)
  }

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

  @Test func batchesThatOverlapKeepEachOthersFailures() async throws {
    let model = try await modelWithOpenCapture()

    let first = Task { await model.addFiles([URL(filePath: "/missing-one.txt")]) }
    let second = Task { await model.addFiles([URL(filePath: "/missing-two.txt")]) }
    await first.value
    await second.value

    guard case .cannotAddFiles(let reasons) = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(reasons.count == 2)
  }

  @Test func aNewBatchKeepsTheFailuresShownWhileAnotherStillCopies() async throws {
    let model = try await modelWithOpenCapture()
    let long = Task {
      await model.addFiles((0..<500).map { URL(filePath: "/missing-\($0).txt") })
    }
    await model.addFiles([URL(filePath: "/unreadable.txt")])
    let id = try #require(model.selection)
    try #require(model.isAddingFiles(to: id))

    await model.addFiles([URL(filePath: "/third.txt")])
    try #require(model.isAddingFiles(to: id))
    await long.value
    #expect(!model.isAddingFiles(to: id))

    guard case .cannotAddFiles(let reasons) = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(reasons.count == 502)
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

  @Test(arguments: [[], [Hotkey.star.defaultKeys]])
  func aHotkeyThatIsFreeAgainLeavesTheNotice(byTheMac: [KeyCombination]) {
    let model = model(FakeRecognizer())
    let record = Hotkey.record.defaultKeys
    model.showTakenHotkeys(
      byTheMac: byTheMac, byAnotherApp: [record, Hotkey.screenshot.defaultKeys])

    model.updateTakenHotkeys(byTheMac: byTheMac, byAnotherApp: [record])
    #expect(model.problem == .hotkeysTaken(byTheMac: byTheMac, byAnotherApp: [record]))

    model.updateTakenHotkeys(byTheMac: byTheMac, byAnotherApp: [])
    #expect(
      model.problem
        == (byTheMac.isEmpty ? nil : .hotkeysTaken(byTheMac: byTheMac, byAnotherApp: [])))
  }

  @Test func aDismissedHotkeyNoticeStaysAway() {
    let model = model(FakeRecognizer())
    let record = Hotkey.record.defaultKeys
    model.showTakenHotkeys(byTheMac: [], byAnotherApp: [record, Hotkey.screenshot.defaultKeys])
    model.dismissProblem()

    model.updateTakenHotkeys(byTheMac: [], byAnotherApp: [record])

    #expect(model.problem == nil)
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

  @Test func aSilentMicrophoneIsNamedUntilSoundArrives() async throws {
    let microphone = try MutedMicrophone()
    let model = model(FakeRecognizer(), microphone: microphone)
    await model.load()
    let recording = Task { await model.record() }
    let notice = CaptureModel.Problem.silentMicrophone(input: "Desk")

    try await microphone.recording.send(seconds: 9)
    while model.recordedTime < 9 { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.problem == nil)
    try await microphone.recording.send(seconds: 1)
    while model.problem != notice { try await Task.sleep(for: .milliseconds(5)) }

    // The microphone is still silent after that.
    #expect(model.addNote("a") && model.problem == notice)
    try await microphone.recording.send(seconds: 1, amplitude: 0.5)
    while model.problem != nil { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.isRecording)

    try await microphone.recording.send(seconds: 11)
    while model.recordedTime < 22 { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.problem == nil)
    await model.stop()
    await recording.value
  }

  @Test func aQuietPersonIsNotToldThatTheMicrophoneIsSilent() async throws {
    let microphone = try MutedMicrophone()
    let model = model(FakeRecognizer(), microphone: microphone)
    await model.load()
    let recording = Task { await model.record() }

    // About -51 dB, where the level bars show nothing.
    try await microphone.recording.send(seconds: 11, amplitude: 0.004)
    while model.recordedTime < 11 { try await Task.sleep(for: .milliseconds(5)) }

    #expect(model.levels.allSatisfy { $0 == 0 } && model.problem == nil)
    await model.stop()
    await recording.value
  }

  @Test func aNoticeAboutASilentMicrophoneStaysAwayOnceDismissedAndEndsWithTheRecording()
    async throws
  {
    for isDismissed in [true, false] {
      let microphone = try MutedMicrophone()
      let model = model(FakeRecognizer(), microphone: microphone)
      await model.load()
      let recording = Task { await model.record() }
      try await microphone.recording.send(seconds: 11)
      while model.problem == nil { try await Task.sleep(for: .milliseconds(5)) }

      if isDismissed {
        model.dismissProblem()
        try await microphone.recording.send(seconds: 2)
        while model.recordedTime < 13 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.problem == nil)
      }
      await model.stop()
      await recording.value
      #expect(model.problem == nil)
    }
  }

  /// A quit during the start would leave whatever is on disk then.
  @Test func nothingIsOnDiskWhileTheMicrophoneStarts() async throws {
    let microphone = try WatchedMicrophone(store: store)
    let model = model(FakeRecognizer(), microphone: microphone)
    await model.load()

    try await recordCapture(with: model)

    #expect(await microphone.capturesAtStart == 0)
    #expect(model.captures.count == 1)
  }

  @Test func theMicrophoneStopsWhenTheCaptureCannotBeCreated() async throws {
    let microphone = try WatchedMicrophone(store: store)
    let model = model(FakeRecognizer(), microphone: microphone)
    await model.load()
    try setWritable(false, store.root)
    defer { try? setWritable(true, store.root) }

    await model.record()

    #expect(model.problem == .cannotStart && model.phase == .idle)
    #expect(await microphone.recording.isStopped)
  }

  @Test func aNoteThatCannotBeSavedIsReported() async throws {
    let model = try await modelWithOpenCapture()
    #expect(model.addNote("a"))
    try FileManager.default.removeItem(at: store.root)

    #expect(!model.addNote("b"))
    #expect(model.problem == .cannotAddNote(.cannotWrite))
    #expect(model.selectedCapture?.entries.count == 1)
  }

  @Test func whatADamagedFileStopsIsNotBlamedOnTheDisk() async throws {
    let (model, capture) = try await modelWithTranscript()
    try FileManager.default.removeItem(at: capture.folder.appending(path: "entries.json"))
    correct(capture, in: model)
    #expect(!model.finishTranscriptEdit())
    #expect(
      model.problem
        == .cannotEditTranscript(time: 1, startedAt: capture.startedAt, .damagedFile))
    model.cancelTranscriptEdit()

    #expect(!model.addNote("a"))
    #expect(model.problem == .cannotAddNote(.damagedFile))

    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    try Data("cut short".utf8).write(to: folder.appending(path: "entries.json"))
    model.star()
    #expect(model.problem == .cannotStar(.damagedFile))
    await model.stop()
    await recording.value
  }

  @Test(arguments: ["capture.json", "entries.json"])
  func nothingIsAddedToADamagedCapture(file: String) async throws {
    let capture = try store.create(startedAt: .now)
    try Data("cut short".utf8).write(to: capture.folder.appending(path: file))
    let before = try contents(of: capture.folder)
    let model = model(FakeRecognizer())
    await model.load()
    model.selection = capture.id

    #expect(model.selectedCapture != nil)
    #expect(model.additionTarget == nil)
    #expect(!model.addNote("a"))
    #expect(try contents(of: capture.folder) == before)
  }

  @Test func aRetryAfterARepairClearsTheDamage() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    let entries = try #require(model.recordingCapture).folder.appending(path: "entries.json")
    let saved = try Data(contentsOf: entries)
    try Data("cut short".utf8).write(to: entries)

    await model.stop()
    await recording.value
    #expect(model.captures.first?.damagedFiles == [.entries])
    #expect(try String(contentsOf: entries, encoding: .utf8) == "cut short")

    try saved.write(to: entries)
    await model.retryTranscripts()
    #expect(model.captures.first?.damagedFiles == [])
    #expect(model.captures.first?.entries == [final])
  }

  @Test(arguments: [false, true])
  func aRetryWhileTheDamagedFileIsGoneKeepsTheMarkdown(afterAnotherRecording: Bool) async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.addNote("a"))
    let folder = try #require(model.recordingCapture).folder
    let entries = folder.appending(path: "entries.json")
    let markdown = try Data(contentsOf: folder.appending(path: "capture.md"))
    try Data("cut short".utf8).write(to: entries)
    await model.stop()
    await recording.value

    try FileManager.default.removeItem(at: entries)
    if afterAnotherRecording { try await recordCapture(with: model) }
    await model.retryTranscripts()

    let capture = try #require(model.captures.first { $0.id == folder.lastPathComponent })
    #expect(capture.damagedFiles == [.entries])
    #expect(model.quitRisk == .unsavedText)
    #expect(try Data(contentsOf: folder.appending(path: "capture.md")) == markdown)
  }

  @Test func aRepairOfOneFileKeepsTheCaptureDamagedByTheOther() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    let entries = folder.appending(path: "entries.json")
    let saved = try Data(contentsOf: entries)
    try Data("cut short".utf8).write(to: entries)
    // A folder, because Stop would write over a damaged file.
    let metadata = folder.appending(path: "capture.json")
    try FileManager.default.removeItem(at: metadata)
    try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: false)
    await model.stop()
    await recording.value

    #expect(model.captures.first?.damagedFiles == [.entries, .metadata])

    try saved.write(to: entries)
    await model.retryTranscripts()
    #expect(model.captures.first?.damagedFiles == [.metadata])
    #expect(model.selectedCapture != nil && model.additionTarget == nil)

    try FileManager.default.removeItem(at: metadata)
    await model.retryTranscripts()
    let capture = try #require(model.captures.first)
    #expect(capture.damagedFiles == [] && capture.entries == [final])
    let markdown = try String(contentsOf: folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(markdown == capture.markdown())
  }

  @Test func aCaptureDamagedWhileRecordingIsMarkedBeforeAModelLoads() async throws {
    let model = model(
      FakeRecognizer(isDownloaded: false, failingLoads: 100), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    try Data("cut short".utf8).write(to: folder.appending(path: "entries.json"))

    await model.stop()
    await recording.value

    let capture = try #require(model.selectedCapture)
    #expect(model.transcriptStep(of: capture) == .waitingForModel)
    #expect(capture.damagedFiles == [.entries] && model.additionTarget == nil)
    // The HUD shows only this, not the capture.
    #expect(model.problem == .cannotSave(.damagedFile))

    try Data("[]".utf8).write(to: folder.appending(path: "entries.json"))
    await model.retryTranscripts()

    #expect(model.speech.status == .failed)
    #expect(model.captures.first?.damagedFiles == [] && model.additionTarget != nil)
    #expect(model.problem == nil && model.quitRisk == .finalTranscript)
  }

  @Test func aRepairWithAnOlderFileKeepsTheLiveText() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    let entries = folder.appending(path: "entries.json")
    try Data("cut short".utf8).write(to: entries)
    await model.stop()
    await recording.value
    let note = Entry(time: 0.5, content: .note(text: "a"))
    try JSONEncoder().encode([note]).write(to: entries)

    model.checkPendingFiles()

    #expect(model.captures.first?.damagedFiles == [])
    #expect(model.captures.first?.entries == [live, note])
    #expect(try await store.captures().first?.entries == [live, note])
  }

  @Test(arguments: [false, true])
  func aRepairWithAnOlderFileKeepsNotesAndStars(runsFinalPass: Bool) async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    let entries = folder.appending(path: "entries.json")
    model.star()
    let backup = try Data(contentsOf: entries)
    #expect(model.addNote("a"))
    model.star()
    try FileManager.default.removeItem(at: entries)
    await model.stop()
    await recording.value
    try backup.write(to: entries)

    if runsFinalPass { await model.retryTranscripts() } else { model.checkPendingFiles() }

    let kept = try #require(model.captures.first).entries
    #expect(Set(kept.filter(\.isTranscript).map(\.time)) == [runsFinalPass ? 1 : 0])
    #expect(kept.count { $0.content == .star } == 2)
    #expect(kept.count { $0.content == .note(text: "a") } == 1)
    let saved = try #require(try await store.captures().first)
    #expect(saved.entries == kept)
    let markdown = try String(contentsOf: folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(markdown == saved.markdown())
  }

  @Test func anOlderFileRestoredDuringARecordingKeepsItsNotes() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.levels.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    #expect(model.addNote("a"))
    try Data("[]".utf8).write(to: folder.appending(path: "entries.json"))
    await recognizer.releaseLiveText()
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    #expect(
      try await store.captures().first?.entries.map(\.content) == [
        live.content, .note(text: "a"),
      ])

    await model.stop()
    await recording.value
  }

  @Test func aSecondDamageIsNoticedAndRepaired() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let entries = try #require(model.captures.first).folder.appending(path: "entries.json")
    #expect(model.addNote("a"))

    try Data("cut short".utf8).write(to: entries)
    model.checkPendingFiles()
    #expect(model.captures.first?.damagedFiles == [.entries])

    try Data("[]".utf8).write(to: entries)
    model.checkPendingFiles()
    #expect(model.captures.first?.damagedFiles == [])
    #expect(
      try await store.captures().first?.entries.map(\.content) == [
        live.content, .note(text: "a"),
      ])

    // Restored without Keetra having seen the damage.
    try Data("[]".utf8).write(to: entries)
    #expect(model.addNote("b"))
    #expect(
      model.captures.first?.entries.map(\.content) == [
        live.content, .note(text: "a"), .note(text: "b"),
      ])
  }

  @Test func aNoteAddedDuringAFileCopySurvivesAnOlderFile() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    let recorded = try #require(model.recordingCapture)
    let entries = recorded.folder.appending(path: "entries.json")
    let backup = try Data(contentsOf: entries)
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)

    let copying = Task { await model.addFiles([file]) }
    while !model.isAddingFiles(to: recorded.id) { await Task.yield() }
    #expect(model.addNote("a"))
    try backup.write(to: entries)
    await copying.value

    let kept = try #require(model.recordingCapture).entries
    #expect(kept.contains { $0.content == .note(text: "a") } && kept.count == 3)
    #expect(try await store.captures().first?.entries == kept)
    await model.stop()
    await recording.value
  }

  @Test(arguments: [0, 1, 2])
  func anOlderFileRestoredInAFinishedCaptureKeepsNewerNotesAndText(change: Int) async throws {
    let (model, capture) = try await modelWithTranscript()
    let entries = capture.folder.appending(path: "entries.json")
    let backup = try Data(contentsOf: entries)
    #expect(model.addNote("a"))
    correct(capture, in: model)
    #expect(model.finishTranscriptEdit())
    try backup.write(to: entries)
    var expected = [corrected.content, .note(text: "a")]

    switch change {
    case 0:
      #expect(model.addNote("b"))
      expected.append(.note(text: "b"))
    case 1:
      model.restoreRawText(at: 1, in: capture)
      expected[0] = final.content
    default:
      model.startRename(of: capture)
      model.nameDraft = "Named"
      model.finishRename()
    }

    // Not in order, because the note and the text have the same time.
    let kept = try #require(model.captures.first).entries
    #expect(kept.count == expected.count)
    #expect(expected.allSatisfy { content in kept.contains { $0.content == content } })
    #expect(try await store.captures().first?.entries == kept)
  }

  @Test func aQuitKeepsNotesThatAnOlderFileMissesInAWaitingCapture() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let entries = try #require(model.captures.first).folder.appending(path: "entries.json")
    let backup = try Data(contentsOf: entries)
    #expect(model.addNote("a"))
    try backup.write(to: entries)

    model.saveBeforeQuit()

    #expect(
      try await store.captures().first?.entries.map(\.content) == [
        live.content, .note(text: "a"),
      ])
  }

  @Test func aRepairThatCannotBeSavedIsUnsavedUntilAQuitSavesIt() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let folder = try #require(model.captures.first).folder
    let entries = folder.appending(path: "entries.json")
    try Data("cut short".utf8).write(to: entries)
    model.checkPendingFiles()
    try Data("[]".utf8).write(to: entries)
    try setWritable(false, folder)

    model.checkPendingFiles()
    try setWritable(true, folder)

    #expect(model.quitRisk == .unsavedText)
    model.saveBeforeQuit()
    #expect(try await store.captures().first?.entries == [live])
  }

  @Test func stopKeepsDamagedCapturesListed() async throws {
    let damaged = try store.create(startedAt: .now)
    try Data("cut short".utf8).write(to: damaged.folder.appending(path: "capture.json"))
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()

    try await recordCapture(with: model)

    #expect(model.captures.count == 2)
    #expect(model.captures.first { $0.id == damaged.id }?.damagedFiles == [.metadata])
  }

  @Test func theFinalPassRunsFromMemoryAndNoAudioIsWritten() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.recordingCapture?.entries != [live] { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    let text = ["capture.json", "capture.md", "entries.json"]
    #expect(try contents(of: folder) == text)
    #expect(model.quitRisk == .endOfRecording)

    await model.stop()
    await recording.value

    #expect(model.captures.first?.entries == [final])
    #expect(try #require(model.captures.first?.duration) > 0.9)
    #expect(model.quitRisk == nil)
    #expect(try contents(of: folder) == text + ["transcript.json"])
  }

  /// A clock would show less here, because the audio arrives faster than it plays.
  @Test func theTimerShowsTheTimeANewNoteGets() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.levels.isEmpty { try await Task.sleep(for: .milliseconds(5)) }

    #expect(model.addNote("a"))

    #expect(model.recordedTime > 0.9)
    let note = model.recordingCapture?.entries.first { $0.content == .note(text: "a") }
    #expect(note?.time == model.recordedTime)
    await model.stop()
    await recording.value
  }

  @Test func theLiveTextSurvivesACrash() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.recordingCapture?.entries != [live] { try await Task.sleep(for: .milliseconds(5)) }

    let next = self.model(FakeRecognizer())
    await next.load()

    #expect(next.captures.map(\.entries) == [[live]])
    #expect(next.problem == nil)
    await model.stop()
    await recording.value
  }

  @Test func liveTextThatCannotBeSavedIsReportedAndNotCalledKept() async throws {
    let recognizer = FakeRecognizer(holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    }

    await recognizer.releaseLiveText()
    while model.recordingCapture?.entries != [live] { try await Task.sleep(for: .milliseconds(5)) }

    #expect(model.problem == .cannotSave(.cannotWrite))
    #expect(model.quitRisk == .wholeRecording)
    await model.stop()
    await recording.value
  }

  @Test func stopSavesLiveTextThatCouldNotBeSavedBefore() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    try setWritable(false, folder)
    await recognizer.releaseLiveText()
    while model.recordingCapture?.entries != [live] { try await Task.sleep(for: .milliseconds(5)) }
    try setWritable(true, folder)

    await model.stop()
    await recording.value

    #expect(try await store.captures().map(\.entries) == [[live]])
    #expect(model.problem == nil)
  }

  @Test func theNoticeAboutAnUnsavedCaptureComesBackUntilItIsSaved() async throws {
    let recognizer = FakeRecognizer(holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    let notice = CaptureModel.Problem.cannotSave(.cannotWrite)

    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.problem == notice)
    model.showTakenHotkeys(byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys])
    #expect(model.problem != notice)
    model.dismissProblem()
    #expect(model.problem == notice)
    await model.stop()
    await recording.value
    #expect(model.problem == notice)

    await model.retryTranscripts()
    #expect(model.problem == nil)
  }

  @Test func aDismissedNoticeAboutAnUnsavedCaptureStaysAwayForThatCapture() async throws {
    let recognizer = FakeRecognizer(holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    model.dismissProblem()

    try await recordCapture(with: model)
    model.showTakenHotkeys(byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys])
    model.dismissProblem()
    #expect(model.problem == nil && model.quitRisk == .unsavedText)

    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    #expect(model.problem == .cannotSave(.cannotWrite))
  }

  @Test func anUnsavedCaptureIsSavedOnceItsFolderCanBeWrittenTo() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    #expect(model.problem == .cannotSave(.cannotWrite))

    model.checkPendingFiles()

    #expect(model.problem == nil && model.quitRisk == .finalTranscript)
    #expect(try await store.captures().first?.entries == [live])
  }

  @Test func theFinalPassSavesALengthThatStopCouldNot() async throws {
    let recognizer = FakeRecognizer(holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    let folder = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    #expect(model.problem == .cannotSave(.cannotWrite))
    #expect(try await store.captures().map(\.duration) == [nil])

    await model.retryTranscripts()

    let saved = try #require(try await store.captures().first)
    #expect(saved.folder.lastPathComponent == folder.lastPathComponent)
    #expect(try #require(saved.duration) > 0.9)
    #expect(saved.entries == [final])
    #expect(model.problem == nil)
  }

  @Test func quittingWarnsThatTextStopCouldNotSaveCanBeLost() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    #expect(model.quitRisk == .unsavedText)

    #expect(model.addNote("a"))

    #expect(model.quitRisk == .finalTranscript)
  }

  @Test func aRecordingIsSavedAlsoWhileAnEarlierOneIsNot() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    #expect(!model.isLastRecordingSaved)

    try await recordCapture(with: model)

    #expect(model.quitRisk == .unsavedText)
    #expect(model.isLastRecordingSaved)
  }

  @Test func stopRemovesCapturesDeletedInFinder() async throws {
    let deleted = try store.create(startedAt: .now)
    let kept = try store.create(startedAt: .now)
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let pending = try #require(model.selectedCapture)
    try FileManager.default.removeItem(at: deleted.folder)
    try FileManager.default.removeItem(at: pending.folder)

    try await recordCapture(with: model)

    let stopped = try #require(model.selection)
    #expect(Set(model.captures.map(\.id)) == [kept.id, stopped])
    #expect(model.quitRisk == nil)
  }

  @Test func stopKeepsACaptureRenamedInFinder() async throws {
    let (model, capture) = try await modelWithTranscript()
    let renamed = store.root.appending(path: "Renamed in Finder")
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    correct(capture, in: model)
    try FileManager.default.moveItem(at: capture.folder, to: renamed)

    await model.stop()
    await recording.value

    #expect(model.captures.count == 2)
    // Stop opens the new capture, which saves the correction.
    #expect(model.transcriptEdit == nil && model.problem == nil)
    let listed = try #require(model.captures.first { $0.id == "Renamed in Finder" })
    #expect(listed.entries == [corrected] && listed.rawTranscript == [final])
    model.selection = listed.id
    #expect(model.addNote("a"))
    #expect(try contents(of: renamed).contains("capture.md"))
    #expect(try await store.captures().first { $0.id == listed.id }?.entries.count == 2)
  }

  @Test(arguments: [false, true])
  func aQuitDoesNotAskAboutARecordingWhoseFolderWasDeleted(isSaved: Bool) async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: !isSaved)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    if isSaved {
      try await recordCapture(with: model)
    } else {
      _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    }
    let capture = try #require(model.captures.first)
    // The check would save the unsaved one.
    if isSaved { model.checkPendingFiles() }
    #expect(model.quitRisk == (isSaved ? .finalTranscript : .unsavedText))
    try FileManager.default.removeItem(at: capture.folder)

    model.checkPendingFiles()

    #expect(model.quitRisk == nil && model.problem == nil)
    #expect(model.transcriptStep(of: capture) == nil)
  }

  @Test func aFolderDeletedDuringTheRecordingLeavesNothingPending() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    try FileManager.default.removeItem(at: try #require(model.recordingCapture).folder)

    await model.stop()
    await recording.value

    #expect(model.quitRisk == nil && model.problem == .cannotSave(.cannotWrite))
    #expect(!model.isLastRecordingSaved)
    // The text can still be copied.
    #expect(model.selectedCapture?.entries == [live])
  }

  @Test func aRecordingStaysPendingWhileTheCapturesFolderCannotBeRead() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let moved = store.root.deletingLastPathComponent().appending(path: "Moved")
    try FileManager.default.moveItem(at: store.root, to: moved)

    model.checkPendingFiles()
    #expect(model.quitRisk != nil)

    try FileManager.default.moveItem(at: moved, to: store.root)
    await model.retryTranscripts()
    #expect(model.captures.first?.entries == [final])
  }

  @Test(arguments: [false, true])
  func aRecordingStaysPendingWhenAnotherOneMakesANewCapturesFolder(isSaved: Bool) async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: !isSaved)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    if isSaved {
      try await recordCapture(with: model)
    } else {
      _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    }
    let waiting = try #require(model.captures.first)
    let moved = store.root.deletingLastPathComponent().appending(path: "Moved")
    try FileManager.default.moveItem(at: store.root, to: moved)

    try await recordCapture(with: model)
    model.checkPendingFiles()

    #expect(model.quitRisk == (isSaved ? .finalTranscript : .unsavedText))
    #expect(model.captures.contains { $0.id == waiting.id })

    try FileManager.default.moveItem(
      at: moved.appending(path: waiting.folder.lastPathComponent), to: waiting.folder)
    await model.retryTranscripts()
    #expect(model.quitRisk == nil)
    let saved = try #require(try await store.captures().first { $0.id == waiting.id })
    #expect(saved.entries == [final])
    #expect(try #require(saved.duration) > 0.9)
  }

  @Test func aFolderPutBackInANewCapturesFolderCanBeDeleted() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let waiting = try #require(model.captures.first)
    let moved = store.root.deletingLastPathComponent().appending(path: "Moved")
    try FileManager.default.moveItem(at: store.root, to: moved)
    try await recordCapture(with: model)
    try FileManager.default.moveItem(
      at: moved.appending(path: waiting.folder.lastPathComponent), to: waiting.folder)
    model.checkPendingFiles()
    #expect(model.quitRisk == .finalTranscript)
    try FileManager.default.removeItem(at: waiting.folder)

    model.checkPendingFiles()

    #expect(model.quitRisk == nil)
  }

  @Test func aRecordingWhoseFolderIsRenamedStaysPending() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let waiting = try #require(model.captures.first)
    let renamed = store.root.appending(path: "Interview")
    try FileManager.default.moveItem(at: waiting.folder, to: renamed)

    model.checkPendingFiles()
    #expect(model.quitRisk == .finalTranscript)
    try await recordCapture(with: model)
    #expect(model.quitRisk == .finalTranscript)
    #expect(model.captures.contains { $0.id == waiting.id })

    try FileManager.default.moveItem(at: renamed, to: waiting.folder)
    await model.retryTranscripts()
    #expect(model.captures.first { $0.id == waiting.id }?.entries == [final])
    #expect(model.quitRisk == nil)
  }

  @Test func aQuitDoesNotAskAboutARenamedFolderOnceItIsDeleted() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let renamed = store.root.appending(path: "Interview")
    try FileManager.default.moveItem(at: try #require(model.captures.first).folder, to: renamed)
    model.checkPendingFiles()
    #expect(model.quitRisk == .finalTranscript)
    try FileManager.default.removeItem(at: renamed)

    model.checkPendingFiles()

    #expect(model.quitRisk == nil)
  }

  @Test func aNoteKeepsTheLiveTextThatStopCouldNotSave() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)

    #expect(model.addNote("a"))

    let entries = try #require(model.selectedCapture).entries
    #expect(entries.map(\.content) == [live.content, .note(text: "a")])
    let saved = try #require(try await store.captures().first)
    #expect(saved.entries == entries)
    #expect(try #require(saved.duration) > 0.9)
  }

  @Test func aCaptureThatStopCannotSaveIsShownWholeAfterAnUnreadableList() async throws {
    try FileManager.default.createDirectory(
      at: store.root.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: store.root)
    let recognizer = FakeRecognizer(holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    #expect(model.isListUnreadable)
    try FileManager.default.removeItem(at: store.root)
    let other = try store.create(startedAt: .now)

    let folder = try await recordCaptureThatStopCannotSave(with: model, recognizer)

    #expect(Set(model.captures.map(\.id)) == [other.id, folder.lastPathComponent])
    #expect(model.selectedCapture?.entries == [live])
    #expect(try #require(model.selectedCapture?.duration) > 0.9)
    await model.retryTranscripts()
    #expect(model.selectedCapture?.entries == [final])
    #expect(try #require(model.selectedCapture?.duration) > 0.9)
  }

  @Test func anEarlierUnsavedCaptureKeepsItsLiveTextAfterAnUnreadableList() async throws {
    try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
    // Can be written to, but not listed.
    try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: store.root.path)
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    let folder = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    #expect(model.isListUnreadable)
    try setWritable(true, store.root)

    try await recordCapture(with: model)

    #expect(!model.isListUnreadable && model.captures.count == 2)
    let earlier = try #require(model.captures.first { $0.id == folder.lastPathComponent })
    #expect(earlier.entries == [live])
    #expect(try #require(earlier.duration) > 0.9)
  }

  @Test func aWaitingCaptureStaysListedWhenTheFirstReadableListMissesIt() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = try await modelWithUnreadableList(recognizer)
    let folder = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    try setListable(true)
    let moved = store.root.deletingLastPathComponent().appending(path: "Moved")
    try FileManager.default.moveItem(at: store.root, to: moved)

    try await recordCapture(with: model)

    #expect(!model.isListUnreadable)
    let waiting = try #require(model.captures.first { $0.id == folder.lastPathComponent })
    #expect(waiting.entries == [live] && model.transcriptStep(of: waiting) == .failed)

    try FileManager.default.moveItem(
      at: moved.appending(path: folder.lastPathComponent), to: folder)
    await model.retryTranscripts()
    #expect(model.captures.first { $0.id == waiting.id }?.entries == [final])
    #expect(model.quitRisk == nil)
  }

  @Test(arguments: [false, true])
  func aDeletedCaptureLeavesTheFirstReadableList(isFinished: Bool) async throws {
    let model = try await modelWithUnreadableList(FakeRecognizer(failingPasses: isFinished ? 0 : 1))
    try await recordCapture(with: model)
    let deleted = try #require(model.selectedCapture)
    #expect((model.transcriptStep(of: deleted) == nil) == isFinished)
    try setListable(true)
    try FileManager.default.removeItem(at: deleted.folder)

    try await recordCapture(with: model)

    #expect(!model.isListUnreadable)
    #expect(model.captures.map(\.id) == [model.selection])
    #expect(model.quitRisk == nil)
  }

  @Test func anExportHoldsTheLiveTextThatStopCouldNotSave() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    let folder = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    let capture = try #require(model.captures.first)
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    try setWritable(false, folder)
    #expect(await !model.export(capture, to: directory))
    try setWritable(true, folder)
    guard case .cannotExport = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(try contents(of: directory).isEmpty)

    #expect(await model.export(capture, to: directory))
    let exported = try #require(try await CaptureStore(root: directory).captures().first)
    #expect(exported.entries == [live])
    #expect(try #require(exported.duration) > 0.9)
    #expect(model.quitRisk == .finalTranscript)
  }

  @Test(arguments: [false, true])
  func anUnsavedCaptureWithDamagedEntriesIsExportedAsItIs(isNoticed: Bool) async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    let folder = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    try Data("cut short".utf8).write(to: folder.appending(path: "entries.json"))
    if isNoticed { model.checkPendingFiles() }
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    #expect(await model.export(try #require(model.captures.first), to: directory))

    let copy = directory.appending(path: folder.lastPathComponent)
    #expect(try contents(of: copy) == contents(of: folder))
    #expect(model.captures.first?.damagedFiles == [.entries])
    #expect(model.quitRisk == .unsavedText)
  }

  @Test func quittingSavesTheLengthThatStopCouldNot() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)

    model.saveBeforeQuit()

    let saved = try #require(try await store.captures().first)
    #expect(try #require(saved.duration) > 0.9)
    #expect(saved.entries == [live])
  }

  /// The older text on disk stands for a list that was read before the final pass saved its result.
  @Test func stopDoesNotReplaceTheOtherCapturesInTheList() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let first = try #require(model.captures.first)
    #expect(first.entries == [final])
    try store.saveChunks([live], to: first)

    try await recordCapture(with: model)

    #expect(model.captures.map(\.entries) == [[final], [final]])
  }

  @Test func quittingDuringARecordingAlsoWarnsAboutEarlierOnes() async throws {
    let model = model(
      FakeRecognizer(isDownloaded: false, failingLoads: 100), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    #expect(model.quitRisk == .finalTranscript && !model.quitLosesEarlierRecordings)

    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }

    #expect(model.quitRisk == .wholeRecording && model.quitLosesEarlierRecordings)
    await model.stop()
    await recording.value
  }

  @Test func quittingDuringARecordingKeepsItsLength() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.recordingCapture?.entries != [live] { try await Task.sleep(for: .milliseconds(5)) }

    model.saveBeforeQuit()

    let saved = try #require(try await store.captures().first)
    #expect(try #require(saved.duration) > 0.9)
    #expect(saved.entries == [live])
    await model.stop()
    await recording.value
  }

  @Test func aFailedFinalPassKeepsTheChunksAndCanRunAgain() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()

    try await recordCapture(with: model)
    let failed = try #require(model.captures.first)
    #expect(failed.entries == [live])
    #expect(model.transcriptStep(of: failed) == .failed)
    #expect(model.quitRisk == .finalTranscript)

    await model.retryTranscripts()
    #expect(model.captures.first?.entries == [final])
    #expect(model.quitRisk == nil)
  }

  @Test(arguments: [
    (isDownloaded: false, isBeforeParakeet: true, offers: false),
    (false, false, true),
    (true, true, true),
  ])
  func theHUDOffersNoRecordingBeforeGetParakeetWithoutAModel(
    isDownloaded: Bool, isBeforeParakeet: Bool, offers: Bool
  ) async {
    let model = model(FakeRecognizer(isDownloaded: isDownloaded, failingLoads: 1))
    #expect(!model.hudOffersRecording)
    await model.load()

    model.isWelcomeBeforeParakeet = isBeforeParakeet
    #expect(model.hudOffersRecording == offers)
  }

  @Test(arguments: [true, false])
  func aLaunchLoadsOnlyAModelThatIsNotPrepared(isPrepared: Bool) async throws {
    let recognizer = FakeRecognizer()
    let speech = SpeechModel(
      recognizer: recognizer, idleTime: .seconds(60), isPrepared: isPrepared)
    let model = CaptureModel(
      store: store, speech: speech, microphone: SilentMicrophone(),
      firstAudioLimit: .milliseconds(50))

    await model.load()
    try await Task.sleep(for: .milliseconds(50))

    #expect(speech.status == (isPrepared ? .unloaded : .ready))
  }

  @Test func aRecordingWithoutAModelWaitsInMemoryUntilARetry() async throws {
    // The download at launch, the live text and the final pass can each try once.
    let model = model(
      FakeRecognizer(isDownloaded: false, failingLoads: 4), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.quitRisk == .wholeRecording)

    await model.stop()
    await recording.value
    let waiting = try #require(model.captures.first)
    #expect(model.transcriptStep(of: waiting) == .waitingForModel)
    #expect(model.quitRisk == .finalTranscript)

    while model.quitRisk != nil { await model.retryTranscripts() }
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

  @Test func searchFindsACorrectedLineOnlyByItsNewText() async throws {
    let (model, capture) = try await modelWithTranscript()
    await model.search.answer(to: "final")
    #expect(model.listedCaptures.map(\.id) == [capture.id])

    correct(capture, in: model)
    #expect(model.finishTranscriptEdit())
    await model.search.settle()
    #expect(model.hasNoMatches)
    await model.search.answer(to: "fixed")
    #expect(model.listedCaptures.map(\.id) == [capture.id])

    model.restoreRawText(at: 1, in: try #require(model.captures.first))
    await model.search.settle()
    #expect(model.hasNoMatches)
  }

  @Test(arguments: ["Fixed.", " \n"])
  func openingAnotherCaptureEndsTheCorrection(text: String) async throws {
    let (model, capture) = try await modelWithTranscript()
    correct(capture, in: model, to: text)

    model.selection = nil

    #expect(model.transcriptEdit == nil)
    #expect(try await store.captures().first?.entries == [text == "Fixed." ? corrected : final])
  }

  @Test func aCorrectionThatCannotBeSavedDoesNotBlockOtherCaptures() async throws {
    let (model, capture) = try await modelWithTranscript()
    try await recordCapture(with: model)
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
        && model.problem
          == .cannotEditTranscript(time: 1, startedAt: capture.startedAt, .cannotWrite)
    )
  }

  @Test func textCannotBeCorrectedWhileTheFinalPassCanStillReplaceIt() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: store.root.path)
    await model.load()
    try await recordCapture(with: model)
    let id = try #require(model.selectedCapture).id
    // As after a pass that was saved only halfway.
    try JSONEncoder().encode([final])
      .write(to: store.root.appending(path: "\(id)/.transcript.json"))
    try setWritable(true, store.root)
    // After an unreadable list, the end of another recording reads the folders again.
    try await recordCapture(with: model)

    let waiting = try #require(model.captures.first { $0.id == id })
    #expect(waiting.rawTranscript == [final] && model.rawText(at: 1, in: waiting) == nil)

    await model.retryTranscripts()
    let done = try #require(model.captures.first { $0.id == id })
    #expect(model.rawText(at: 1, in: done) == "Final." && model.rawText(at: 2, in: done) == nil)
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

  @Test func aCorrectionCanBeSavedAfterAnotherAppRemovedItsLine() async throws {
    let (model, capture) = try await modelWithTranscript()
    correct(capture, in: model)
    try setWritable(false, capture.folder)
    #expect(!model.finishTranscriptEdit())
    try setWritable(true, capture.folder)
    try Data("[]".utf8).write(to: capture.folder.appending(path: "entries.json"))

    #expect(model.addNote("a"))

    #expect(model.transcriptEdit == nil && model.problem == nil)
    #expect(model.captures.first?.entries.contains(corrected) == true)
    model.startTranscriptEdit(at: 1, text: "Fixed.", in: capture)
    #expect(model.transcriptEdit != nil)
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

  @Test func theTextOfADamagedCaptureCannotBeCorrectedOrPutBack() async throws {
    let (earlier, recorded) = try await modelWithTranscript()
    correct(recorded, in: earlier)
    #expect(earlier.finishTranscriptEdit())
    try Data("cut short".utf8).write(to: recorded.folder.appending(path: "capture.json"))
    let markdown = recorded.folder.appending(path: "capture.md")
    let before = try Data(contentsOf: markdown)

    let model = model(FakeRecognizer())
    await model.load()
    let capture = try #require(model.captures.first)
    #expect(capture.entries == [corrected])
    // The timeline offers a correction only for text that has a raw text.
    #expect(model.rawText(at: 1, in: capture) == nil)
    model.restoreRawText(at: 1, in: capture)

    #expect(model.captures.first?.entries == [corrected])
    #expect(try Data(contentsOf: markdown) == before)
  }

  @Test(arguments: ["capture.json", "entries.json"])
  func anOpenCorrectionEndsWhenItsCaptureIsDamaged(file: String) async throws {
    // Stop reads the folders again only after an unreadable list.
    try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: store.root.path)
    let (model, capture) = try await modelWithTranscript()
    try setWritable(true, store.root)
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    correct(capture, in: model)
    try Data("cut short".utf8).write(to: capture.folder.appending(path: file))
    let markdown = capture.folder.appending(path: "capture.md")
    let before = try Data(contentsOf: markdown)

    await model.stop()
    await recording.value

    #expect(model.transcriptEdit == nil)
    let damaged = try #require(model.captures.first { $0.id == capture.id })
    #expect(
      model.problem == .correctionDropped(time: 1, startedAt: damaged.startedAt, text: "Fixed."))
    #expect(model.finishTranscriptEdit())
    #expect(try Data(contentsOf: markdown) == before)
  }

  @Test(arguments: [false, true])
  func anOpenCorrectionEndsWithANoticeWhenItsCaptureIsNoLongerListed(
    isListUnreadable: Bool
  ) async throws {
    if isListUnreadable {
      // Stop reads the folders again only after an unreadable list.
      try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o300], ofItemAtPath: store.root.path)
    }
    let (model, capture) = try await modelWithTranscript()
    try setWritable(true, store.root)
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    correct(capture, in: model)
    try FileManager.default.removeItem(at: capture.folder)

    await model.stop()
    await recording.value

    #expect(!model.captures.contains { $0.id == capture.id })
    #expect(model.transcriptEdit == nil)
    #expect(
      model.problem == .correctionDropped(time: 1, startedAt: capture.startedAt, text: "Fixed."))
  }

  @Test func aRecordingThatCannotBeSavedMattersMoreThanADroppedCorrection() async throws {
    let (model, capture) = try await modelWithTranscript()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    correct(capture, in: model)
    try FileManager.default.removeItem(at: capture.folder)
    let folder = try #require(model.recordingCapture).folder
    try setWritable(false, folder)
    defer { try? setWritable(true, folder) }

    await model.stop()
    await recording.value

    #expect(model.transcriptEdit == nil && model.problem == .cannotSave(.cannotWrite))
    // The text the person typed isn't lost.
    model.dismissProblem()
    #expect(
      model.problem
        == .correctionDropped(time: 1, startedAt: capture.startedAt, text: "Fixed."))
    model.dismissProblem()
    #expect(model.problem == nil)
  }

  @Test func swappingFolderNamesAndBackKeepsEachCapturesText() async throws {
    let (model, capture) = try await modelWithTranscript()
    let otherStart = capture.startedAt.addingTimeInterval(-60)
    let other = try store.create(startedAt: otherStart)
    _ = try store.saveTranscript(
      [Entry(time: 1, content: .transcript(text: "Other."))], to: other)
    correct(capture, in: model)
    #expect(model.finishTranscriptEdit())
    let aside = store.root.appending(path: "aside")
    func swap() throws {
      try FileManager.default.moveItem(at: capture.folder, to: aside)
      try FileManager.default.moveItem(at: other.folder, to: capture.folder)
      try FileManager.default.moveItem(at: aside, to: other.folder)
    }

    try swap()
    #expect(!model.addNote("a"))
    #expect(model.problem == .cannotAddNote(.otherCapture))
    try swap()
    #expect(model.addNote("b"))

    let saved = try await store.captures()
    let kept = try #require(saved.first { $0.id == capture.id }).entries.map(\.content)
    #expect(kept.count == 2 && kept.contains(corrected.content) && kept.contains(.note(text: "b")))
    #expect(
      saved.first { $0.id == other.id }?.entries.map(\.content) == [.transcript(text: "Other.")])
  }

  @Test(arguments: [false, true])
  func stopFollowsAFolderThatTakesAnotherCapturesOldName(isFirstDeleted: Bool) async throws {
    let (first, second) = try finishedCaptures()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    correct(second, in: model)
    if isFirstDeleted {
      try FileManager.default.removeItem(at: first.folder)
    } else {
      try rename(first, to: "Interview")
    }
    try rename(second, to: first.id)

    await model.stop()
    await recording.value

    #expect(model.captures.count == (isFirstDeleted ? 2 : 3))
    #expect(model.captures.first { $0.id == first.id }?.entries == [corrected])
    #expect(model.transcriptEdit == nil && model.problem == nil)
    if !isFirstDeleted {
      #expect(model.captures.first { $0.id == "Interview" }?.entries == [text("One.")])
      model.selection = "Interview"
      #expect(model.addNote("a"))
    }
    let saved = try await store.captures()
    #expect(saved.first { $0.id == first.id }?.entries == [corrected])
    #expect(saved.first { $0.id == "Interview" }?.entries.count == (isFirstDeleted ? nil : 2))
  }

  @Test func aCorrectionDoesNotGoToTheCaptureThatTookADeletedOnesName() async throws {
    let (first, second) = try finishedCaptures()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    // As read from the file, which has whole seconds.
    let startedAt = try #require(model.captures.first { $0.id == first.id }).startedAt
    correct(first, in: model)
    try FileManager.default.removeItem(at: first.folder)
    try rename(second, to: first.id)

    await model.stop()
    await recording.value

    #expect(model.captures.first { $0.id == first.id }?.entries == [text("Two.")])
    #expect(
      model.problem == .correctionDropped(time: 1, startedAt: startedAt, text: "Fixed."))
  }

  @Test func stopFollowsBothFoldersOfASwap() async throws {
    let (first, second) = try finishedCaptures()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    try swapFolders(of: first, second)

    await model.stop()
    await recording.value

    #expect(model.captures.first { $0.id == first.id }?.entries == [text("Two.")])
    #expect(model.captures.first { $0.id == second.id }?.entries == [text("One.")])
    model.selection = first.id
    #expect(model.addNote("a"))
  }

  @Test(arguments: [false, true])
  func aWaitingCaptureWhoseNameIsTakenIsStillTranscribed(isDeleted: Bool) async throws {
    let (finished, _) = try finishedCaptures()
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let waiting = try #require(model.selectedCapture)
    if isDeleted {
      try FileManager.default.removeItem(at: waiting.folder)
    } else {
      try rename(waiting, to: "Interview")
    }
    try rename(finished, to: waiting.id)

    try await recordCapture(with: model)

    #expect(model.captures.count == (isDeleted ? 3 : 4))
    #expect(model.captures.first { $0.id == waiting.id }?.entries == [text("One.")])
    #expect(model.captures.first { $0.id == "Interview" }?.entries == (isDeleted ? nil : [final]))
    #expect(model.quitRisk == nil && model.problem == nil)
  }

  @Test func aRecordingWhoseNameIsTakenIsSavedInItsRenamedFolder() async throws {
    let (finished, _) = try finishedCaptures()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    let recorded = try #require(model.recordingCapture)
    try rename(recorded, to: "Interview")
    try rename(finished, to: recorded.id)

    await model.stop()
    await recording.value

    #expect(model.selection == "Interview" && model.selectedCapture?.entries == [final])
    #expect(model.quitRisk == nil && model.problem == nil)
    let saved = try await store.captures()
    #expect(saved.first { $0.id == recorded.id }?.entries == [text("One.")])
    #expect(try #require(saved.first { $0.id == "Interview" }?.duration) > 0.9)
  }

  @Test func aFinalPassThatASwapStopsSaysWhyOnEveryTry() async throws {
    let (finished, _) = try finishedCaptures()
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let waiting = try #require(model.selectedCapture)
    try swapFolders(of: waiting, finished)

    for _ in 1...2 {
      await model.retryTranscripts()
      #expect(model.problem == .cannotSave(.otherCapture))
      #expect(model.transcriptStep(of: waiting) == .failed)
      model.dismissProblem()
      #expect(model.problem == nil)
    }

    try swapFolders(of: waiting, finished)
    await model.retryTranscripts()
    #expect(model.problem == nil && model.quitRisk == nil)
    #expect(model.selectedCapture?.entries == [final])
  }

  @Test func aSwapAfterADismissedNoticeSaysWhyTheFinalPassFails() async throws {
    let (finished, _) = try finishedCaptures()
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)
    #expect(model.problem == .cannotSave(.cannotWrite))
    model.dismissProblem()
    try swapFolders(of: try #require(model.selectedCapture), finished)

    await model.retryTranscripts()

    #expect(model.problem == .cannotSave(.otherCapture))
  }

  @Test func everyDroppedCorrectionIsKeptAndHoldsBackAQuit() async throws {
    let (model, first) = try await modelWithTranscript()
    try await recordCapture(with: model)
    let second = try #require(model.selectedCapture)
    for (capture, text) in [(first, "One."), (second, "Two.")] {
      let recording = Task { await model.record() }
      while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
      correct(capture, in: model, to: text)
      try FileManager.default.removeItem(at: capture.folder)
      await model.stop()
      await recording.value
    }

    let hotkeys = CaptureModel.Problem.hotkeysTaken(
      byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys])
    model.showTakenHotkeys(byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys])
    for (capture, text) in [(second, "Two."), (first, "One.")] {
      #expect(model.problem == hotkeys)
      #expect(!model.submitCorrectionsBeforeQuit())
      #expect(
        model.problem == .correctionDropped(time: 1, startedAt: capture.startedAt, text: text))
      model.dismissProblem()
    }
    #expect(model.problem == hotkeys && model.submitCorrectionsBeforeQuit())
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

  @Test func aRetriedCorrectionKeepsAnotherNoticeUntilItIsDismissed() async throws {
    let (model, capture) = try await modelWithTranscript()
    try setWritable(false, capture.folder)
    defer { try? setWritable(true, capture.folder) }
    let hotkeys = CaptureModel.Problem.hotkeysTaken(
      byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys])
    let unsaved = CaptureModel.Problem.cannotEditTranscript(
      time: 1, startedAt: capture.startedAt, .cannotWrite)
    correct(capture, in: model)
    model.showTakenHotkeys(byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys])

    #expect(!model.finishTranscriptEdit())
    model.selection = nil
    #expect(model.problem == hotkeys)
    model.dismissProblem()
    #expect(model.problem == unsaved)
    model.dismissProblem()
    #expect(model.problem == nil)
  }

  @Test(arguments: [0, 1, 2, 3])
  func whatAnUnsavedCorrectionStopsSaysWhereItIs(action: Int) async throws {
    let (model, capture) = try await modelWithTranscript()
    try setWritable(false, capture.folder)
    defer { try? setWritable(true, capture.folder) }
    correct(capture, in: model)
    model.showTakenHotkeys(byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys])

    switch action {
    case 0: model.startTranscriptEdit(at: 5, text: "Other.", in: capture)
    case 1: #expect(model.markdown(of: capture) == nil)
    case 2: #expect(!model.submitCorrectionsBeforeQuit())
    default: model.submitTranscriptEdit()
    }

    #expect(
      model.problem
        == .cannotEditTranscript(time: 1, startedAt: capture.startedAt, .cannotWrite))
    model.dismissProblem()
    #expect(
      model.problem == .hotkeysTaken(byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys]))
  }

  @Test func anExportThatAnUnsavedCorrectionStopsSaysWhy() async throws {
    let (model, dropped) = try await modelWithTranscript()
    try await recordCapture(with: model)
    let open = try #require(model.selectedCapture)
    let recording = Task { await model.record() }
    while model.quitRisk != .endOfRecording { try await Task.sleep(for: .milliseconds(5)) }
    correct(dropped, in: model)
    try FileManager.default.removeItem(at: dropped.folder)
    await model.stop()
    await recording.value
    #expect(model.hasDroppedCorrection)
    try setWritable(false, open.folder)
    defer { try? setWritable(true, open.folder) }
    correct(open, in: model)

    #expect(await !model.export(open, to: .temporaryDirectory))

    #expect(
      model.problem == .cannotEditTranscript(time: 1, startedAt: open.startedAt, .cannotWrite))
  }

  @Test func aNoticeThatWaitsBehindTheCorrectionsStillClears() async throws {
    let (model, capture) = try await modelWithTranscript()
    try setWritable(false, capture.folder)
    defer { try? setWritable(true, capture.folder) }
    correct(capture, in: model)
    model.showTakenHotkeys(byTheMac: [], byAnotherApp: [Hotkey.star.defaultKeys])
    #expect(!model.submitTranscriptEdit())

    model.updateTakenHotkeys(byTheMac: [], byAnotherApp: [])
    model.dismissProblem()

    #expect(model.problem == nil)
  }

  @Test func dismissingAFailedRestoreShowsThatAnotherCorrectionIsNotSaved() async throws {
    let (model, restored) = try await modelWithTranscript()
    try await recordCapture(with: model)
    let other = try #require(model.captures.first { $0.id != restored.id })
    for folder in [restored.folder, other.folder] { try setWritable(false, folder) }
    defer { for folder in [restored.folder, other.folder] { try? setWritable(true, folder) } }
    model.restoreRawText(at: 1, in: restored)
    correct(other, in: model)
    let edit = try #require(model.transcriptEdit)
    let pressed = model.problem
    #expect(
      pressed == .cannotEditTranscript(time: 1, startedAt: restored.startedAt, .cannotWrite))

    model.dismissProblem()
    model.finishTranscriptEdit(edit, afterClickOver: pressed)

    #expect(
      model.problem == .cannotEditTranscript(time: 1, startedAt: other.startedAt, .cannotWrite))
  }

  @Test(arguments: [false, true])
  func aClickOnDismissClosesTheNoticeAndStillTriesToSave(isWritable: Bool) async throws {
    let (model, capture) = try await modelWithTranscript()
    try setWritable(false, capture.folder)
    defer { try? setWritable(true, capture.folder) }
    correct(capture, in: model)
    let edit = try #require(model.transcriptEdit)
    #expect(!model.finishTranscriptEdit())
    let pressed = model.problem
    try setWritable(isWritable, capture.folder)

    model.dismissProblem()
    model.finishTranscriptEdit(edit, afterClickOver: pressed)

    #expect(model.problem == nil)
    #expect((model.transcriptEdit == nil) == isWritable)
  }

  @Test func aLaunchOpensTheNewestCapture() async throws {
    let now = Date.now
    let captures = try [-60, 0, -120].map { try store.create(startedAt: now + $0) }
    let model = model(FakeRecognizer())

    await model.load()

    #expect(model.selection == captures[1].id)
  }

  @Test func anUnsentNoteStaysWithItsCaptureAfterAQuit() async throws {
    let (typed, other) = try finishedCaptures()
    let model = model(FakeRecognizer())
    await model.load()
    model.drafts[typed.id] = "Not sent."

    model.saveBeforeQuit()

    let next = self.model(FakeRecognizer())
    await next.load()
    #expect(next.drafts[typed.id] == "Not sent." && next.drafts[other.id] == nil)

    // As clearing it does.
    next.drafts[typed.id] = ""
    next.saveBeforeQuit()
    #expect(try await store.captures().allSatisfy { $0.draft.isEmpty })
  }

  @Test func anAddedNoteIsNoLongerUnsentAfterACrash() async throws {
    let (typed, _) = try finishedCaptures()
    try store.saveDraft("Sent.", of: typed)
    let model = model(FakeRecognizer())
    await model.load()
    model.selection = typed.id

    #expect(model.addNote("Sent."))

    #expect(try await store.captures().allSatisfy { $0.draft.isEmpty })

    // The same text again is a new note.
    model.drafts[typed.id] = "Sent."
    model.saveBeforeQuit()
    #expect(try await store.captures().contains { $0.draft == "Sent." })
  }

  @Test func anUnsentNoteIsSavedInAFolderThatWasRenamedBeforeAQuit() async throws {
    let (renamed, other) = try finishedCaptures()
    let model = model(FakeRecognizer())
    await model.load()
    model.drafts = [renamed.id: "Renamed.", other.id: "Other."]
    try rename(renamed, to: "Renamed")

    model.saveBeforeQuit()

    let next = self.model(FakeRecognizer())
    await next.load()
    #expect(next.drafts == ["Renamed": "Renamed.", other.id: "Other."])
  }

  @Test func anUnsentNoteFollowsARenamedFolderAndGoesWithADeletedCapture() async throws {
    let (renamed, deleted) = try finishedCaptures()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    model.drafts = [renamed.id: "Renamed.", deleted.id: "Deleted."]
    try rename(renamed, to: "Renamed")

    try await recordCapture(with: model)
    await model.moveToTrash(deleted.id)

    #expect(model.drafts == ["Renamed": "Renamed."])
  }

  @Test func anUnsentNoteComesBackWithACaptureFromTheTrash() async throws {
    let (typed, cleared) = try finishedCaptures()
    try store.saveDraft("Cleared.", of: cleared)
    let model = model(FakeRecognizer())
    await model.load()
    model.drafts = [typed.id: "Not sent.", cleared.id: ""]

    for capture in [typed, cleared] {
      let trashed = try #require(await model.moveToTrash(capture.id))
      try FileManager.default.moveItem(at: trashed, to: capture.folder)
    }

    let next = self.model(FakeRecognizer())
    await next.load()
    #expect(next.drafts == [typed.id: "Not sent."])
  }

  @Test func everyCopyOfACaptureHoldsItsEntriesInTimeOrder() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let capture = try #require(model.captures.first)
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)
    let added = Entry(time: 2, content: try await store.copyFile(file, into: capture))
    let early = Entry(time: 0.2, content: .note(text: "early"))
    _ = try store.add(added, to: capture)
    _ = try store.add(early, to: capture)
    try store.saveChunks(
      [0, 3].map { Entry(time: $0, content: .transcript(text: "chunk")) }, to: capture)

    await model.retryTranscripts()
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
    let recognizer = FakeRecognizer(failingLoads: 10)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let loads = await recognizer.loads

    await model.retryTranscripts()

    #expect(await recognizer.loads == loads + 1)
    #expect(model.speech.status == .failed)
  }

  @Test func theFinalPassWaitsForAnExport() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let capture = try #require(model.captures.first)
    let files = capture.folder.appending(path: "files")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
    // Enough to keep the copy busy while the final pass ends.
    for number in 0..<2000 { try Data().write(to: files.appending(path: "\(number)")) }
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    async let isExported = model.export(capture, to: directory)
    await model.retryTranscripts()

    #expect(await isExported)
    #expect(model.captures.first?.entries == [final])
    let copy = directory.appending(path: capture.id)
    let copied = try await CaptureStore(root: directory).captures().first?.entries
    #expect(try contents(of: copy).contains("transcript.json") == (copied == [final]))
  }

  @Test func correctionsSavedDuringAnExportDoNotMakeItFail() async throws {
    let (model, capture) = try await modelWithTranscript()
    let files = capture.folder.appending(path: "files")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
    for number in 0..<200 { try Data().write(to: files.appending(path: "\(number)")) }
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let correcting = Task {
      var number = 0
      while !Task.isCancelled {
        number += 1
        correct(capture, in: model, to: "Fixed \(number).")
        #expect(model.finishTranscriptEdit())
        try? await Task.sleep(for: .milliseconds(2))
      }
    }

    // One copy in about ten fails when its files change.
    for _ in 0..<30 { #expect(await model.export(capture, to: directory)) }

    correcting.cancel()
    await correcting.value
  }

  @Test func renameDuringARenameKeepsTheTypedName() async throws {
    let (model, capture) = try await modelWithTranscript()
    model.startRename(of: capture)
    model.nameDraft = "Planning"

    model.startRename(of: capture)

    #expect(model.nameDraft == "Planning")
    model.finishRename()
    #expect(model.captures.first?.name == "Planning")
  }

  @Test func aNameIsShownFoundAndCopiedUntilItIsEmptied() async throws {
    let model = try await modelWithOpenCapture()
    #expect(model.addNote("Look at this."))
    let capture = try #require(model.selectedCapture)

    model.startRename(of: capture)
    #expect(model.nameDraft == "Look at this")
    model.nameDraft = " Checkout  bug "
    model.finishRename()

    #expect(model.renaming == nil && model.selectedCapture?.excerpt.heading == "Checkout bug")
    #expect(model.markdown(of: capture)?.hasPrefix("# Checkout bug\n") == true)
    await model.search.answer(to: "checkout")
    #expect(model.listedCaptures.map(\.id) == [capture.id])
    #expect(try await store.captures().map(\.name) == ["Checkout bug"])

    model.startRename(of: try #require(model.selectedCapture))
    model.nameDraft = " "
    model.finishRename()
    #expect(model.selectedCapture?.excerpt.heading == "Look at this")
    #expect(try await store.captures().map(\.name) == [nil])
  }

  @Test(arguments: [false, true])
  func aHeadingThatIsNotChangedIsNotSavedAsAName(isCancelled: Bool) async throws {
    let model = try await modelWithOpenCapture()
    #expect(model.addNote("Look at this."))

    model.startRename(of: try #require(model.selectedCapture))
    if isCancelled {
      model.nameDraft = "Checkout bug"
      model.cancelRename()
    }
    model.finishRename()

    #expect(model.selectedCapture?.name == nil)
    #expect(try await store.captures().map(\.name) == [nil])
  }

  @Test func theFinalPassKeepsAName() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    // Its length isn't saved either, so the final pass writes `capture.json` again.
    let folder = try await recordCaptureThatStopCannotSave(with: model, recognizer)

    model.startRename(of: try #require(model.captures.first))
    model.nameDraft = "Checkout bug"
    model.finishRename()
    await model.retryTranscripts()

    let saved = try #require(try await store.captures().first)
    #expect(saved.name == "Checkout bug" && saved.entries == [final] && saved.duration != nil)
    let markdown = try String(contentsOf: folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(markdown == saved.markdown())
  }

  @Test func aFieldLeftAloneDuringTheFinalPassSavesNoName() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1, holdsLiveText: true)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    _ = try await recordCaptureThatStopCannotSave(with: model, recognizer)

    model.startRename(of: try #require(model.captures.first))
    let opened = model.nameDraft
    await model.retryTranscripts()
    try #require(model.captures.first?.excerpt.heading != opened)
    model.finishRename()

    #expect(try await store.captures().map(\.name) == [nil])
  }

  @Test func aNameStillBeingTypedIsInACopyAndAnExport() async throws {
    let model = try await modelWithOpenCapture()
    let capture = try #require(model.selectedCapture)

    model.startRename(of: capture)
    model.nameDraft = "Copied"
    #expect(model.markdown(of: capture)?.hasPrefix("# Copied\n") == true)

    model.startRename(of: try #require(model.selectedCapture))
    model.nameDraft = "Exported"
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    #expect(await model.export(capture, to: directory))
    #expect(try await CaptureStore(root: directory).captures().map(\.name) == ["Exported"])
  }

  @Test func aNameGivenDuringAFileCopyStays() async throws {
    let model = try await modelWithOpenCapture()
    let capture = try #require(model.selectedCapture)
    let source = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    for number in 0..<2000 { try Data().write(to: source.appending(path: "\(number)")) }

    async let adding: Void = model.addFiles([source])
    while !model.isAddingFiles(to: capture.id) { await Task.yield() }
    model.startRename(of: capture)
    model.nameDraft = "Checkout bug"
    model.finishRename()
    try #require(model.isAddingFiles(to: capture.id))
    await adding

    let saved = try #require(try await store.captures().first)
    #expect(saved.name == "Checkout bug" && saved.entries.count == 1)
    let markdown = try String(
      contentsOf: capture.folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(markdown == saved.markdown())
  }

  @Test(arguments: ["capture.json", "entries.json"])
  func aCaptureThatTurnsOutDamagedIsNotRenamed(file: String) async throws {
    let model = try await modelWithOpenCapture()
    #expect(model.addNote("a"))
    let capture = try #require(model.selectedCapture)
    try Data("cut short".utf8).write(to: capture.folder.appending(path: file))
    let markdown = capture.folder.appending(path: "capture.md")
    let before = try Data(contentsOf: markdown)

    model.startRename(of: capture)
    model.nameDraft = "Checkout bug"
    model.finishRename()

    #expect(model.problem == .cannotRename(.damagedFile))
    #expect(model.selectedCapture?.name == nil)
    #expect(try Data(contentsOf: markdown) == before)
  }

  @Test func aNameThatCannotBeSavedIsStillThereAtTheNextTry() async throws {
    let model = try await modelWithOpenCapture()
    #expect(model.addNote("Look at this."))
    let capture = try #require(model.selectedCapture)
    try setWritable(false, capture.folder)
    model.startRename(of: capture)
    model.nameDraft = "Checkout bug"
    model.finishRename()
    #expect(model.problem == .cannotRename(.cannotWrite))
    try setWritable(true, capture.folder)

    model.startRename(of: capture)
    #expect(model.nameDraft == "Checkout bug")
    model.finishRename()

    #expect(model.selectedCapture?.name == "Checkout bug" && model.problem == nil)
  }

  @Test func aNameThatCouldNotBeSavedIsForgottenOnceItIsCancelled() async throws {
    let model = try await modelWithOpenCapture()
    #expect(model.addNote("Look at this."))
    let capture = try #require(model.selectedCapture)
    try setWritable(false, capture.folder)
    model.startRename(of: capture)
    model.nameDraft = "Checkout bug"
    model.finishRename()
    try setWritable(true, capture.folder)

    model.startRename(of: capture)
    model.cancelRename()
    // It says that the typed name is still there.
    #expect(model.problem == nil)

    model.startRename(of: capture)
    #expect(model.nameDraft == "Look at this")
  }

  @Test func aNameThatCouldNotBeSavedStaysWithItsCaptureInASwap() async throws {
    let (first, second) = try finishedCaptures()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    try setWritable(false, first.folder)
    model.startRename(of: first)
    model.nameDraft = "Checkout bug"
    model.finishRename()
    try setWritable(true, first.folder)
    try swapFolders(of: first, second)
    try await recordCapture(with: model)

    model.startRename(of: try #require(model.captures.first { $0.id == first.id }))
    #expect(model.nameDraft == "Two")
    model.startRename(of: try #require(model.captures.first { $0.id == second.id }))
    #expect(model.nameDraft == "Checkout bug")
  }

  @Test func aCaptureMovedToTheTrashLeavesTheListAndTheSearch() async throws {
    let model = try await modelWithOpenCapture()
    let capture = try #require(model.selectedCapture)
    #expect(model.addNote("needle"))
    await model.search.answer(to: "needle")
    try #require(model.listedCaptures.count == 1)

    let trashed = try #require(await model.moveToTrash(capture.id))
    defer { try? FileManager.default.removeItem(at: trashed) }
    await model.search.settle()

    #expect(try contents(of: trashed) == ["capture.json", "capture.md", "entries.json"])
    #expect(try contents(of: store.root).isEmpty)
    #expect(model.captures.isEmpty && model.selection == nil && model.hasNoMatches)
  }

  @Test func aCaptureThatCannotBeMovedToTheTrashStays() async throws {
    let model = try await modelWithOpenCapture()
    let capture = try #require(model.selectedCapture)
    try setWritable(false, store.root)
    defer { try? setWritable(true, store.root) }

    #expect(await model.moveToTrash(capture.id) == nil)

    #expect(model.selectedCapture?.id == capture.id)
    guard case .cannotMoveToTrash = model.problem else {
      Issue.record("No problem is shown")
      return
    }
  }

  @Test func aCaptureWhoseFolderIsGoneLeavesTheList() async throws {
    let model = try await modelWithOpenCapture()
    let capture = try #require(model.selectedCapture)
    try FileManager.default.removeItem(at: capture.folder)

    await model.moveToTrash(capture.id)

    #expect(model.captures.isEmpty && model.selection == nil && model.problem == nil)
  }

  @Test(arguments: [false, true])
  func aCaptureRenamedInFinderIsNotTakenForDeleted(isRecordedNow: Bool) async throws {
    let model: CaptureModel
    if isRecordedNow {
      model = self.model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
      await model.load()
      try await recordCapture(with: model)
    } else {
      model = try await modelWithOpenCapture()
    }
    let capture = try #require(model.captures.first)
    let risk = model.quitRisk
    try FileManager.default.moveItem(
      at: capture.folder, to: store.root.appending(path: "Renamed in Finder"))

    await model.moveToTrash(capture.id)

    #expect(model.captures.map(\.id) == [capture.id] && model.quitRisk == risk)
    guard case .cannotMoveToTrash = model.problem else {
      Issue.record("No problem is shown")
      return
    }
  }

  @Test func aCaptureDeletedBeforeItsFinalPassIsLetGo() async throws {
    let model = model(FakeRecognizer(failingPasses: 1), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let capture = try #require(model.captures.first)
    try #require(model.quitRisk == .finalTranscript)

    let trashed = try #require(await model.moveToTrash(capture.id))
    defer { try? FileManager.default.removeItem(at: trashed) }
    await model.retryTranscripts()

    #expect(model.quitRisk == nil && model.problem == nil && model.captures.isEmpty)
    #expect(try contents(of: store.root).isEmpty)
  }

  @Test func aCaptureDeletedDuringItsFinalPassDoesNotComeBack() async throws {
    let recognizer = FakeRecognizer(failingPasses: 1)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    let capture = try #require(model.captures.first)
    await recognizer.holdPasses()
    let retry = Task { await model.retryTranscripts() }
    while model.transcriptStep(of: capture) != .transcribing {
      try await Task.sleep(for: .milliseconds(5))
    }

    let trashed = try #require(await model.moveToTrash(capture.id))
    defer { try? FileManager.default.removeItem(at: trashed) }
    await recognizer.releasePasses()
    await retry.value

    #expect(model.captures.isEmpty && model.problem == nil && model.quitRisk == nil)
    #expect(try contents(of: store.root).isEmpty)
    #expect(try !contents(of: trashed).contains("transcript.json"))
  }

  @Test func deletingACaptureDropsItsOpenCorrectionWithoutANotice() async throws {
    let (model, capture) = try await modelWithTranscript()
    correct(capture, in: model)

    let trashed = try #require(await model.moveToTrash(capture.id))
    defer { try? FileManager.default.removeItem(at: trashed) }

    #expect(model.transcriptEdit == nil && model.problem == nil)
    #expect(try contents(of: store.root).isEmpty)
  }

  @Test func deletingACaptureWaitsForItsExport() async throws {
    let model = try await modelWithOpenCapture()
    let capture = try #require(model.selectedCapture)
    let files = capture.folder.appending(path: "files")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
    for number in 0..<2000 { try Data().write(to: files.appending(path: "\(number)")) }
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    async let isExported = model.export(capture, to: directory)
    while try contents(of: directory).isEmpty {
      try await Task.sleep(for: .milliseconds(1))
    }
    #expect(model.exporting == [capture.id] && model.waitingForTrash.isEmpty)
    #expect(await !model.export(capture, to: directory) && model.problem == nil)
    let trashing = Task { await model.moveToTrash(capture.id) }
    while model.waitingForTrash.isEmpty { await Task.yield() }
    #expect(model.exporting == [capture.id] && model.waitingForTrash == [capture.id])
    model.drafts[capture.id] = "Typed meanwhile."
    let trashed = try #require(await trashing.value)
    defer { try? FileManager.default.removeItem(at: trashed) }

    #expect(await isExported)
    #expect(model.exporting.isEmpty && model.waitingForTrash.isEmpty)
    #expect(try contents(of: directory.appending(path: "\(capture.id)/files")).count == 2000)
    #expect(try contents(of: store.root).isEmpty)
    let draft = trashed.appending(path: ".note-draft.txt")
    #expect(try String(contentsOf: draft, encoding: .utf8) == "Typed meanwhile.")
  }

  @Test func aNewCaptureKeepsWhatIsAddedInOrderWithoutARecording() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone(isAllowed: false))
    await model.load()
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)

    model.startNewCapture()
    await model.addFiles([file])
    let id = try #require(model.selection)
    #expect(model.capture(id)?.excerpt.heading == "Untitled capture")
    #expect(model.addNote("It fails.") && model.addNote("Only on Safari."))

    let capture = try #require(model.capture(id))
    #expect(!capture.hasRecording && model.transcriptStep(of: capture) == nil)
    let markdown = try #require(model.markdown(of: capture))
    #expect(
      markdown.split(separator: "\n\n", maxSplits: 1).last == """
        File: `\(capture.folder.path)/files/\(file.lastPathComponent)`

        Typed note:

        It fails.

        Typed note:

        Only on Safari.

        """)
    let relaunched = try #require(try await store.captures().first)
    #expect(!relaunched.hasRecording && relaunched.entries == capture.entries)
  }

  enum Leaving: CaseIterable { case openAnother, record, closeTheWindow, quit }

  @Test(arguments: Leaving.allCases, ["", " \n", "Unsent"])
  func aNewCaptureThatNothingWasPutIntoLeavesNothingBehind(how: Leaving, draft: String)
    async throws
  {
    let other = try store.create(startedAt: .now.addingTimeInterval(-60))
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    model.startNewCapture()
    let new = try #require(model.selection)
    #expect(new != other.id && model.captures.count == 2)
    model.drafts[new] = draft

    switch how {
    case .openAnother: model.selection = other.id
    case .record: try await recordCapture(with: model)
    case .closeTheWindow: model.discardEmptyCaptures()
    case .quit: model.saveBeforeQuit()
    }

    let isKept = draft == "Unsent"
    #expect((model.capture(new) != nil) == isKept)
    #expect(try contents(of: store.root).contains(new) == isKept)
    #expect(isKept || model.selection != new)
    #expect(model.capture(other.id) != nil)
  }

  @Test func aNameKeepsANewCapture() async throws {
    let other = try store.create(startedAt: .now.addingTimeInterval(-60))
    let model = model(FakeRecognizer())
    await model.load()
    model.startNewCapture()
    let new = try #require(model.selectedCapture)
    model.startRename(of: new)
    model.nameDraft = "Checkout bug"

    // The click that opens the other one ends the name field only after that.
    model.selection = other.id
    model.finishRename()

    #expect(model.capture(new.id)?.name == "Checkout bug")
  }

  @Test func aNewCaptureWhoseFirstFileIsStillBeingCopiedIsKept() async throws {
    let other = try store.create(startedAt: .now.addingTimeInterval(-60))
    let model = model(FakeRecognizer())
    await model.load()
    model.startNewCapture()
    let new = try #require(model.selection)
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)
    let adding = Task { await model.addFiles([file]) }
    while !model.isAddingFiles(to: new) { await Task.yield() }

    model.selection = other.id
    await adding.value

    #expect(model.capture(new)?.entries.count == 1)
  }

  @Test(arguments: [true, false])
  func anUntouchedNewCaptureGoesOnceItsNameFieldCloses(isCancelled: Bool) async throws {
    let other = try store.create(startedAt: .now.addingTimeInterval(-60))
    let model = model(FakeRecognizer())
    await model.load()
    model.startNewCapture()
    let new = try #require(model.selectedCapture)
    model.startRename(of: new)

    model.selection = other.id
    if isCancelled { model.cancelRename() } else { model.finishRename() }

    #expect(model.captures.map(\.id) == [other.id])
    #expect(!FileManager.default.fileExists(atPath: new.folder.path))
  }

  enum Place: CaseIterable { case open, left, inAClosedWindow }

  @Test(arguments: Place.allCases)
  func aNewCaptureWhoseOnlyFileFailsGoesUnlessItIsOpen(place: Place) async throws {
    let other = try store.create(startedAt: .now.addingTimeInterval(-60))
    let model = model(FakeRecognizer())
    await model.load()
    model.startNewCapture()
    let new = try #require(model.selectedCapture)
    let adding = Task {
      await model.addFiles((0..<500).map { URL(filePath: "/missing-\($0).txt") })
    }
    while !model.isAddingFiles(to: new.id) { await Task.yield() }

    switch place {
    case .open: break
    case .left: model.selection = other.id
    case .inAClosedWindow:
      model.isWindowClosed = true
      model.discardEmptyCaptures()
    }
    #expect(model.capture(new.id) != nil)
    await adding.value

    #expect((model.capture(new.id) != nil) == (place == .open))
    #expect(FileManager.default.fileExists(atPath: new.folder.path) == (place == .open))
  }

  @Test func anUntouchedCaptureOfAnotherCopyOfKeetraIsLeftAlone() async throws {
    let other = try store.create(startedAt: .now.addingTimeInterval(-60))
    let first = model(FakeRecognizer())
    await first.load()
    first.startNewCapture()
    let new = try #require(first.selectedCapture)
    let second = model(FakeRecognizer())
    await second.load()
    #expect(second.selection == new.id)

    second.startNewCapture()
    #expect(second.captures.count == 2)
    second.selection = other.id
    second.saveBeforeQuit()

    #expect(second.capture(new.id) != nil)
    #expect(first.addNote("a"))
  }

  @Test func anUntouchedNewCaptureThatWasDeletedInFinderIsNotUsedAgain() async throws {
    let model = model(FakeRecognizer())
    await model.load()
    model.startNewCapture()
    let deleted = try #require(model.selectedCapture)
    try FileManager.default.removeItem(at: deleted.folder)

    model.startNewCapture()

    #expect(model.capture(deleted.id) == nil && model.captures.count == 1)
    #expect(model.addNote("a"))
  }

  @Test(arguments: [true, false])
  func aNewCaptureReadsAnUnreadableListAgain(isReadableAgain: Bool) async throws {
    let older = try store.create(startedAt: .now.addingTimeInterval(-60))
    // Can be written to, but not listed.
    try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: store.root.path)
    defer { try? setWritable(true, store.root) }
    let model = model(FakeRecognizer())
    await model.load()
    #expect(model.isListUnreadable)
    if isReadableAgain { try setWritable(true, store.root) }

    model.startNewCapture()
    while model.phase != .idle { try await Task.sleep(for: .milliseconds(5)) }

    #expect((model.capture(older.id) != nil) == isReadableAgain)
    #expect(model.selectedCapture?.hasRecording == false && model.isNoteFieldWanted)
    #expect(model.problem == (isReadableAgain ? nil : .cannotReadCaptures))
  }

  @Test func noNewCaptureIsMadeBehindWhatCoversTheWindow() async throws {
    let capture = try store.create(startedAt: .now)
    let model = model(FakeRecognizer())
    await model.load()

    model.openScreenshot = ScreenshotViewer.Opening(capture: capture.id, index: 0)
    model.startNewCapture()
    #expect(model.captures.count == 1)

    model.openScreenshot = nil
    model.isFilePanelOpen = true
    model.startNewCapture()
    #expect(model.captures.count == 1)

    model.isFilePanelOpen = false
    model.startNewCapture()
    #expect(model.captures.count == 2)
  }

  @Test func anUntouchedNewCaptureIsUsedAgain() async throws {
    let model = model(FakeRecognizer())
    await model.load()
    model.startNewCapture()
    let first = try #require(model.selection)
    model.isNoteFieldWanted = false

    model.startNewCapture()
    #expect(model.selection == first && model.captures.count == 1 && model.isNoteFieldWanted)

    model.startRename(of: try #require(model.selectedCapture))
    model.startNewCapture()
    #expect(model.selection == first && model.captures.count == 1 && model.renaming == nil)

    #expect(model.addNote("a"))
    model.startNewCapture()
    #expect(model.selection != first && model.captures.count == 2)
  }

  @Test func noNewCaptureIsMadeDuringARecording() async throws {
    let (answers, answer) = AsyncStream<Bool>.makeStream()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone(answers: answers))
    await model.load()
    let recording = Task { await model.record() }
    while model.phase != .starting { try await Task.sleep(for: .milliseconds(5)) }
    model.startNewCapture()
    #expect(model.captures.isEmpty)

    answer.yield(true)
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    model.startNewCapture()
    #expect(model.captures.isEmpty && model.selection == nil)
    #expect(await !model.takeScreenshotInNewCapture())

    await model.stop()
    await recording.value
  }

  @Test func aNewCaptureThatCannotBeMadeIsReported() async throws {
    let model = model(FakeRecognizer())
    await model.load()
    try setWritable(false, store.root)
    defer { try? setWritable(true, store.root) }

    model.startNewCapture()

    #expect(model.problem == .cannotMakeCapture)
    #expect(model.selection == nil && model.captures.isEmpty && !model.isNoteFieldWanted)
  }

  private let final = Entry(time: 1, content: .transcript(text: "Final."))
  private let live = Entry(time: 0, content: .transcript(text: "live"))
  private let corrected = Entry(time: 1, content: .transcript(text: "Fixed."))

  private func correct(_ capture: Capture, in model: CaptureModel, to text: String = "Fixed.") {
    model.startTranscriptEdit(at: 1, text: "Final.", in: capture)
    model.transcriptDraft = text
  }

  private func text(_ text: String) -> Entry {
    Entry(time: 1, content: .transcript(text: text))
  }

  /// With the texts "One." and "Two.". Older than a recording, because a folder that holds another
  /// capture is known by its start.
  private func finishedCaptures() throws -> (Capture, Capture) {
    let first = try store.create(startedAt: .now.addingTimeInterval(-120))
    _ = try store.saveTranscript([text("One.")], to: first)
    let second = try store.create(startedAt: .now.addingTimeInterval(-60))
    _ = try store.saveTranscript([text("Two.")], to: second)
    return (first, second)
  }

  /// As in Finder.
  private func rename(_ capture: Capture, to name: String) throws {
    try FileManager.default.moveItem(at: capture.folder, to: store.root.appending(path: name))
  }

  private func swapFolders(of one: Capture, _ other: Capture) throws {
    try rename(one, to: "aside")
    try rename(other, to: one.id)
    try FileManager.default.moveItem(at: store.root.appending(path: "aside"), to: other.folder)
  }

  private func modelWithTranscript() async throws -> (CaptureModel, Capture) {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    try await recordCapture(with: model)
    return (model, try #require(model.selectedCapture))
  }

  @Test func aNewNoteCanBeFoundAtOnceAndClearingShowsEveryCapture() async throws {
    let other = try store.create(startedAt: .now)
    let model = try await modelWithOpenCapture()
    await model.search.answer(to: "lunch")
    #expect(model.listedCaptures.isEmpty)

    #expect(model.addNote("Lunch at noon"))
    await model.search.settle()

    #expect(model.listedCaptures.map(\.id) == [model.selection])
    await model.search.answer(to: "")
    #expect(Set(model.listedCaptures.map(\.id)) == [other.id, model.selection])
  }

  @Test func aSearchWithoutCapturesHasNoMatchesOnceTheListIsRead() async {
    let model = model(FakeRecognizer())
    await model.search.answer(to: "lunch")
    #expect(!model.hasNoMatches)

    await model.load()
    await model.search.settle()

    #expect(model.hasNoMatches)
    await model.search.answer(to: "")
    #expect(!model.hasNoMatches)
  }

  @Test func aCaptureThatTheSearchHasNotLookedAtIsNotOutsideIt() async throws {
    let old = try store.create(startedAt: .now)
    let model = model(FakeRecognizer())
    await model.load()
    await model.search.answer(to: "lunch")
    let new = try store.create(startedAt: .now + 60)

    #expect(model.isOutsideSearch(old))
    #expect(!model.isOutsideSearch(new))
  }

  @Test func aSearchInAnUnreadableListDoesNotClaimNoMatches() async throws {
    try FileManager.default.createDirectory(
      at: store.root.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: store.root)
    let model = model(FakeRecognizer())
    await model.load()

    await model.search.answer(to: "lunch")

    #expect(model.search.matches?.ids == [])
    #expect(!model.hasNoMatches)
  }

  @Test func aRecordingIsFoundAfterStopByItsFinalTranscript() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    await model.search.answer(to: "final")
    let recording = Task { await model.record() }
    while model.recordingCapture?.entries != [live] { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.listedCaptures.isEmpty)

    await model.stop()
    await recording.value
    await model.search.settle()

    #expect(model.listedCaptures.map(\.entries) == [[final]])
    await model.search.answer(to: "live")
    #expect(model.listedCaptures.isEmpty)
  }

  @Test func anotherCaptureCanBeOpenedDuringARecording() async throws {
    let old = try store.create(startedAt: .now - 60)
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    let recording = Task { await model.record() }
    while model.recordingCapture?.entries != [live] { try await Task.sleep(for: .milliseconds(5)) }
    let new = try #require(model.recordingCapture).id
    #expect(model.selectedRow == new)

    model.selectedRow = old.id
    #expect(model.selectedCapture?.id == old.id)
    #expect(model.star())
    #expect(model.selectedRow == old.id)
    model.selectedRow = new
    #expect(model.selection == nil)
    model.selectedRow = old.id
    await model.stop()
    await recording.value

    #expect(model.selectedRow == new)
    #expect(model.captures.map(\.id).sorted() == [old.id, new].sorted())
    #expect(try await store.captures().first { $0.id == old.id }?.entries == [])
  }

  @Test func aSearchFailureShowsBesideAnotherNoticeUntilSearchWorks() async throws {
    _ = try store.create(startedAt: .now)
    let parent = store.root.deletingLastPathComponent().path
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: parent)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent)
    }
    let model = model(FakeRecognizer(), microphone: FakeMicrophone(isAllowed: false))
    await model.load()
    await model.record()

    await model.search.answer(to: "lunch")

    #expect(model.search.trouble == .notWorking && model.search.matches == nil)
    #expect(model.listedCaptures.count == 1)
    #expect(model.problem == .permissionRefused(.microphone))

    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent)
    await model.search.answer(to: "lunch a")

    #expect(model.search.matches?.ids == [] && model.search.trouble == nil)
    #expect(model.problem == .permissionRefused(.microphone))
  }

  @Test(arguments: [false, true])
  func aPermissionNoticeGoesOnlyOnceThePermissionIsGranted(isGranted: Bool) async {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone(isAllowed: false))
    await model.load()
    await model.record()

    model.clearPermissionProblem { $0 == .microphone && isGranted }

    #expect(model.problem == (isGranted ? nil : .permissionRefused(.microphone)))
  }

  @Test func aGrantedPermissionKeepsOtherNotices() {
    let model = model(FakeRecognizer())
    model.showTakenHotkeys(byTheMac: [Hotkey.record.defaultKeys], byAnotherApp: [])

    model.clearPermissionProblem { _ in true }

    #expect(model.problem == .hotkeysTaken(byTheMac: [Hotkey.record.defaultKeys], byAnotherApp: []))
  }

  @Test func aRecordingStartsOnceThePersonAllowsTheMicrophone() async throws {
    let (answers, answer) = AsyncStream<Bool>.makeStream()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone(answers: answers))
    await model.load()
    let recording = Task { await model.record() }
    while model.phase != .starting { try await Task.sleep(for: .milliseconds(5)) }
    #expect(model.recordingCapture == nil)

    answer.yield(true)
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }

    #expect(model.recordingCapture != nil)
    await model.stop()
    await recording.value
  }

  /// The file panel stays open when a recording starts.
  @Test func aFileChosenWhileTheMicrophoneStartsIsNotDroppedSilently() async throws {
    let (answers, answer) = AsyncStream<Bool>.makeStream()
    let model = model(FakeRecognizer(), microphone: FakeMicrophone(answers: answers))
    await model.load()
    let recording = Task { await model.record() }
    while model.phase != .starting { try await Task.sleep(for: .milliseconds(5)) }

    await model.addFiles([URL(filePath: "/plan.txt"), URL(filePath: "/mock.png")])

    if case .cannotAddFiles(let reasons) = model.problem {
      #expect(reasons.count == 2 && reasons[0].contains("plan.txt"))
    } else {
      Issue.record("No problem is shown")
    }
    answer.yield(false)
    await recording.value
  }

  @Test(arguments: [FakeMicrophone(isAllowed: false), SilentMicrophone()] as [any Microphone])
  func aRecordingThatFailsDoesNotStart(microphone: any Microphone) async {
    let model = model(FakeRecognizer(), microphone: microphone)
    await model.load()

    await model.record()

    #expect(model.phase == .idle && model.captures.isEmpty && model.feedback == nil)
  }

  @Test func aStarIsAddedOnlyWhileRecording() async throws {
    let model = model(FakeRecognizer(), microphone: FakeMicrophone())
    await model.load()
    #expect(!model.star())
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }

    #expect(model.star())

    await model.stop()
    await recording.value
  }

  private func model(
    _ recognizer: FakeRecognizer, microphone: any Microphone = SilentMicrophone()
  ) -> CaptureModel {
    CaptureModel(
      store: store, speech: SpeechModel(recognizer: recognizer, idleTime: .seconds(60)),
      microphone: microphone, firstAudioLimit: .milliseconds(50))
  }

  private func contents(of folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
  }

  /// Returns after the first try of the final pass.
  private func recordCapture(with model: CaptureModel) async throws {
    let recording = Task { await model.record() }
    // A model that fails to load never gives live text.
    while !model.isRecording
      || (model.quitRisk == .wholeRecording && model.speech.status != .failed)
    {
      try await Task.sleep(for: .milliseconds(5))
    }
    await model.stop()
    await recording.value
  }

  /// The recognizer must hold its live text, so none is saved. Returns the capture's folder, which
  /// can be written to again.
  private func recordCaptureThatStopCannotSave(
    with model: CaptureModel, _ recognizer: FakeRecognizer
  ) async throws -> URL {
    let recording = Task { await model.record() }
    while !model.isRecording { try await Task.sleep(for: .milliseconds(5)) }
    let folder = try #require(model.recordingCapture).folder
    try setWritable(false, folder)
    await recognizer.releaseLiveText()
    while model.recordingCapture?.entries != [live] { try await Task.sleep(for: .milliseconds(5)) }
    await model.stop()
    await recording.value
    try setWritable(true, folder)
    return folder
  }

  private func setWritable(_ isWritable: Bool, _ folder: URL) throws {
    try FileManager.default.setAttributes(
      [.posixPermissions: isWritable ? 0o755 : 0o555], ofItemAtPath: folder.path)
  }

  /// New captures can still be made in the folder.
  private func modelWithUnreadableList(_ recognizer: FakeRecognizer) async throws -> CaptureModel {
    try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
    try setListable(false)
    let model = model(recognizer, microphone: FakeMicrophone())
    await model.load()
    #expect(model.isListUnreadable)
    return model
  }

  private func setListable(_ isListable: Bool) throws {
    try FileManager.default.setAttributes(
      [.posixPermissions: isListable ? 0o755 : 0o300], ofItemAtPath: store.root.path)
  }

  private func modelWithOpenCapture() async throws -> CaptureModel {
    let capture = try store.create(startedAt: .now)
    let model = model(FakeRecognizer())
    await model.load()
    model.selection = capture.id
    return model
  }
}

/// Sends one second of a tone.
struct FakeMicrophone: Microphone {
  let inputName: String? = nil
  var isAllowed = true
  /// What the person clicks in macOS's dialog. Nil when they answered it before.
  var answers: AsyncStream<Bool>?

  func requestAccess() async -> Bool {
    guard let answers else { return isAllowed }
    return await answers.first { _ in true } ?? false
  }
  func start() async throws -> any Recording { try ToneRecording() }
}

private actor ToneRecording: Recording {
  nonisolated let levels: AsyncThrowingStream<Float, any Error>
  nonisolated let audio = RecordedAudio()
  private(set) var isStopped = false
  private let continuation: AsyncThrowingStream<Float, any Error>.Continuation

  init() throws {
    (levels, continuation) = AsyncThrowingStream.makeStream()
    for _ in 0..<10 { continuation.yield(try audio.append(tone(seconds: 0.1))) }
  }

  func stop() {
    isStopped = true
    continuation.finish()
  }
}

/// Counts the captures on disk when it is started.
private actor WatchedMicrophone: Microphone {
  nonisolated let inputName: String? = nil
  let recording: ToneRecording
  private(set) var capturesAtStart: Int?
  private let store: CaptureStore

  init(store: CaptureStore) throws {
    self.store = store
    recording = try ToneRecording()
  }

  func requestAccess() async -> Bool { true }
  func start() async throws -> any Recording {
    capturesAtStart = try await store.captures().count
    return recording
  }
}

/// Starts, then never sends audio.
private struct SilentMicrophone: Microphone {
  let inputName: String? = nil
  let recording = SilentRecording()

  func requestAccess() async -> Bool { true }
  func start() async throws -> any Recording { recording }
}

private actor SilentRecording: Recording {
  nonisolated let levels: AsyncThrowingStream<Float, any Error>
  nonisolated let audio = RecordedAudio()
  private(set) var isStopped = false
  private let continuation: AsyncThrowingStream<Float, any Error>.Continuation

  init() { (levels, continuation) = AsyncThrowingStream.makeStream() }

  func stop() {
    isStopped = true
    continuation.finish()
  }
}

/// Sends silence, or a tone, when the test asks for it. The first bit of silence starts the recording.
private struct MutedMicrophone: Microphone {
  let inputName: String? = "Desk"
  let recording: MutedRecording

  init() throws { recording = try MutedRecording() }

  func requestAccess() async -> Bool { true }
  func start() async throws -> any Recording { recording }
}

private actor MutedRecording: Recording {
  nonisolated let levels: AsyncThrowingStream<Float, any Error>
  nonisolated let audio = RecordedAudio()
  private let continuation: AsyncThrowingStream<Float, any Error>.Continuation

  init() throws {
    (levels, continuation) = AsyncThrowingStream.makeStream()
    continuation.yield(try audio.append(tone(seconds: 0.1, amplitude: 0)))
  }

  func send(seconds: Double, amplitude: Float = 0) throws {
    continuation.yield(try audio.append(tone(seconds: seconds, amplitude: amplitude)))
  }

  func stop() { continuation.finish() }
}
