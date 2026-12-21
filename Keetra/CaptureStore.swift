import Foundation
import os

/// Reads and writes the capture folders, which are the only record of what was captured.
struct CaptureStore: Sendable {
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
          do {
            capture.rawTranscript = try JSONDecoder().decode(
              [Entry].self, from: Data(contentsOf: rawTranscriptFile(in: folder)))
          } catch CocoaError.fileReadNoSuchFile {
            // The final pass hasn't run yet.
          } catch {
            Self.logger.error("Couldn't read a raw transcript: \(error)")
          }
          // Any tool can edit the file, and formatting an absurd duration traps. 1e9 s is 31 years.
          capture.duration = metadata.duration.flatMap { (0..<1e9).contains($0) ? $0 : nil }
          return capture
        } catch {
          Self.logger.error("Skipped a folder with unreadable metadata or entries: \(error)")
          return nil
        }
      }
  }

  /// Saves the length of a recording that has stopped.
  func finish(_ capture: Capture, duration: TimeInterval) throws {
    try write(Metadata(startedAt: capture.startedAt, duration: duration), to: capture.folder)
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

  /// Keeps the live chunks until the final pass replaces them, or for good when Keetra quits first.
  /// Like `add`, it must not run twice at
  /// once for one capture.
  func saveChunks(_ chunks: [Entry], to capture: Capture) throws {
    try write(
      entries(in: capture.folder).replacingTranscript(with: chunks), to: capture)
  }

  /// Saves the final pass's output as the raw transcript, puts it in the timeline and returns all of
  /// the capture's entries. Like `add`, it must not run twice at once for one capture.
  func saveTranscript(_ transcript: [Entry], to capture: Capture) throws -> [Entry] {
    let entries = try entries(in: capture.folder).replacingTranscript(with: transcript)
    try encode(transcript).write(to: rawTranscriptFile(in: capture.folder), options: .atomic)
    try write(entries, to: capture)
    return entries
  }

  /// Puts the person's text in the transcript entry at `time` and returns all of the capture's
  /// entries. The raw transcript doesn't change. Like `add`, it must not run twice at once for one
  /// capture.
  func editTranscript(at time: TimeInterval, to text: String, in capture: Capture) throws
    -> [Entry]
  {
    let entries = try entries(in: capture.folder).map { entry in
      entry.isTranscript && entry.time == time
        ? Entry(time: time, content: .transcript(text: text)) : entry
    }
    try write(entries, to: capture)
    return entries
  }

  /// Copies a file into the capture's folder. `add` then puts it in the timeline.
  func copyFile(_ file: URL, into capture: Capture) async throws -> Entry.Content {
    let copy = try copy(file, into: subfolder(filesFolder(in: capture.folder)))
    let size = try copy.resourceValues(forKeys: [.fileSizeKey]).fileSize
    return .file(path: "files/\(copy.lastPathComponent)", size: size.map(Int64.init))
  }

  /// Copies an image into the capture's `screenshots/`. `add` then puts it in the timeline.
  func copyScreenshot(_ image: URL, into capture: Capture) throws -> Entry.Content {
    let copy = try copy(image, into: subfolder(capture.folder.appending(path: "screenshots")))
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
    _ = try copy(capture.folder, into: directory)
  }

  /// Never overwrites: a second `plan.txt` becomes `plan 2.txt`.
  private func copy(_ source: URL, into directory: URL) throws -> URL {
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
    // Under a hidden name first, so a copy that is cut off never looks complete.
    let partial = directory.appending(path: ".\(UUID().uuidString)")
    defer { try? fileManager.removeItem(at: partial) }
    try fileManager.copyItem(at: original, to: partial)
    // A file locked in Finder stays locked when copied, and then can't be moved.
    try fileManager.setAttributes([.immutable: false], ofItemAtPath: partial.path)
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

  private func metadataFile(in folder: URL) -> URL { folder.appending(path: "capture.json") }
  private func entriesFile(in folder: URL) -> URL { folder.appending(path: "entries.json") }
  private func rawTranscriptFile(in folder: URL) -> URL {
    folder.appending(path: "transcript.json")
  }
  private func filesFolder(in folder: URL) -> URL { folder.appending(path: "files") }
}
