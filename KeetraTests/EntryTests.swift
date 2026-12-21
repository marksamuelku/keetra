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

  @Test func markdownGivesNoDateWhenItCannotBeRead() {
    var capture = capture(entries: [Entry(time: 2, content: .star)])
    capture.damagedFiles = [.metadata]

    #expect(capture.markdown() == "# Capture, start date unknown\n\n[0:02] Starred\n")
  }

  @Test(arguments: [(10, 4, 10), (10, 12, 12), (nil, 4, 4)])
  func newEntriesGoAtTheEndOfAFinishedCapture(
    duration: TimeInterval?, lastEntry: TimeInterval, end: TimeInterval
  ) {
    let note = Entry(time: lastEntry, content: .note(text: "a"))
    #expect(capture(duration: duration, entries: [note]).endTime == end)
  }
}
