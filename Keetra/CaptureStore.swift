import AVFoundation
import os

/// Reads and writes the capture folders, which are the only record of what was captured.
struct CaptureStore: Sendable {
  struct UnreadableRecording: Error {}

  private struct Metadata: Codable {
    let startedAt: Date
    var duration: TimeInterval?
  }

  private static let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "captures")

  let root: URL

  func create(startedAt: Date) throws -> Capture {
    let time = startedAt.formatted(
      Date.VerbatimFormatStyle(
        format: """
          \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \
          \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\
          \(minute: .twoDigits).\(second: .twoDigits)
          """,
        timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    // Two captures can share a second, or an hour when the clocks go back.
    let folder = root.appending(path: "\(time) \(UUID().uuidString.prefix(4))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let capture = Capture(folder: folder, startedAt: startedAt)
    try write(Metadata(startedAt: startedAt), to: folder)
    return capture
  }

  func captures() async throws -> [Capture] {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try FileManager.default
      .contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
      .compactMap { folder in
        do {
          let metadata = try decoder.decode(
            Metadata.self, from: Data(contentsOf: metadataFile(in: folder)))
          var capture = Capture(folder: folder, startedAt: metadata.startedAt)
          capture.entries = try entries(in: folder)
          if FileManager.default.fileExists(atPath: capture.workingAudio.path) {
            capture.audio = .unfinished
          } else if FileManager.default.fileExists(atPath: capture.savedAudio.path) {
            // Any tool can edit the file, and formatting an absurd duration traps. 1e9 s is 31 years.
            let duration = metadata.duration.flatMap { (0..<1e9).contains($0) ? $0 : nil }
            capture.audio = .saved(duration: duration)
            capture.isTranscriptPending = FileManager.default.fileExists(
              atPath: pendingMark(in: folder).path)
          }
          return capture
        } catch {
          Self.logger.error("Skipped a folder with unreadable metadata or entries: \(error)")
          return nil
        }
      }
  }

  /// Turns the working audio into `audio.m4a`. The working audio is deleted last, so a crash at any
  /// point leaves a capture that can be finished again. Returns false when no audio was recorded, and
  /// then removes the folder unless notes or files were added to it. Throws `EAGAIN` while another
  /// copy of Keetra, such as a debug build, records into it or finishes it.
  func finish(_ capture: Capture) async throws -> Bool {
    let lock = try FileHandle.recordingLock(on: capture.workingAudio)
    defer { try? lock.close() }
    let recording: AVAudioFile
    do {
      recording = try AVAudioFile(forReading: capture.workingAudio)
    } catch {
      Self.logger.error("Couldn't read a recording: \(error)")
      throw UnreadableRecording()
    }
    if recording.length == 0 {
      let hasAdditions = [entriesFile(in: capture.folder), filesFolder(in: capture.folder)]
        .contains { FileManager.default.fileExists(atPath: $0.path) }
      try FileManager.default.removeItem(at: hasAdditions ? capture.workingAudio : capture.folder)
      return false
    }
    // A file cut short still opens, and its export then fails with an error that names no cause.
    let declaredSize =
      recording.length * Int64(recording.fileFormat.streamDescription.pointee.mBytesPerFrame)
    let size = try capture.workingAudio.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    if declaredSize > size { throw UnreadableRecording() }
    if FileManager.default.fileExists(atPath: capture.savedAudio.path) {
      try FileManager.default.removeItem(at: capture.savedAudio)
    }
    guard
      let export = AVAssetExportSession(
        asset: AVURLAsset(url: capture.workingAudio), presetName: AVAssetExportPresetAppleM4A)
    else { throw CocoaError(.fileReadCorruptFile) }
    try await export.export(to: capture.savedAudio, as: .m4a)

    let duration = try await AVURLAsset(url: capture.savedAudio).load(.duration).seconds
    try write(Metadata(startedAt: capture.startedAt, duration: duration), to: capture.folder)
    try Data().write(to: pendingMark(in: capture.folder))
    try FileManager.default.removeItem(at: capture.workingAudio)
    return true
  }

  /// Finishes the captures that a quit or crash interrupted. Returns an error for each one that
  /// couldn't be finished; its working audio is kept.
  func recoverInterrupted() async throws -> [any Error] {
    var failures: [any Error] = []
    for capture in try await captures() where capture.audio == .unfinished {
      do {
        _ = try await finish(capture)
      } catch let error as POSIXError where error.code == .EAGAIN || error.code == .ENOENT {
        // Another copy holds it, or finished it after this one listed the folders.
        continue
      } catch {
        Self.logger.error("Couldn't finish an interrupted capture: \(error)")
        failures.append(error)
      }
    }
    return failures
  }

  /// Saves the entry and returns all of the capture's entries. It must not run twice at once for one
  /// capture, or one of the two entries is lost.
  func add(_ entry: Entry, to capture: Capture) throws -> [Entry] {
    var entries = try entries(in: capture.folder)
    let index = entries.firstIndex { $0.time > entry.time } ?? entries.endIndex
    entries.insert(entry, at: index)
    try write(entries, to: capture)
    return entries
  }

  /// Keeps the live chunks until the final pass replaces them. Like `add`, it must not run twice at
  /// once for one capture.
  func saveChunks(_ chunks: [Entry], to capture: Capture) throws {
    try write(
      entries(in: capture.folder).replacingTranscript(with: chunks), to: capture)
  }

  /// Saves the final pass's output as the raw transcript, puts it in the timeline and returns all of
  /// the capture's entries. Like `add`, it must not run twice at once for one capture.
  func saveTranscript(_ transcript: [Entry], to capture: Capture) throws -> [Entry] {
    let entries = try entries(in: capture.folder).replacingTranscript(with: transcript)
    try encode(transcript)
      .write(to: capture.folder.appending(path: "transcript.json"), options: .atomic)
    try write(entries, to: capture)
    // Last, so a crash before this point only means that the pass runs again.
    do {
      try FileManager.default.removeItem(at: pendingMark(in: capture.folder))
    } catch CocoaError.fileNoSuchFile {
      // Another copy of Keetra, or an earlier pass, has already finished this capture.
    }
    return entries
  }

  /// Copies a file into the capture's folder. `add` then puts it in the timeline.
  func copyFile(_ file: URL, into capture: Capture) async throws -> Entry.Content {
    let copy = try copyWhole(file, into: subfolder(filesFolder(in: capture.folder)))
    let size = try copy.resourceValues(forKeys: [.fileSizeKey]).fileSize
    return .file(path: "files/\(copy.lastPathComponent)", size: size.map(Int64.init))
  }

  /// Copies an image into the capture's `screenshots/`. `add` then puts it in the timeline.
  func copyScreenshot(_ image: URL, into capture: Capture) throws -> Entry.Content {
    let copy = try copyWhole(image, into: subfolder(capture.folder.appending(path: "screenshots")))
    return .screenshot(path: "screenshots/\(copy.lastPathComponent)")
  }

  /// Undoes `copyFile` or `copyScreenshot` for a file that couldn't be put in the timeline.
  func removeCopy(_ content: Entry.Content, from capture: Capture) {
    let path: String
    switch content {
    case .file(let filePath, _), .screenshot(let filePath): path = filePath
    case .transcript, .note, .star: return
    }
    do {
      try FileManager.default.removeItem(at: capture.folder.appending(path: path))
    } catch {
      Self.logger.error("Couldn't remove a copy: \(error)")
    }
  }

  func export(_ capture: Capture, to directory: URL) async throws {
    let partial = directory.appending(path: ".\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: partial) }
    _ = try copy(capture.folder, into: directory, by: partial) {
      // A folder locked in Finder stays locked when copied, and then can't be moved. The rest stays,
      // because a shared folder gives its rules to what is put in it.
      try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: partial.path)
    }
  }

  /// Copies outside the capture first, so a copy cut off by a quit or a crash is never in an export.
  private func copyWhole(_ source: URL, into directory: URL) throws -> URL {
    let staging = copyingFolder.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    let lock = try FileHandle.recordingLock(on: staging)
    defer {
      try? removeProtection(from: staging)
      try? FileManager.default.removeItem(at: staging)
      try? lock.close()
    }
    let partial = staging.appending(path: source.lastPathComponent)
    return try copy(source, into: directory, by: partial) { try removeProtection(from: partial) }
  }

  /// Deletes what a quit or crash left of files that were being added. It can take seconds.
  func removeCutOffCopies() async {
    let folders =
      (try? FileManager.default.contentsOfDirectory(
        at: copyingFolder, includingPropertiesForKeys: nil)) ?? []
    for folder in folders {
      do {
        let lock = try FileHandle.recordingLock(on: folder)
        defer { try? lock.close() }
        try removeProtection(from: folder)
        try FileManager.default.removeItem(at: folder)
      } catch let error as POSIXError where error.code == .EAGAIN {
        // Another copy of Keetra is still copying into it.
        continue
      } catch {
        Self.logger.error("Couldn't remove a copy that was cut off: \(error)")
      }
    }
  }

  /// Lets the owner open, move and delete a copy. A copy keeps the lock that Finder puts on a file,
  /// the rule against deleting that macOS puts on folders such as Desktop, and a read-only mode.
  private func removeProtection(from copy: URL) throws {
    var item: URL? = copy
    let contents = FileManager.default.enumerator(at: copy, includingPropertiesForKeys: nil)
    while let path = item?.path {
      // Most files need no change, and writing one anyway doubles the time to add a large folder.
      var info = stat()
      if lstat(path, &info) != 0 { throw lastError() }
      // The calls below follow a link, and would change the person's own file.
      if info.st_mode & S_IFMT != S_IFLNK {
        let locks = UInt32(UF_IMMUTABLE | UF_APPEND)
        if info.st_flags & locks != 0, chflags(path, info.st_flags & ~locks) != 0 {
          throw lastError()
        }
        try removeRules(from: path)
        // One of the removed rules can be all that let the person read the original.
        let needed = info.st_mode & S_IFMT == S_IFDIR ? S_IRWXU : S_IRUSR
        if info.st_mode & needed != needed, chmod(path, info.st_mode & ~S_IFMT | needed) != 0 {
          throw lastError()
        }
      }
      item = contents?.nextObject() as? URL
    }
  }

  private func removeRules(from path: String) throws {
    if let rules = acl_get_file(path, ACL_TYPE_EXTENDED) {
      acl_free(UnsafeMutableRawPointer(rules))
    } else if errno == ENOENT {
      // The file has no rules.
      return
    }
    let noRules = acl_init(0)
    defer { acl_free(UnsafeMutableRawPointer(noRules)) }
    // Some drives that can hold a home folder have no such rules, and refuse the call.
    if acl_set_file(path, ACL_TYPE_EXTENDED, noRules) != 0, errno != ENOTSUP { throw lastError() }
  }

  private func lastError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

  /// Never overwrites: a second `plan.txt` becomes `plan 2.txt`. The copy is made at `partial`, on
  /// the same volume, and then moved, so a copy that is cut off never looks complete. `prepare` runs
  /// before the move. The caller removes `partial` when this throws.
  private func copy(
    _ source: URL, into directory: URL, by partial: URL, prepare: () throws -> Void
  ) throws -> URL {
    let fileManager = FileManager.default
    // The system's own errors for these two name the hidden copy and blame the destination.
    guard fileManager.fileExists(atPath: source.path) else {
      throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: source.path])
    }
    let linked = source.resolvingSymlinksInPath()
    let original = try URL(
      resolvingAliasFileAt: linked, options: [.withoutUI, .withoutMounting])
    guard fileManager.isReadableFile(atPath: original.path) else {
      throw CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: source.path])
    }
    try fileManager.copyItem(at: original, to: partial)
    try prepare()
    // Finder names an alias "plan.md alias", which hides the file's type.
    let name = (original.path == linked.path ? source : original).lastPathComponent as NSString
    var copy = directory.appending(path: name as String)
    var number = 1
    while true {
      do {
        try fileManager.moveItem(at: partial, to: copy)
        return copy
      } catch CocoaError.fileWriteFileExists {
        number += 1
        // NSString, because URL takes the ".07 ABCD" that ends a capture's folder name for an
        // extension.
        let suffix = name.pathExtension.isEmpty ? "" : ".\(name.pathExtension)"
        copy = directory.appending(path: "\(name.deletingPathExtension) \(number)\(suffix)")
      }
    }
  }

  private func subfolder(_ folder: URL) throws -> URL {
    do {
      // Without intermediate directories, so a capture deleted in Finder doesn't come back empty.
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    } catch CocoaError.fileWriteFileExists {}
    return folder
  }

  private func entries(in folder: URL) throws -> [Entry] {
    let file = entriesFile(in: folder)
    guard FileManager.default.fileExists(atPath: file.path) else { return [] }
    let entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))
    // Any tool can edit the file, and formatting an absurd time traps. 1e9 s is 31 years.
    guard entries.allSatisfy({ (0..<1e9).contains($0.time) }) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return entries
  }

  private func write(_ entries: [Entry], to capture: Capture) throws {
    var capture = capture
    capture.entries = entries
    let data = try encode(entries)
    try Data(capture.markdown().utf8)
      .write(to: capture.folder.appending(path: "capture.md"), options: .atomic)
    // Last, because this file decides which entries exist.
    try data.write(to: entriesFile(in: capture.folder), options: .atomic)
  }

  private func encode(_ entries: [Entry]) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(entries)
  }

  private func write(_ metadata: Metadata, to folder: URL) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(metadata).write(to: metadataFile(in: folder), options: .atomic)
  }

  /// Hidden, so it isn't listed as a capture.
  private var copyingFolder: URL { root.appending(path: ".copying") }
  private func metadataFile(in folder: URL) -> URL { folder.appending(path: "capture.json") }
  private func entriesFile(in folder: URL) -> URL { folder.appending(path: "entries.json") }
  private func pendingMark(in folder: URL) -> URL { folder.appending(path: ".transcript-pending") }
  private func filesFolder(in folder: URL) -> URL { folder.appending(path: "files") }
}

extension FileHandle {
  /// Marks a file as being recorded into, or a folder as being copied into, across processes, until
  /// the handle closes. The system closes it when the process ends, so a crash never leaves a lock
  /// behind. Throws `EAGAIN` when another handle holds the lock.
  static func recordingLock(on file: URL) throws -> FileHandle {
    let descriptor = open(file.path, O_RDONLY | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
    if descriptor < 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  }
}
