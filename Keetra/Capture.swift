import Foundation

struct Capture: Identifiable, Sendable {
  enum Audio: Equatable {
    /// The duration is nil when `capture.json` doesn't hold a usable one.
    case saved(duration: TimeInterval?)
    case unfinished
    case missing
  }

  let folder: URL
  let startedAt: Date
  var audio = Audio.missing
  /// In time order.
  var entries: [Entry] = []
  /// The final pass's output, which corrections never change. Empty until the pass is done,
  /// and when its file can't be read.
  var rawTranscript: [Entry] = []
  /// The audio is saved, and the final pass hasn't transcribed it yet.
  var isTranscriptPending = false

  var id: String { folder.lastPathComponent }
  var savedAudio: URL { folder.appending(path: "audio.m4a") }
  /// The file being recorded into. While it exists, it is the only complete copy of the audio: an
  /// `audio.m4a` beside it may be cut short.
  var workingAudio: URL { folder.appending(path: "recording.caf") }

  /// The raw text of the transcript entry at `time`. Nil while the final pass can still replace the
  /// text, and so a correction.
  func rawText(at time: TimeInterval) -> String? {
    guard !isTranscriptPending else { return nil }
    return rawTranscript.first { $0.time == time }.flatMap {
      if case .transcript(let text) = $0.content { text } else { nil }
    }
  }
}

struct CaptureDay: Identifiable {
  let start: Date
  let captures: [Capture]

  var id: Date { start }

  /// Newest day first, and newest capture first within a day.
  static func grouping(_ captures: [Capture], calendar: Calendar = .current) -> [CaptureDay] {
    Dictionary(grouping: captures) { calendar.startOfDay(for: $0.startedAt) }
      .map { CaptureDay(start: $0, captures: $1.sorted { $0.startedAt > $1.startedAt }) }
      .sorted { $0.start > $1.start }
  }
}
