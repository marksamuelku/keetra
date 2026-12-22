import Foundation
import Testing

@testable import Keetra

@Test func groupsCapturesByLocalDayNewestFirst() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Asia/Manila"))
  // 15:59 and 16:01 UTC sit on either side of midnight in Manila.
  let captures = ["2026-12-19T15:59:00Z", "2026-12-19T16:01:00Z", "2026-12-20T02:00:00Z"].map {
    Capture(folder: URL(filePath: "/\($0)"), startedAt: try! Date($0, strategy: .iso8601))
  }

  let days = CaptureDay.grouping(captures, calendar: calendar)

  #expect(
    days.map { $0.captures.map(\.id) } == [
      ["2026-12-20T02:00:00Z", "2026-12-19T16:01:00Z"], ["2026-12-19T15:59:00Z"],
    ])
}

/// With its type, or CI's compiler gives up on it.
private let headings: [(contents: [Entry.Content], heading: String, preview: String?)] = [
  ([], "Untitled capture", nil),
  ([.star, .screenshot(path: "a.png"), .file(path: "b.txt", size: 1)], "Untitled capture", nil),
  ([.transcript(text: " \n"), .note(text: ""), .note(text: "Fix it.")], "Fix it", nil),
  // The rest of the first text comes before the next one.
  (
    [.transcript(text: "It clips. Look  at\nthe label."), .note(text: "Later.")], "It clips",
    "Look at the label."
  ),
  (
    [.note(text: "One thing."), .star, .transcript(text: "And another.")], "One thing",
    "And another."
  ),
  // A note's first line is its heading without any punctuation.
  ([.note(text: "Fix the shortcut\n\nThe menu  is old")], "Fix the shortcut", "The menu is old"),
  ([.transcript(text: "Wait... Is 3.5 px right? Yes.")], "Wait...", "Is 3.5 px right? Yes."),
  ([.transcript(text: "日本語の文です。次の文です。👩‍👩‍👧‍👦")], "日本語の文です", "次の文です。👩‍👩‍👧‍👦"),
  ([.transcript(text: "等等。。。")], "等等。。。", nil),
  ([.transcript(text: ".")], ".", nil),
  ([.note(text: "1. Buy milk\n2. Fix it")], "1. Buy milk", "2. Fix it"),
  ([.note(text: "404\nThe page is gone.")], "404 The page is gone", nil),
  (
    [.transcript(text: "Open Dr. Smith's page. Then stop.")], "Open Dr. Smith's page", "Then stop."
  ),
]

@Test(arguments: headings)
func theHeadingIsTheFirstSentence(contents: [Entry.Content], heading: String, preview: String?) {
  var capture = Capture(folder: URL(filePath: "/capture"), startedAt: .now)
  capture.entries = contents.enumerated().map { Entry(time: TimeInterval($0), content: $1) }

  let excerpt = capture.excerpt

  #expect(excerpt.heading == heading)
  #expect(excerpt.preview == preview)
}

@Test func aNameTakesThePlaceOfTheHeadingAndThePreviewStartsAtTheFirstText() {
  var capture = Capture(folder: URL(filePath: "/capture"), startedAt: .now, name: "Checkout bug")
  #expect(capture.excerpt.heading == "Checkout bug" && capture.excerpt.preview == nil)

  capture.entries = [Entry(time: 0, content: .transcript(text: "It clips. Look at it."))]

  #expect(capture.excerpt.heading == "Checkout bug")
  #expect(capture.excerpt.preview == "It clips. Look at it.")
}

@Test(arguments: [(" Checkout \n bug ", "Checkout bug"), (" \n", nil), ("", nil)])
func aNameIsOneLineOrNone(text: String, name: String?) {
  #expect(Capture.name(from: text) == name)
}

/// VoiceOver reads all of both, however little of them is drawn.
@Test func aLongHeadingAndPreviewAreCut() {
  var capture = Capture(folder: URL(filePath: "/capture"), startedAt: .now)
  let long = String(repeating: "a", count: 300)
  capture.entries = [Entry(time: 0, content: .note(text: "\(long)\n \n\(long)"))]

  #expect(capture.excerpt.heading == long.prefix(200))
  #expect(capture.excerpt.preview ?? "" == long.prefix(200))
}
