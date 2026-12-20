import Foundation

struct Capture: Identifiable, Sendable {
  let folder: URL
  let startedAt: Date
  /// Nil until the recording is saved as `audio.m4a`.
  var duration: TimeInterval?

  var id: String { folder.lastPathComponent }
  var audio: URL { folder.appending(path: "audio.m4a") }
  /// The file being recorded into. While it exists, it is the only complete copy of the audio: an
  /// `audio.m4a` beside it may be cut short.
  var workingAudio: URL { folder.appending(path: "recording.caf") }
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
