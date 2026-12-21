import AVFoundation
import Testing

@testable import Keetra

struct CaptureStoreTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))
  private let startedAt = Date(timeIntervalSince1970: 1_797_750_000)

  @Test func finishedCaptureSurvivesARestart() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    #expect(try await store.finish(capture))

    let listed = try #require(try await CaptureStore(root: store.root).captures().first)
    #expect(listed.id == capture.id)
    #expect(listed.startedAt == startedAt)
    #expect(abs(try #require(duration(of: listed)) - 2) < 0.1)
    #expect(try files(in: capture) == [".transcript-pending", "audio.m4a", "capture.json"])
    #expect(try AVAudioFile(forReading: capture.savedAudio).length > 90_000)
  }

  @Test func recoversACaptureInterruptedWhileSaving() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    try Data("cut short".utf8).write(to: capture.savedAudio)

    #expect(try await store.recoverInterrupted().isEmpty)
    let listed = try #require(try await store.captures().first)
    #expect(abs(try #require(duration(of: listed)) - 2) < 0.1)
    #expect(try files(in: capture) == [".transcript-pending", "audio.m4a", "capture.json"])
  }

  @Test func leavesACaptureThatIsStillRecording() async throws {
    let capture = try store.create(startedAt: startedAt)
    let writer = try recordTwoSeconds(into: capture)

    #expect(try await store.recoverInterrupted().isEmpty)
    #expect(try files(in: capture) == ["capture.json", "recording.caf"])
    writer.close()
  }

  @Test func doesNotFinishACaptureThatAnotherCopyHolds() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    let lock = try FileHandle.recordingLock(on: capture.workingAudio)

    await #expect(throws: POSIXError.self) { try await store.finish(capture) }
    #expect(try files(in: capture) == ["capture.json", "recording.caf"])
    withExtendedLifetime(lock) {}
  }

  @Test func twoCopiesCanRecoverAtOnce() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()

    async let first = store.recoverInterrupted()
    async let second = store.recoverInterrupted()
    let failures = try await first + second
    #expect(failures.isEmpty)
    #expect(try files(in: capture) == [".transcript-pending", "audio.m4a", "capture.json"])
  }

  @Test(arguments: ["", "not audio"])
  func keepsARecordingThatCannotBeRead(contents: String) async throws {
    let capture = try store.create(startedAt: startedAt)
    try Data(contents.utf8).write(to: capture.workingAudio)

    let failures = try await store.recoverInterrupted()
    #expect(failures.count == 1 && failures.first is CaptureStore.UnreadableRecording)
    #expect(try files(in: capture).contains("recording.caf"))
    #expect(try await store.captures().first?.audio == .unfinished)
  }

  @Test func keepsARecordingThatWasCutShort() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    let file = try FileHandle(forUpdating: capture.workingAudio)
    let half = try file.seekToEnd() / 2
    try file.truncate(atOffset: half)
    try file.close()

    let failures = try await store.recoverInterrupted()
    #expect(failures.count == 1 && failures.first is CaptureStore.UnreadableRecording)
    #expect(try files(in: capture) == ["capture.json", "recording.caf"])
  }

  @Test(arguments: ["1e19", "1e300", "-5"])
  func ignoresADurationThatCannotBeReal(duration: String) async throws {
    let capture = try store.create(startedAt: startedAt)
    try Data().write(to: capture.savedAudio)
    try Data(#"{"startedAt": "2026-12-20T10:00:00Z", "duration": \#(duration)}"#.utf8)
      .write(to: capture.folder.appending(path: "capture.json"))

    #expect(try await store.captures().first?.audio == .saved(duration: nil))
  }

  @Test func listsACaptureWhoseRecordingNeverStarted() async throws {
    let capture = try store.create(startedAt: startedAt)

    #expect(try await store.recoverInterrupted().isEmpty)
    #expect(try await store.captures().map(\.audio) == [.missing])
    #expect(try files(in: capture) == ["capture.json"])
  }

  @Test func removesACaptureWithoutAudio() async throws {
    let capture = try store.create(startedAt: startedAt)
    try AudioWriter(file: capture.workingAudio).close()

    #expect(try await !store.finish(capture))
    #expect(try await store.captures().isEmpty)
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

  @Test func finishingKeepsEntries() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    _ = try store.add(Entry(time: 1, content: .note(text: "a")), to: capture)

    #expect(try await store.finish(capture))
    #expect(try await store.captures().first?.entries.count == 1)
  }

  @Test func theFinalPassReplacesTheChunksAndKeepsNotes() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    let note = Entry(time: 1, content: .note(text: "a"))
    _ = try store.add(note, to: capture)
    try store.saveChunks([Entry(time: 0, content: .transcript(text: "chunk"))], to: capture)
    #expect(try await store.finish(capture))
    #expect(try await store.captures().first?.isTranscriptPending == true)

    let final = Entry(time: 0, content: .transcript(text: "Final."))
    #expect(try store.saveTranscript([final], to: capture) == [final, note])

    let listed = try #require(try await store.captures().first)
    #expect(listed.entries == [final, note] && !listed.isTranscriptPending)
    let raw = try Data(contentsOf: capture.folder.appending(path: "transcript.json"))
    #expect(try JSONDecoder().decode([Entry].self, from: raw) == [final])
    let markdown = try String(
      contentsOf: capture.folder.appending(path: "capture.md"), encoding: .utf8)
    #expect(markdown == listed.markdown() && markdown.contains("[0:00] Final."))
  }

  @Test func aTranscriptCanBeSavedAfterAnotherCopyFinishedTheCapture() async throws {
    let capture = try store.create(startedAt: startedAt)
    try recordTwoSeconds(into: capture).close()
    #expect(try await store.finish(capture))
    let final = Entry(time: 0, content: .transcript(text: "Final."))
    _ = try store.saveTranscript([final], to: capture)

    #expect(try store.saveTranscript([final], to: capture) == [final])
    #expect(try await store.captures().first?.isTranscriptPending == false)
  }

  @Test func keepsNotesOfACaptureWithoutAudio() async throws {
    let capture = try store.create(startedAt: startedAt)
    try AudioWriter(file: capture.workingAudio).close()
    _ = try store.add(Entry(time: 1, content: .note(text: "a")), to: capture)

    #expect(try await !store.finish(capture))
    #expect(try files(in: capture) == ["capture.json", "capture.md", "entries.json"])
    #expect(try await store.captures().map(\.audio) == [.missing])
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
    let lock = try FileHandle.recordingLock(on: copying.appending(path: "in-use"))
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

  @Test(arguments: ["cut short", #"[{"time": 1e300, "content": {"note": {"text": "a"}}}]"#])
  func neverOverwritesEntriesItCannotRead(contents: String) async throws {
    let capture = try store.create(startedAt: startedAt)
    let file = capture.folder.appending(path: "entries.json")
    try Data(contents.utf8).write(to: file)

    #expect(try await store.captures().isEmpty)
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
    let chmod = try Process.run(
      URL(filePath: "/bin/chmod"), arguments: ["+a", rule, item.path])
    chmod.waitUntilExit()
    #expect(chmod.terminationStatus == 0)
  }

  private func filesAdded(to capture: Capture) throws -> [String] {
    try FileManager.default
      .contentsOfDirectory(atPath: capture.folder.appending(path: "files").path).sorted()
  }

  private func recordTwoSeconds(into capture: Capture) throws -> AudioWriter {
    let writer = try AudioWriter(file: capture.workingAudio)
    for _ in 0..<20 { _ = try writer.append(tone(seconds: 0.1)) }
    return writer
  }

  private func duration(of capture: Capture) -> TimeInterval? {
    if case .saved(let duration) = capture.audio { duration } else { nil }
  }

  private func files(in capture: Capture) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: capture.folder.path).sorted()
  }
}
