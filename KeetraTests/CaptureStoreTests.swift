import Foundation
import Testing

@testable import Keetra

struct CaptureStoreTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
  private let startedAt = Date(timeIntervalSince1970: 1_797_750_000)

  @Test func finishedCaptureSurvivesARestart() async throws {
    let capture = try store.create(startedAt: startedAt)
    try store.finish(capture, duration: 2)

    let listed = try #require(try await CaptureStore(root: store.root).captures().first)
    #expect(listed.id == capture.id)
    #expect(listed.startedAt == startedAt)
    #expect(listed.duration == 2)
    #expect(try files(in: capture) == ["capture.json"])
  }

  @Test(arguments: ["1e19", "1e300", "-5"])
  func ignoresADurationThatCannotBeReal(duration: String) async throws {
    let capture = try store.create(startedAt: startedAt)
    try Data(#"{"startedAt": "2026-12-20T10:00:00Z", "duration": \#(duration)}"#.utf8)
      .write(to: capture.folder.appending(path: "capture.json"))

    #expect(try await store.captures().map(\.duration) == [nil])
  }

  @Test func listsACaptureWhoseRecordingNeverStopped() async throws {
    let capture = try store.create(startedAt: startedAt)

    #expect(try await store.captures().map(\.duration) == [nil])
    #expect(try await store.captures().map(\.hasRecording) == [true])
    #expect(try files(in: capture) == ["capture.json"])
  }

  /// Captures from before 0.1.5 have no `hasRecording`, and neither do recordings since.
  @Test(arguments: [("", true), (#", "hasRecording": false"#, false)])
  func onlyACaptureThatSaysSoHasNoRecording(field: String, hasRecording: Bool) async throws {
    let capture = try store.create(startedAt: startedAt)
    try Data(#"{"startedAt": "2026-12-20T10:00:00Z"\#(field)}"#.utf8)
      .write(to: capture.folder.appending(path: "capture.json"))

    let listed = try #require(try await store.captures().first)
    #expect(listed.hasRecording == hasRecording && listed.damagedFiles.isEmpty)
  }

  @Test func aCaptureWithoutARecordingStaysOneWhenItIsNamed() async throws {
    let capture = try store.create(startedAt: startedAt, hasRecording: false)
    try store.rename(capture, to: "Checkout bug")

    let listed = try #require(try await store.captures().first)
    #expect(!listed.hasRecording && listed.name == "Checkout bug")
  }

  @Test(arguments: [
    nil, "plan.txt", "files/plan.txt", "entries.json", "capture.md", "capture.json",
    ".note-draft.txt",
  ])
  func anEmptyCaptureIsRemovedUnlessItsFolderHoldsSomething(file: String?) throws {
    let capture = try store.create(startedAt: startedAt, hasRecording: false)
    // Leaves a `capture.md` without entries.
    try store.rename(capture, to: "Checkout bug")
    try store.rename(capture, to: nil)
    try FileManager.default.createDirectory(
      at: capture.folder.appending(path: "files"), withIntermediateDirectories: false)
    if file == "entries.json" {
      // As another copy of Keetra does.
      _ = try store.add(Entry(time: 0, content: .note(text: "a")), to: capture)
    } else if file == "capture.json" {
      let json = capture.folder.appending(path: "capture.json")
      try Data(
        String(contentsOf: json, encoding: .utf8)
          .replacing("{", with: #"{"name": "Mine","#, maxReplacements: 1).utf8
      ).write(to: json)
    } else if let file {
      try Data("one".utf8).write(to: capture.folder.appending(path: file))
    }

    #expect(try store.removeEmpty(capture) == (file == nil))

    #expect(FileManager.default.fileExists(atPath: capture.folder.path) == (file != nil))
  }

  @Test func listsACaptureWithDamagedMetadataByItsFoldersDate() async throws {
    let capture = try store.create(startedAt: startedAt)
    let entry = Entry(time: 1, content: .note(text: "a"))
    _ = try store.add(entry, to: capture)
    try Data("cut short".utf8).write(to: capture.folder.appending(path: "capture.json"))
    try FileManager.default.setAttributes(
      [.creationDate: startedAt], ofItemAtPath: capture.folder.path)

    let listed = try #require(try await store.captures().first)
    #expect(listed.damagedFiles == [.metadata])
    #expect(listed.startedAt == startedAt)
    #expect(listed.entries == [entry])
  }

  @Test func skipsFoldersThatAreNotCaptures() async throws {
    try FileManager.default.createDirectory(
      at: store.root.appending(path: "Other"), withIntermediateDirectories: true)
    let capture = try store.create(startedAt: startedAt)

    #expect(try await store.captures().map(\.id) == [capture.id])
  }

  @Test func reportsAFolderThatCannotBeRead() async throws {
    try FileManager.default.createDirectory(
      at: store.root.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: store.root)

    await #expect(throws: (any Error).self) { try await store.captures() }
  }

  @Test func entriesAreKeptInTimeOrderAndSurviveARestart() async throws {
    let capture = try store.create(startedAt: startedAt)
    for (time, text) in [(5.0, "b"), (9, "d"), (5, "c"), (1, "a")] {
      _ = try store.add(Entry(time: time, content: .note(text: text)), to: capture)
    }

    let listed = try #require(try await CaptureStore(root: store.root).captures().first)
    #expect(listed.entries.map(\.content) == ["a", "b", "c", "d"].map { .note(text: $0) })
    let saved = try String(
      contentsOf: capture.folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(saved == listed.markdown())
  }

  /// One that was cut off by a crash has no `entries.json` yet, and a `capture.md` alone counts as damage.
  @Test(arguments: [false, true])
  func aNameIsSavedAndChangesNoOtherContent(hasEntries: Bool) async throws {
    var capture = try store.create(startedAt: startedAt)
    try store.finish(capture, duration: 2)
    if hasEntries {
      capture.entries = try store.saveTranscript(
        [Entry(time: 1, content: .transcript(text: "Final."))], to: capture)
    }

    try store.rename(capture, to: "Checkout bug")

    let listed = try #require(try await store.captures().first)
    #expect(listed.id == capture.id && listed.damagedFiles.isEmpty)
    #expect(listed.name == "Checkout bug" && listed.duration == 2)
    #expect(listed.startedAt == startedAt && listed.entries == capture.entries)
    #expect(listed.rawTranscript == (hasEntries ? capture.entries : nil))
    let markdown = try String(
      contentsOf: capture.folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(markdown == listed.markdown() && markdown.hasPrefix("# Checkout bug\n"))
  }

  @Test(arguments: ["capture.json", "entries.json"])
  func aNameThatCannotBeSavedLeavesTheMarkdownAsItWas(locked: String) throws {
    let capture = try store.create(startedAt: startedAt)
    _ = try store.add(Entry(time: 1, content: .star), to: capture)
    let markdown = capture.folder.appending(path: "capture.md")
    let before = try Data(contentsOf: markdown)
    let file = capture.folder.appending(path: locked).path
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: file)
    defer {
      try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: file)
    }

    #expect(throws: (any Error).self) { try store.rename(capture, to: "Checkout bug") }
    #expect(try Data(contentsOf: markdown) == before)
  }

  @Test func finishingKeepsEntries() async throws {
    let capture = try store.create(startedAt: startedAt)
    _ = try store.add(Entry(time: 1, content: .note(text: "a")), to: capture)

    try store.finish(capture, duration: 2)
    #expect(try await store.captures().first?.entries.count == 1)
  }

  @Test func theFinalPassReplacesTheChunksAndKeepsNotes() async throws {
    let capture = try store.create(startedAt: startedAt)
    let note = Entry(time: 1, content: .note(text: "a"))
    _ = try store.add(note, to: capture)
    try store.saveChunks([Entry(time: 0, content: .transcript(text: "chunk"))], to: capture)

    let final = Entry(time: 0, content: .transcript(text: "Final."))
    #expect(try store.saveTranscript([final], to: capture) == [final, note])

    let listed = try #require(try await store.captures().first)
    #expect(listed.entries == [final, note])
    let raw = try Data(contentsOf: capture.folder.appending(path: "transcript.json"))
    #expect(try JSONDecoder().decode([Entry].self, from: raw) == [final])
    let markdown = try String(
      contentsOf: capture.folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(markdown == listed.markdown() && markdown.contains("[0:00] Final."))
  }

  @Test func aTranscriptSavedOnlyHalfwayReachesTheTimelineAtTheNextLaunch() async throws {
    let capture = try store.create(startedAt: startedAt)
    let note = Entry(time: 1, content: .note(text: "a"))
    _ = try store.add(note, to: capture)
    try store.saveChunks([Entry(time: 0, content: .transcript(text: "chunk"))], to: capture)
    let final = Entry(time: 0, content: .transcript(text: "Final."))
    let entries = capture.folder.appending(path: "entries.json").path
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: entries)
    #expect(throws: (any Error).self) { try store.saveTranscript([final], to: capture) }
    try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: entries)

    // The second read shows what the first one saved.
    for _ in 0..<2 {
      let listed = try #require(try await store.captures().first)
      #expect(listed.entries == [final, note] && listed.rawTranscript == [final])
    }

    #expect(
      try files(in: capture) == ["capture.json", "capture.md", "entries.json", "transcript.json"])
  }

  @Test(arguments: ["capture.json", "entries.json"])
  func aHalfSavedTranscriptWaitsUntilADamagedCaptureIsRepaired(file: String) async throws {
    let capture = try store.create(startedAt: startedAt)
    try store.saveChunks([Entry(time: 0, content: .transcript(text: "chunk"))], to: capture)
    let final = Entry(time: 0, content: .transcript(text: "Final."))
    try JSONEncoder().encode([final])
      .write(to: capture.folder.appending(path: ".transcript.json"))
    let damaged = capture.folder.appending(path: file)
    let good = try Data(contentsOf: damaged)
    try Data("cut short".utf8).write(to: damaged)
    let before = try contents(of: capture)

    #expect(try await store.captures().first?.damagedFiles.isEmpty == false)
    #expect(try contents(of: capture) == before)

    try good.write(to: damaged)
    #expect(try await store.captures().first?.entries == [final])
  }

  @Test(arguments: [true, false])
  func aFinalTranscriptIsKeptUntilDamagedEntriesAreRepaired(isRemoved: Bool) async throws {
    let capture = try store.create(startedAt: startedAt)
    try store.saveChunks([Entry(time: 0, content: .transcript(text: "chunk"))], to: capture)
    let entries = capture.folder.appending(path: "entries.json")
    let good = try Data(contentsOf: entries)
    if isRemoved {
      try FileManager.default.removeItem(at: entries)
    } else {
      try Data("cut short".utf8).write(to: entries)
    }
    let final = Entry(time: 0, content: .transcript(text: "Final."))
    #expect(throws: (any Error).self) { try store.saveTranscript([final], to: capture) }

    try good.write(to: entries)

    let listed = try #require(try await store.captures().first)
    #expect(listed.entries == [final] && listed.rawTranscript == [final])
  }

  @Test func aSaveKeepsEntriesThatTheFileMissesAndDuplicatesNone() async throws {
    var capture = try store.create(startedAt: startedAt)
    let note = Entry(time: 1, content: .note(text: "a"))
    _ = try store.add(note, to: capture)
    // A person can add the same note twice at the end of a capture.
    capture.entries = [note, note, Entry(time: 2, content: .star)]

    #expect(try store.saveChunks([], to: capture) == capture.entries)
  }

  @Test func aNoteEditedInAnotherAppReplacesTheOneKeetraHolds() async throws {
    var capture = try store.create(startedAt: startedAt)
    let kept = Entry(time: 1, content: .note(text: "kept"))
    let edited = Entry(time: 1, content: .note(text: "edited"))
    // Keetra holds the note that changed first, so it must not take the place of the other one.
    capture.entries = [Entry(time: 1, content: .note(text: "old")), kept]
    try JSONEncoder().encode([kept, edited])
      .write(to: capture.folder.appending(path: "entries.json"))

    #expect(try store.saveChunks([], to: capture) == [kept, edited])
  }

  @Test func whatWasAddedAfterABackupSurvivesAQuitBeforeTheRepair() async throws {
    var capture = try store.create(startedAt: startedAt)
    let first = Entry(time: 1, content: .note(text: "a"))
    let later = Entry(time: 2, content: .star)
    capture.entries = try store.add(first, to: capture)
    let entries = capture.folder.appending(path: "entries.json")
    let backup = try Data(contentsOf: entries)
    capture.entries = try store.add(later, to: capture)
    try Data("cut short".utf8).write(to: entries)
    let final = Entry(time: 0, content: .transcript(text: "Final."))
    #expect(throws: (any Error).self) { try store.saveTranscript([final], to: capture) }

    try backup.write(to: entries)

    // The second read shows what the first one saved.
    for _ in 0..<2 {
      let listed = try #require(try await store.captures().first)
      #expect(listed.entries == [final, first, later] && listed.rawTranscript == [final])
      let markdown = capture.folder.appending(path: "capture.md")
      #expect(try String(contentsOf: markdown, encoding: .utf8) == listed.markdown())
    }
    #expect(
      try files(in: capture) == ["capture.json", "capture.md", "entries.json", "transcript.json"])
  }

  @Test func aCorrectionKeepsItsTimeAndTheRawTranscript() async throws {
    var capture = try store.create(startedAt: startedAt)
    let raw = [
      Entry(time: 0, content: .transcript(text: "Hello word.")),
      Entry(time: 1, content: .transcript(text: "Second.")),
    ]
    capture.entries = try store.saveTranscript(raw, to: capture)
    let rawFile = try Data(contentsOf: capture.folder.appending(path: "transcript.json"))

    let edited = Entry(time: 0, content: .transcript(text: "Hello world."))
    #expect(try store.editTranscript(at: 0, to: "Hello world.", in: capture) == [edited, raw[1]])

    let listed = try #require(try await CaptureStore(root: store.root).captures().first)
    #expect(listed.entries == [edited, raw[1]] && listed.rawTranscript == raw)
    #expect(try Data(contentsOf: capture.folder.appending(path: "transcript.json")) == rawFile)
    let markdown = try String(
      contentsOf: capture.folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(markdown == listed.markdown() && markdown.contains("[0:00] Hello world."))
  }

  @Test func aCorrectionThatCannotBeSavedLeavesTheMarkdownUnchanged() async throws {
    let capture = try store.create(startedAt: .now)
    _ = try store.saveTranscript(
      [Entry(time: 1, content: .transcript(text: "Final."))], to: capture)
    let before = try contents(of: capture)
    let entries = capture.folder.appending(path: "entries.json").path
    // Locked in Finder, so only the second of the two writes fails.
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: entries)
    defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: entries) }

    #expect(throws: (any Error).self) {
      try store.editTranscript(at: 1, to: "Fixed.", in: capture)
    }

    #expect(try contents(of: capture) == before)
  }

  @Test func liveTextThatIsOnlyHalfSavedStaysInTheMarkdown() async throws {
    let capture = try store.create(startedAt: .now)
    try store.saveChunks([Entry(time: 0, content: .transcript(text: "One."))], to: capture)
    let entries = capture.folder.appending(path: "entries.json").path
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: entries)
    defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: entries) }

    #expect(throws: (any Error).self) {
      try store.saveChunks([Entry(time: 0, content: .transcript(text: "One. Two."))], to: capture)
    }

    let markdown = capture.folder.appending(path: "capture.md")
    #expect(try String(contentsOf: markdown, encoding: .utf8).contains("One. Two."))
  }

  @Test func markdownThatCannotBeReadDoesNotBlockASave() async throws {
    var capture = try store.create(startedAt: .now)
    capture.entries = try store.saveTranscript(
      [Entry(time: 1, content: .transcript(text: "Final."))], to: capture)
    let markdown = capture.folder.appending(path: "capture.md")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: markdown.path)

    _ = try store.editTranscript(at: 1, to: "Fixed.", in: capture)

    // The new file can keep the mode of the one it replaces.
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: markdown.path)
    #expect(try String(contentsOf: markdown, encoding: .utf8).contains("Fixed."))
  }

  @Test func aChainOfRenamesGivesEachCaptureItsOwnFolder() throws {
    let captures = try (0..<4).map {
      try store.create(startedAt: startedAt.addingTimeInterval(Double($0) * 60))
    }
    // The last one keeps its folder.
    for (index, name) in [(2, "Interview"), (1, captures[2].id), (0, captures[1].id)] {
      try FileManager.default.moveItem(
        at: captures[index].folder, to: store.root.appending(path: name))
    }

    let folders = try store.currentFolders(
      of: captures, waiting: [captures[1].id, captures[2].id, captures[3].id])

    #expect(
      captures.map { folders[$0.id]?.lastPathComponent }
        == [captures[1].id, captures[2].id, "Interview", captures[3].id])
  }

  @Test func aNewCaptureWithADeletedOnesFileNumberIsNotTakenForIt() throws {
    var deleted = try store.create(startedAt: startedAt)
    try FileManager.default.removeItem(at: deleted.folder)
    let recorded = try store.create(startedAt: startedAt.addingTimeInterval(60))
    deleted.place = recorded.place

    let folders = try store.currentFolders(of: [deleted, recorded], waiting: [recorded.id])

    #expect(folders.mapValues(\.lastPathComponent) == [recorded.id: recorded.id])
  }

  @Test func anotherCaptureUnderTheSameNameKeepsItsText() async throws {
    var capture = try store.create(startedAt: startedAt)
    capture.entries = try store.saveTranscript(
      [Entry(time: 1, content: .transcript(text: "One."))], to: capture)
    let other = try store.create(startedAt: startedAt.addingTimeInterval(60))
    _ = try store.saveTranscript([Entry(time: 1, content: .transcript(text: "Two."))], to: other)
    try FileManager.default.removeItem(at: capture.folder)
    try FileManager.default.moveItem(at: other.folder, to: capture.folder)

    let before = try contents(of: capture)

    #expect(throws: CaptureStore.OtherCapture.self) {
      try store.add(Entry(time: 3, content: .note(text: "a")), to: capture)
    }
    #expect(throws: CaptureStore.OtherCapture.self) {
      try store.editTranscript(at: 1, to: "Fixed.", in: capture)
    }
    #expect(throws: CaptureStore.OtherCapture.self) { try store.rename(capture, to: "Named") }
    #expect(throws: CaptureStore.OtherCapture.self) { try store.finish(capture, duration: 1) }
    #expect(throws: CaptureStore.OtherCapture.self) { try store.saveChunks([], to: capture) }
    #expect(throws: CaptureStore.OtherCapture.self) { try store.saveTranscript([], to: capture) }
    let file = try source("plan.txt", "one")
    await #expect(throws: CaptureStore.OtherCapture.self) {
      try await store.copyFile(file, into: capture)
    }
    #expect(throws: CaptureStore.OtherCapture.self) {
      try store.copyScreenshot(file, into: capture)
    }
    await #expect(throws: CaptureStore.OtherCapture.self) {
      try await store.export(capture, to: .temporaryDirectory)
    }
    #expect(throws: CaptureStore.OtherCapture.self) { try store.moveToTrash(capture) }

    #expect(try contents(of: capture) == before)
  }

  /// Without a readable `capture.json` in both folders, their dates can't tell them apart.
  @Test func swappingFoldersWithADamagedCaptureStopsAnExportAndATrash() async throws {
    let good = try store.create(startedAt: startedAt)
    let damaged = try store.create(startedAt: startedAt.addingTimeInterval(60))
    try Data("cut short".utf8).write(to: damaged.folder.appending(path: "capture.json"))
    let captures = try await store.captures()
    let aside = store.root.appending(path: "aside")
    try FileManager.default.moveItem(at: good.folder, to: aside)
    try FileManager.default.moveItem(at: damaged.folder, to: good.folder)
    try FileManager.default.moveItem(at: aside, to: damaged.folder)

    try #require(captures.count == 2)
    for capture in captures {
      await #expect(throws: CaptureStore.OtherCapture.self) {
        try await store.export(capture, to: .temporaryDirectory)
      }
      #expect(throws: CaptureStore.OtherCapture.self) { try store.moveToTrash(capture) }
    }
  }

  @Test func aCorrectionBringsBackAnEntryThatAnotherAppRemoved() async throws {
    var capture = try store.create(startedAt: .now)
    capture.entries = try store.saveTranscript(
      [Entry(time: 1, content: .transcript(text: "Final."))], to: capture)
    try Data("[]".utf8).write(to: capture.folder.appending(path: "entries.json"))

    let corrected = [Entry(time: 1, content: .transcript(text: "Fixed."))]
    #expect(try store.editTranscript(at: 1, to: "Fixed.", in: capture) == corrected)
    #expect(try await store.captures().first?.entries == corrected)
  }

  @Test func aDamagedRawTranscriptDoesNotHideTheCapture() async throws {
    let capture = try store.create(startedAt: startedAt)
    let entry = Entry(time: 0, content: .transcript(text: "Final."))
    _ = try store.saveTranscript([entry], to: capture)
    try Data("cut short".utf8).write(to: capture.folder.appending(path: "transcript.json"))

    let listed = try #require(try await store.captures().first)
    #expect(listed.entries == [entry] && listed.rawTranscript == nil)
  }

  @Test func keepsTwoFilesWithTheSameName() async throws {
    let capture = try store.create(startedAt: startedAt)
    for contents in ["one", "three"] {
      let content = try await store.copyFile(try source("plan.txt", contents), into: capture)
      _ = try store.add(Entry(time: 1, content: content), to: capture)
    }

    #expect(
      try await store.captures().first?.entries.map(\.content) == [
        .file(path: "files/plan.txt", size: 3), .file(path: "files/plan 2.txt", size: 5),
      ])
    let second = capture.folder.appending(path: "files/plan 2.txt")
    #expect(try String(contentsOf: second, encoding: .utf8) == "three")
  }

  @Test func screenshotsAndStarsAreKeptInTheTimeline() async throws {
    let capture = try store.create(startedAt: startedAt)
    for _ in 0..<2 {
      let content = try store.copyScreenshot(try source("Screenshot.png", "png"), into: capture)
      _ = try store.add(Entry(time: 1, content: content), to: capture)
    }
    _ = try store.add(Entry(time: 2, content: .star), to: capture)

    #expect(
      try await store.captures().first?.entries.map(\.content) == [
        .screenshot(path: "screenshots/Screenshot.png"),
        .screenshot(path: "screenshots/Screenshot 2.png"), .star,
      ])
    let second = capture.folder.appending(path: "screenshots/Screenshot 2.png")
    #expect(try String(contentsOf: second, encoding: .utf8) == "png")
  }

  @Test func copiesALockedFileAndALinkedFile() async throws {
    let capture = try store.create(startedAt: startedAt)
    let file = try source("plan.txt", "one")
    let link = file.deletingLastPathComponent().appending(path: "link.txt")
    try FileManager.default.createSymbolicLink(
      atPath: link.path, withDestinationPath: file.lastPathComponent)
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: file.path)

    for source in [file, link] {
      _ = try await store.copyFile(source, into: capture)
      let copy = capture.folder.appending(path: "files/\(source.lastPathComponent)")
      #expect(try String(contentsOf: copy, encoding: .utf8) == "one")
    }
    #expect(try filesAdded(to: capture) == ["link.txt", "plan.txt"])
  }

  @Test func aCopyOfProtectedFoldersCanBeDeleted() async throws {
    let capture = try store.create(startedAt: startedAt)
    let outside = try source("outside.txt", "one")
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let inner = folder.appending(path: "inner")
    try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      at: inner.appending(path: "link.txt"), withDestinationURL: outside)
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: outside.path)
    for protected in [inner, folder] { try addRule("everyone deny delete", to: protected) }

    let content = try await store.copyFile(folder, into: capture)
    #expect(try filesAdded(to: capture) == [folder.lastPathComponent])

    store.removeCopy(content, from: capture)
    #expect(try filesAdded(to: capture).isEmpty)
    let attributes = try FileManager.default.attributesOfItem(atPath: outside.path)
    #expect(attributes[.immutable] as? Bool == true)
  }

  @Test func aCopyWithALockedLinkAndALockedHiddenFileCanBeDeleted() async throws {
    let capture = try store.create(startedAt: startedAt)
    let outside = try source("outside.txt", "one")
    let folder = try source("._plan.txt", "one").deletingLastPathComponent()
    let link = folder.appending(path: "link.txt")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
    for item in [outside, link, folder.appending(path: "._plan.txt")] {
      try #require(lchflags(item.path, UInt32(UF_IMMUTABLE)) == 0)
    }

    let content = try await store.copyFile(folder, into: capture)
    store.removeCopy(content, from: capture)

    #expect(try filesAdded(to: capture).isEmpty)
    let attributes = try FileManager.default.attributesOfItem(atPath: outside.path)
    #expect(attributes[.immutable] as? Bool == true)
  }

  @Test func aFileIsAddedWhenItsCopyCannotBeLocked() async throws {
    let capture = try store.create(startedAt: startedAt)
    let copying = store.root.appending(path: ".copying")
    try FileManager.default.createDirectory(at: copying, withIntermediateDirectories: false)
    // A folder that can't be listed can't be opened for a lock either, but still takes files.
    try addRule("everyone deny list,directory_inherit,only_inherit", to: copying)
    let probe = copying.appending(path: "probe")
    try FileManager.default.createDirectory(at: probe, withIntermediateDirectories: false)
    #expect(throws: POSIXError.self) { try FileHandle.copyingLock(on: probe) }

    _ = try await store.copyFile(try source("plan.txt", "one"), into: capture)

    #expect(try filesAdded(to: capture) == ["plan.txt"])
    #expect(try FileManager.default.contentsOfDirectory(atPath: copying.path) == ["probe"])
  }

  @Test func aFullDiskIsReportedByTheFilesOwnName() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let volume = folder.appending(path: "volume")
    try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: true)
    let image = folder.appending(path: "small.dmg").path
    try run("/usr/bin/hdiutil", "create", "-quiet", "-size", "4m", "-fs", "HFS+", image)
    try run(
      "/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-mountpoint", volume.path, image)
    defer { try? run("/usr/bin/hdiutil", "detach", "-quiet", "-force", volume.path) }
    let store = CaptureStore(root: volume.appending(path: "Captures"))
    let capture = try store.create(startedAt: startedAt)
    let file = try source("plan.txt", String(repeating: "a", count: 8_000_000))

    let error = await #expect(throws: CocoaError.self) {
      try await store.copyFile(file, into: capture)
    }

    #expect(error?.code == .fileWriteOutOfSpace)
    let message = try #require(error).localizedDescription
    #expect(message.contains("“plan.txt”") && !message.contains(/[0-9A-F]{8}-/))
    let copying = store.root.appending(path: ".copying")
    #expect(try FileManager.default.contentsOfDirectory(atPath: copying.path).isEmpty)
  }

  @Test func aCopyOfAnAppendOnlyFileCanBeDeleted() async throws {
    let capture = try store.create(startedAt: startedAt)
    let file = try source("log.txt", "one")
    try FileManager.default.setAttributes([.appendOnly: true], ofItemAtPath: file.path)

    let content = try await store.copyFile(file.deletingLastPathComponent(), into: capture)

    store.removeCopy(content, from: capture)
    #expect(try filesAdded(to: capture).isEmpty)
  }

  @Test func aCopyOfItemsReadableOnlyThroughARuleCanBeOpened() async throws {
    let capture = try store.create(startedAt: startedAt)
    let folder = try source("plan.txt", "one").deletingLastPathComponent()
    let user = NSUserName()
    for item in [folder.appending(path: "plan.txt"), folder] {
      try addRule("user:\(user) allow read,execute,readattr,readextattr,readsecurity", to: item)
      try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: item.path)
    }

    let content = try await store.copyFile(folder, into: capture)
    let copy = capture.folder.appending(path: "files/\(folder.lastPathComponent)/plan.txt")
    #expect(try String(contentsOf: copy, encoding: .utf8) == "one")

    store.removeCopy(content, from: capture)
    #expect(try filesAdded(to: capture).isEmpty)
  }

  @Test func anExportLeavesOutTheUnsentNote() async throws {
    let capture = try store.create(startedAt: startedAt)
    try store.saveDraft("Not sent.", of: capture)
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)

    try await store.export(capture, to: directory)

    let exported = directory.appending(path: capture.id).path
    #expect(try FileManager.default.contentsOfDirectory(atPath: exported) == ["capture.json"])
    #expect(try await store.captures().first?.draft == "Not sent.")
  }

  @Test func anExportKeepsTheRulesOfASharedFolder() async throws {
    let capture = try store.create(startedAt: startedAt)
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    try addRule("group:staff allow read,file_inherit,directory_inherit", to: directory)

    try await store.export(capture, to: directory)

    let exported = directory.appending(path: "\(capture.id)/capture.json")
    let rules = acl_get_file(exported.path, ACL_TYPE_EXTENDED)
    defer { if let rules { acl_free(UnsafeMutableRawPointer(rules)) } }
    #expect(rules != nil)
  }

  @Test(arguments: [["", "inner"], ["inner"]])
  func aCopyOfReadOnlyFoldersCanBeDeleted(readOnly: [String]) async throws {
    let capture = try store.create(startedAt: startedAt)
    let folder = try readOnlyFolder(readOnly)

    let content = try await store.copyFile(folder, into: capture)
    let copy = capture.folder.appending(path: "files/\(folder.lastPathComponent)/inner/plan.txt")
    #expect(try String(contentsOf: copy, encoding: .utf8) == "one")

    store.removeCopy(content, from: capture)
    #expect(try filesAdded(to: capture).isEmpty)
  }

  @Test func aFailedCopyOfAReadOnlyFolderLeavesNothingBehind() async throws {
    let capture = try store.create(startedAt: startedAt)
    let folder = try readOnlyFolder(["inner"])
    let unreadable = folder.appending(path: "unreadable.txt")
    try Data().write(to: unreadable)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: unreadable.path)

    await #expect(throws: CocoaError.self) { try await store.copyFile(folder, into: capture) }

    let copying = store.root.appending(path: ".copying")
    #expect(try FileManager.default.contentsOfDirectory(atPath: copying.path).isEmpty)
  }

  @Test func aLaunchRemovesCopiesThatWereCutOff() async throws {
    let capture = try store.create(startedAt: startedAt)
    _ = try await store.copyFile(try source("plan.txt", "one"), into: capture)
    let copying = store.root.appending(path: ".copying")
    #expect(try FileManager.default.contentsOfDirectory(atPath: copying.path).isEmpty)
    for name in ["cut-off", "in-use"] {
      let folder = copying.appending(path: "\(name)/copy")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try addRule("everyone deny delete", to: folder)
      let readOnly = try readOnlyFolder(["", "inner"])
      try FileManager.default.copyItem(at: readOnly, to: folder.appending(path: "read-only"))
    }
    let lock = try FileHandle.copyingLock(on: copying.appending(path: "in-use"))
    defer { try? lock.close() }

    await store.removeCutOffCopies()

    #expect(try FileManager.default.contentsOfDirectory(atPath: copying.path) == ["in-use"])
    #expect(try await store.captures().map(\.id) == [capture.id])
  }

  @Test func aFileThatCannotBeCopiedLeavesNothingBehind() async throws {
    let capture = try store.create(startedAt: startedAt)
    let locked = try source("plan.txt", "one")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
    let missing = URL.temporaryDirectory.appending(path: UUID().uuidString)

    let error = await #expect(throws: CocoaError.self) {
      try await store.copyFile(locked, into: capture)
    }
    #expect(error?.code == .fileReadNoPermission)
    await #expect(throws: CocoaError.self) { try await store.copyFile(missing, into: capture) }
    #expect(try filesAdded(to: capture).isEmpty)
  }

  @Test func aLinkToAMissingFileIsReportedByItsOwnName() async throws {
    let capture = try store.create(startedAt: startedAt)
    let link = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "gone")

    let error = await #expect(throws: CocoaError.self) {
      try await store.copyFile(link, into: capture)
    }
    #expect(try #require(error).localizedDescription.contains(link.lastPathComponent))
  }

  @Test func anAliasIsCopiedAsTheFileItPointsTo() async throws {
    let capture = try store.create(startedAt: startedAt)
    let file = try source("plan.txt", "one")
    let alias = file.deletingLastPathComponent().appending(path: "plan.txt alias")
    try URL.writeBookmarkData(
      file.bookmarkData(options: .suitableForBookmarkFile), to: alias)

    #expect(
      try await store.copyFile(alias, into: capture) == .file(path: "files/plan.txt", size: 3))

    try FileManager.default.removeItem(at: file)
    await #expect(throws: (any Error).self) { try await store.copyFile(alias, into: capture) }
    #expect(try filesAdded(to: capture) == ["plan.txt"])
  }

  @Test func doesNotBringBackACaptureThatWasDeleted() async throws {
    let capture = try store.create(startedAt: startedAt)
    try FileManager.default.removeItem(at: capture.folder)

    let file = try source("plan.txt", "one")
    await #expect(throws: CocoaError.self) { try await store.copyFile(file, into: capture) }
    #expect(!FileManager.default.fileExists(atPath: capture.folder.path))
  }

  @Test func exportCopiesTheWholeFolderAndNeverOverwrites() async throws {
    let capture = try store.create(startedAt: startedAt)
    let content = try await store.copyFile(try source("plan.txt", "one"), into: capture)
    _ = try store.add(Entry(time: 1, content: content), to: capture)
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    try await store.export(capture, to: directory)
    try await store.export(capture, to: directory)

    let exported = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    #expect(exported == [capture.id, "\(capture.id) 2"])
    let original = try FileManager.default.subpathsOfDirectory(atPath: capture.folder.path)
    for name in exported {
      let copy = directory.appending(path: name).path
      #expect(
        try FileManager.default.subpathsOfDirectory(atPath: copy).sorted() == original.sorted())
    }
  }

  @Test func aCaptureWhoseEntriesWereRemovedIsDamaged() async throws {
    let capture = try store.create(startedAt: startedAt)
    let note = Entry(time: 1, content: .note(text: "a"))
    _ = try store.add(note, to: capture)
    try FileManager.default.removeItem(at: capture.folder.appending(path: "entries.json"))
    let markdown = capture.folder.appending(path: "capture.md")
    let before = try Data(contentsOf: markdown)

    #expect(try await store.captures().first?.damagedFiles == [.entries])
    #expect(throws: CaptureStore.UnreadableEntries.self) { try store.add(note, to: capture) }
    #expect(try Data(contentsOf: markdown) == before)
  }

  @Test(arguments: ["cut short", #"[{"time": 1e300, "content": {"note": {"text": "a"}}}]"#])
  func neverOverwritesEntriesItCannotRead(contents: String) async throws {
    let capture = try store.create(startedAt: startedAt)
    let file = capture.folder.appending(path: "entries.json")
    try Data(contents.utf8).write(to: file)

    let listed = try #require(try await store.captures().first)
    #expect(listed.damagedFiles == [.entries])
    #expect(listed.startedAt == startedAt)
    #expect(throws: (any Error).self) {
      try store.add(Entry(time: 1, content: .note(text: "a")), to: capture)
    }
    #expect(try String(contentsOf: file, encoding: .utf8) == contents)
  }

  private func source(_ name: String, _ contents: String) throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: name)
    try Data(contents.utf8).write(to: file)
    return file
  }

  /// A folder that holds `inner/plan.txt`. The folders at the given paths in it get mode 555.
  private func readOnlyFolder(_ paths: [String]) throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let inner = folder.appending(path: "inner")
    try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
    try Data("one".utf8).write(to: inner.appending(path: "plan.txt"))
    for path in paths {
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o555], ofItemAtPath: folder.appending(path: path).path)
    }
    return folder
  }

  private func addRule(_ rule: String, to item: URL) throws {
    try run("/bin/chmod", "+a", rule, item.path)
  }

  private func run(_ tool: String, _ arguments: String...) throws {
    let process = try Process.run(URL(filePath: tool), arguments: arguments)
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
  }

  private func filesAdded(to capture: Capture) throws -> [String] {
    try FileManager.default
      .contentsOfDirectory(atPath: capture.folder.appending(path: "files").path).sorted()
  }

  private func contents(of capture: Capture) throws -> [String: Data] {
    try Dictionary(
      uniqueKeysWithValues: files(in: capture).map {
        ($0, try Data(contentsOf: capture.folder.appending(path: $0)))
      })
  }

  private func files(in capture: Capture) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: capture.folder.path).sorted()
  }
}
