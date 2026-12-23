import Foundation
import Testing

@testable import Keetra

struct EntryTests {
  private func capture(duration: TimeInterval? = nil, entries: [Entry]) -> Capture {
    Capture(
      folder: URL(filePath: "/Captures/One"), startedAt: .now, duration: duration, entries: entries)
  }

  @Test func markdownHoldsEveryEntryWithItsTime() {
    let capture = capture(entries: [
      Entry(time: 2, content: .transcript(text: "Look at the header.")),
      Entry(time: 65, content: .note(text: "```\nlet a = 1\n```")),
      Entry(time: 3700, content: .file(path: "files/plan 2.txt", size: 3)),
      Entry(time: 3701, content: .screenshot(path: "screenshots/a``b`.png")),
      Entry(time: 3702, content: .star),
    ])

    #expect(
      capture.markdown(root: capture.folder).split(separator: "\n\n", maxSplits: 1).last == """
        [0:02] Look at the header.

        [1:05] Typed note:

        ```
        let a = 1
        ```

        [1:01:40] File: `/Captures/One/files/plan 2.txt`

        [1:01:41] Screenshot: ``` /Captures/One/screenshots/a``b`.png ```

        [1:01:42] Starred

        """)
    #expect(capture.markdown().contains("File: `files/plan 2.txt`"))
  }

  @Test func markdownWithoutARecordingHasNoTimes() {
    var capture = capture(entries: [
      Entry(time: 0, content: .note(text: "It fails.")),
      Entry(time: 0, content: .file(path: "files/log.txt", size: 3)),
      Entry(time: 0, content: .screenshot(path: "screenshots/Screenshot.png")),
    ])
    capture.hasRecording = false

    #expect(
      capture.markdown().split(separator: "\n\n", maxSplits: 1).last == """
        Typed note:

        It fails.

        File: `files/log.txt`

        Screenshot: `screenshots/Screenshot.png`

        """)
  }

  @Test func aNameIsTheTitleAndTheStartDateStays() throws {
    var capture = capture(entries: [Entry(time: 2, content: .star)])
    let date = try #require(capture.markdown().firstMatch(of: /^# Capture (.+)\n/)).1

    capture.name = "Checkout bug"

    #expect(capture.markdown() == "# Checkout bug\n\nCaptured \(date)\n\n[0:02] Starred\n")
  }

  @Test func markdownGivesNoDateWhenItCannotBeRead() {
    var capture = capture(entries: [Entry(time: 2, content: .star)])
    capture.damagedFiles = [.metadata]

    #expect(capture.markdown() == "# Capture, start date unknown\n\n[0:02] Starred\n")
  }

  @Test(arguments: [
    ("```\nlet a = 1", "\n```"),
    ("````\n```\nlet a = 1\n```", "\n````"),
    ("~~~\n```\nlet a = 1", "\n~~~"),
    // The joining character makes one Character with the fence's last backtick.
    ("```\u{FE0F}\nlet a = 1", "\n```"),
    // The next entry ends the list, and its code block with it.
    ("- a\n  ```\n  let a = 1", ""),
    ("- ```\n  let a = 1\n  ```", ""),
    ("```\nlet a = 1\n```", ""),
  ])
  func markdownClosesACodeBlockLeftOpen(text: String, closing: String) {
    let capture = capture(entries: [
      Entry(time: 1, content: .note(text: text)),
      Entry(time: 2, content: .transcript(text: text)),
      Entry(time: 3, content: .star),
    ])

    #expect(
      capture.markdown().split(separator: "\n\n", maxSplits: 1).last == """
        [0:01] Typed note:

        \(text)\(closing)

        [0:02]

        \(text)\(closing)

        [0:03] Starred

        """)
  }

  @Test func aLongNoteWithCodeIsParsedOnlyOnce() {
    let text =
      "\(UUID())\n\n" + String(repeating: "- **bold** and `code`\n", count: 5000) + "```\nlet a = 1"
    let capture = capture(entries: [Entry(time: 1, content: .note(text: text))])
    let clock = ContinuousClock()

    let first = clock.measure { _ = capture.markdown() }
    let later = (0..<5).map { _ in clock.measure { _ = capture.markdown() } }.min()!

    #expect(later < first / 4)
    #expect(capture.markdown().hasSuffix("let a = 1\n```\n"))
  }

  @Test(arguments: [(10, 4, 10), (10, 12, 12), (nil, 4, 4)])
  func newEntriesGoAtTheEndOfAFinishedCapture(
    duration: TimeInterval?, lastEntry: TimeInterval, end: TimeInterval
  ) {
    let note = Entry(time: lastEntry, content: .note(text: "a"))
    #expect(capture(duration: duration, entries: [note]).endTime == end)
  }
}
