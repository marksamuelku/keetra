import AVFoundation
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
    try writeMetadata(of: capture)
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
          return Capture(
            folder: folder, startedAt: metadata.startedAt, duration: metadata.duration)
        } catch {
          Self.logger.error("Skipped a folder without readable metadata: \(error)")
          return nil
        }
      }
  }

  /// Turns the working audio into `audio.m4a`. The working audio is deleted last, so a crash at any
  /// point leaves a capture that can be finished again. Returns false, and removes the folder, when no
  /// audio was recorded.
  func finish(_ capture: Capture) async throws -> Bool {
    if try AVAudioFile(forReading: capture.workingAudio).length == 0 {
      try FileManager.default.removeItem(at: capture.folder)
      return false
    }
    if FileManager.default.fileExists(atPath: capture.audio.path) {
      try FileManager.default.removeItem(at: capture.audio)
    }
    guard
      let export = AVAssetExportSession(
        asset: AVURLAsset(url: capture.workingAudio), presetName: AVAssetExportPresetAppleM4A)
    else { throw CocoaError(.fileReadCorruptFile) }
    try await export.export(to: capture.audio, as: .m4a)

    var finished = capture
    finished.duration = try await AVURLAsset(url: capture.audio).load(.duration).seconds
    try writeMetadata(of: finished)
    try FileManager.default.removeItem(at: capture.workingAudio)
    return true
  }

  /// Finishes the captures that a quit or crash interrupted. Returns false when one couldn't be
  /// finished; its working audio is kept.
  func recoverInterrupted() async throws -> Bool {
    var recoveredAll = true
    for capture in try await captures()
    where FileManager.default.fileExists(atPath: capture.workingAudio.path) {
      do {
        // Another running copy of Keetra, such as a debug build, may still be recording into it.
        guard let lock = try FileHandle.recordingLock(on: capture.workingAudio) else { continue }
        defer { try? lock.close() }
        _ = try await finish(capture)
      } catch {
        Self.logger.error("Couldn't finish an interrupted capture: \(error)")
        recoveredAll = false
      }
    }
    return recoveredAll
  }

  private func writeMetadata(of capture: Capture) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(Metadata(startedAt: capture.startedAt, duration: capture.duration))
      .write(to: metadataFile(in: capture.folder), options: .atomic)
  }

  private func metadataFile(in folder: URL) -> URL { folder.appending(path: "capture.json") }
}

extension FileHandle {
  /// Marks a file as being recorded into, across processes, until the handle closes. The system
  /// closes it when the process ends, so a crash never leaves a lock behind. Returns nil when
  /// another handle holds the lock.
  static func recordingLock(on file: URL) throws -> FileHandle? {
    let descriptor = open(file.path, O_RDONLY | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
    if descriptor < 0 {
      guard errno == EWOULDBLOCK else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      return nil
    }
    return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  }
}
