import Foundation
import NaturalLanguage

struct Capture: Identifiable, Sendable {
  enum DamagedFile: String {
    case metadata = "capture.json"
    case entries = "entries.json"
  }

  /// Changes when the person renames it in Finder.
  var folder: URL
  let startedAt: Date
  /// False for a capture that the person made without recording. True when `capture.json` can't be read.
  var hasRecording = true
  /// Where the folder was when the capture was read or made.
  var place: CaptureStore.Place?
  /// What the person called it, from `name(from:)`. Nil shows the automatic heading.
  var name: String?
  /// The recording's length. Nil when `capture.json` doesn't hold a usable one, as after a crash
  /// during the recording, and without a recording.
  var duration: TimeInterval?
  /// In time order.
  var entries: [Entry] = []
  /// The files that can't be read. `entries.json` also counts when it is missing beside a `capture.md`,
  /// because the first entry writes both. With `metadata`, `startedAt` is when the folder was
  /// created. With `entries`, `entries` holds only what was in memory when the recording stopped.
  var damagedFiles: Set<DamagedFile> = []
  /// The final pass's output, which corrections never change. Nil until the pass is done, and when its
  /// file can't be read. Empty when the pass found no words.
  var rawTranscript: [Entry]?
  /// The note that was typed but not added when Keetra last quit.
  var draft = ""

  var id: String { folder.lastPathComponent }

  /// The text on one line, because it is a heading in `capture.md`. Nil without any.
  static func name(from text: String) -> String? {
    let words = text.split(whereSeparator: \.isWhitespace)
    return words.isEmpty ? nil : words.joined(separator: " ")
  }

  /// In timeline order.
  var screenshots: [URL] {
    entries.compactMap { entry in
      if case .screenshot(let path) = entry.content { folder.appending(path: path) } else { nil }
    }
  }
}

extension Capture {
  /// What the list and the open capture show as a title. It is only for display.
  struct Excerpt {
    var heading = "Untitled capture"
    var preview: String?
  }

  var excerpt: Excerpt {
    var texts = entries.lazy.compactMap { entry in
      switch entry.content {
      case .transcript(let text), .note(let text): text.isBlank ? nil : text
      case .file, .screenshot, .star: nil
      }
    }.makeIterator()
    if let name { return Excerpt(heading: name.shortened, preview: texts.next()?.shortened) }
    guard let first = texts.next() else { return Excerpt() }
    // Before the whitespace is collapsed, because a line break ends a sentence too.
    let sentences = NLTokenizer(unit: .sentence)
    sentences.string = first
    var end = first.endIndex
    sentences.enumerateTokens(in: first.startIndex..<first.endIndex) { range, _ in
      // The number of a list item is a sentence of its own.
      guard first[range].contains(where: \.isLetter) else { return true }
      end = range.upperBound
      return false
    }
    var heading = first[..<end].shortened
    let rest = first[end...]
    let withoutStop = heading.dropLast()
    let stops: [Character?] = [".", "。"]
    // Two or more are an ellipsis.
    if stops.contains(heading.last), let last = withoutStop.last, !stops.contains(last) {
      heading = String(withoutStop)
    }
    return Excerpt(
      heading: heading,
      preview: rest.isBlank ? texts.next()?.shortened : rest.shortened)
  }

  var isStarred: Bool { entries.contains { $0.content == .star } }
}

extension StringProtocol {
  var isBlank: Bool { allSatisfy(\.isWhitespace) }

  /// The start of the text on one line. VoiceOver reads all of it, however little of it is drawn.
  var shortened: String {
    drop(while: \.isWhitespace).prefix(200).split(whereSeparator: \.isWhitespace)
      .joined(separator: " ")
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
