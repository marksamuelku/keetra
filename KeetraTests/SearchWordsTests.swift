import Foundation
import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct SearchWordsTests {
  /// Each also has to be what `SearchIndex` finds, or a capture opens with nothing marked.
  @Test(arguments: [
    ("resu", "Résumé of the résumés", ["Résu", "résu"]),
    ("résumé", "Resume", ["Resume"]),
    ("script", "transcript", []),
    ("save bug", "The bug: it saves", ["save", "bug"]),
    ("don't", "Don't do it, don t", ["Don't", "don t"]),
    ("don't", "done, it is", []),
    ("plan-v2.txt", "plan, plan-v2.txt", ["plan-v2.txt"]),
    ("\"quotes\"", "Ask about \"quotes\"", ["quotes"]),
    ("404", "Error 404, 4040", ["404", "404"]),
    ("cafe", "cafe\u{301}s", ["cafe\u{301}"]),
    ("회의록", "회의록.pdf".decomposedStringWithCanonicalMapping, ["회의록"]),
  ])
  func findsWhatTheIndexFinds(query: String, text: String, found: [String]) async throws {
    let words = SearchWords(query)
    #expect(words.ranges(in: text).map { String(text[$0]) } == found)
    #expect(words.marked(in: text).runs.count { $0.swiftUI.backgroundColor != nil } == found.count)

    let index = SearchIndex(
      file: .temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite"))
    try await index.update([capture(.note(text: text))])
    #expect(try await index.search(query)?.isEmpty == found.isEmpty)
  }

  @Test(arguments: ["", " ", "…"])
  func aTextWithoutWordsMarksNothing(query: String) {
    #expect(SearchWords(query).ranges(in: "Hello … there").isEmpty)
    #expect(capture(.note(text: "Hello … there")).bestMatch(for: SearchWords(query)) == nil)
  }

  /// "the" alone would stop at the first entry of nearly every capture.
  @Test func theBestMatchIsTheFirstEntryWithTheMostWords() {
    let capture = capture(
      .transcript(text: "Open the page."), .star, .note(text: "the checkout fails"),
      .transcript(text: "The checkout again"), .file(path: "files/plan.txt", size: 1))

    #expect(capture.bestMatch(for: SearchWords("the check")) == 2)
    #expect(capture.bestMatch(for: SearchWords("page checkout")) == 0)
    #expect(capture.bestMatch(for: SearchWords("plan")) == 4)
    #expect(capture.bestMatch(for: SearchWords("files")) == nil)
  }

  @Test(arguments: [
    ("the checkout", nil),
    ("the checkout bug", 2),
    ("checkout plan bug", 2),
    ("the total", 1),
    ("plan", 3),
    ("plan bug", 3),
  ])
  func wordsInTheNameDoNotLeadToAnEntry(query: String, match: Int?) {
    var capture = capture(
      .note(text: "And then the weather."), .note(text: "The total is zero."),
      .note(text: "A bug."), .note(text: "Plan B has a bug too."))
    capture.name = "The checkout plan"

    #expect(capture.bestMatch(for: SearchWords(query)) == match)
  }

  @Test(arguments: [
    ("short", "A short\nnote.", "A short note."),
    (
      "checkout", "When I press pay, the total on the checkout is zero.",
      "…total on the checkout is zero."
    ),
    ("needle", "https://example.com/needle", "…needle"),
  ])
  func thePreviewStartsALittleBeforeTheMatch(query: String, text: String, preview: String) {
    #expect(capture(.star, .note(text: text)).preview(for: SearchWords(query)) == preview)
  }

  private func capture(_ contents: Entry.Content...) -> Capture {
    var capture = Capture(folder: URL(filePath: "/captures/a"), startedAt: .now)
    capture.entries = contents.enumerated().map { Entry(time: TimeInterval($0), content: $1) }
    return capture
  }
}
