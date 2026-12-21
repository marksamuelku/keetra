import Foundation

struct Capture: Identifiable, Sendable {
  enum DamagedFile: String {
    case metadata = "capture.json"
    case entries = "entries.json"
  }

  let folder: URL
  let startedAt: Date
  /// The recording's length. Nil when `capture.json` doesn't hold a usable one, as after a crash
  /// during the recording.
  var duration: TimeInterval?
  /// In time order.
  var entries: [Entry] = []
  /// The files that can't be read. `entries.json` also counts when it is missing beside a `capture.md`,
  /// because the first entry writes both. With `metadata`, `startedAt` is when the folder was
  /// created. With `entries`, `entries` holds only what was in memory when the recording stopped.
  var damagedFiles: Set<DamagedFile> = []
  /// The final pass's output, which corrections never change. Empty until the pass is done,
  /// and when its file can't be read.
  var rawTranscript: [Entry] = []

  var id: String { folder.lastPathComponent }

  /// In timeline order.
  var screenshots: [URL] {
    entries.compactMap { entry in
      if case .screenshot(let path) = entry.content { folder.appending(path: path) } else { nil }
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
