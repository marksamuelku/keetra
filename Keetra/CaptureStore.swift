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
          if FileManager.default.fileExists(atPath: capture.workingAudio.path) {
            capture.audio = .unfinished
          } else if FileManager.default.fileExists(atPath: capture.savedAudio.path) {
            // Any tool can edit the file, and formatting an absurd duration traps. 1e9 s is 31 years.
            let duration = metadata.duration.flatMap { (0..<1e9).contains($0) ? $0 : nil }
            capture.audio = .saved(duration: duration)
          }
          return capture
        } catch {
          Self.logger.error("Skipped a folder without readable metadata: \(error)")
          return nil
        }
      }
  }

  /// Turns the working audio into `audio.m4a`. The working audio is deleted last, so a crash at any
  /// point leaves a capture that can be finished again. Returns false, and removes the folder, when no
  /// audio was recorded. Throws `EAGAIN` while another copy of Keetra, such as a debug build, records
  /// into it or finishes it.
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
      try FileManager.default.removeItem(at: capture.folder)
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

  private func write(_ metadata: Metadata, to folder: URL) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(metadata).write(to: metadataFile(in: folder), options: .atomic)
  }

  private func metadataFile(in folder: URL) -> URL { folder.appending(path: "capture.json") }
}

extension FileHandle {
  /// Marks a file as being recorded into, across processes, until the handle closes. The system
  /// closes it when the process ends, so a crash never leaves a lock behind. Throws `EAGAIN` when
  /// another handle holds the lock.
  static func recordingLock(on file: URL) throws -> FileHandle {
    let descriptor = open(file.path, O_RDONLY | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
    if descriptor < 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  }
}
