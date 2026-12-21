import Foundation
import Testing

@testable import Keetra

@MainActor
struct SearchIndexTests {
  private let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")

  @Test func findsTranscriptNotesAndFileNamesByTheStartOfEachWord() throws {
    let index = SearchIndex(file: file)
    try index.update([
      capture("a", .transcript(text: "Résumé of the meeting")),
      capture("b", .note(text: "Ask about \"quotes\"")),
      capture(
        "c", .file(path: "files/plan-v2.txt", size: 3), .screenshot(path: "screenshots/x.png")),
    ])

    #expect(try index.search("resu meet") == ["a"])
    #expect(try index.search("\"quotes") == ["b"])
    #expect(try index.search("plan-v2.txt") == ["c"])
    #expect(try index.search("files") == [])
    #expect(try index.search("x.png") == [])
  }

  @Test func followsChangedAndRemovedCaptures() throws {
    let index = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "old")), capture("b", .note(text: "old"))])

    try index.update([capture("a", .note(text: "new"))])

    #expect(try index.search("old") == [])
    #expect(try index.search("new") == ["a"])
  }

  @Test func aDeletedIndexIsFilledAgainFromTheCaptures() throws {
    try SearchIndex(file: file).update([capture("a", .note(text: "hello"))])
    try FileManager.default.removeItem(at: file)

    let index = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "hello"))])

    #expect(try index.search("hello") == ["a"])
  }

  @Test func aDamagedIndexIsReplaced() throws {
    try Data("not a database".utf8).write(to: file)

    let index = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "hello"))])

    #expect(try index.search("hello") == ["a"])
  }

  @Test func aFailureThatGoesAwayLeavesNoCaptureOut() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o555])
    let index = SearchIndex(file: folder.appending(path: "Search.sqlite"))
    #expect(throws: SearchIndex.SQLiteError.self) {
      try index.update([capture("a", .note(text: "hello"))])
    }
    #expect(throws: SearchIndex.SQLiteError.self) { try index.search("hello") }

    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)

    #expect(try index.search("hello") == ["a"])
  }

  private func capture(_ id: String, _ contents: Entry.Content...) -> Capture {
    var capture = Capture(folder: URL(filePath: "/captures/\(id)"), startedAt: .now)
    capture.entries = contents.map { Entry(time: 0, content: $0) }
    return capture
  }
}
