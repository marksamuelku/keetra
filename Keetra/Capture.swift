import Foundation

struct Capture: Identifiable, Sendable {
  let folder: URL
  let startedAt: Date
  /// The recording's length. Nil when `capture.json` doesn't hold a usable one, as after a crash
  /// during the recording.
  var duration: TimeInterval?
  /// In time order.
  var entries: [Entry] = []

  var id: String { folder.lastPathComponent }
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
