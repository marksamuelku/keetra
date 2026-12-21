import Foundation
import SQLite3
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

  @Test func followsACapturesName() throws {
    let index = SearchIndex(file: file)
    var named = capture("a", .note(text: "hello"))
    try index.update([named])

    named.name = "Checkout bug"
    try index.update([named])
    #expect(try index.search("check hello") == ["a"])

    named.name = nil
    try index.update([named])
    #expect(try index.search("check") == [])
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

  // A damaged row can read as NULL without an error from SQLite.
  @Test func anIndexWithAMissingValueIsReplaced() throws {
    let captures = [capture("a", .note(text: "hello")), capture("b", .note(text: "hello"))]
    try SearchIndex(file: file).update(captures)
    var database: OpaquePointer?
    try #require(sqlite3_open(file.path, &database) == SQLITE_OK)
    let sql = "INSERT INTO captures (id, text) VALUES (NULL, NULL)"
    #expect(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(database)

    let index = SearchIndex(file: file)
    try index.update(captures)

    #expect(try index.search("hello") == ["a", "b"])
  }

  // The full-text index holds each word after a "0". Here the row still reads as it should.
  @Test func anIndexThatLeavesAWordOutIsReplaced() throws {
    let captures = [capture("a", .note(text: "hello"))]
    try SearchIndex(file: file).update(captures)
    var data = try Data(contentsOf: file)
    data.replaceSubrange(
      try #require(data.range(of: Data("0hello".utf8))), with: Data("0jello".utf8))
    try data.write(to: file)

    let index = SearchIndex(file: file)
    try index.update(captures)

    #expect(try index.search("hello") == ["a"])
  }

  @Test func anIndexDeletedWhileOpenIsMadeAgainByTheNextChange() throws {
    let index = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "hello"))])
    try FileManager.default.removeItem(at: file)
    #expect(try index.search("hello") == ["a"])

    try index.update([capture("a", .note(text: "hello")), capture("b", .note(text: "hello"))])

    #expect(FileManager.default.fileExists(atPath: file.path))
    #expect(try index.search("hello") == ["a", "b"])
  }

  @Test func aLockedIndexIsKept() throws {
    let index = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "hello"))])
    let number = try fileNumber()
    var other: OpaquePointer?
    try #require(sqlite3_open(file.path, &other) == SQLITE_OK)
    defer { sqlite3_close(other) }
    try #require(sqlite3_exec(other, "BEGIN EXCLUSIVE", nil, nil, nil) == SQLITE_OK)

    #expect(throws: SearchIndex.SQLiteError.self) { try index.search("hello") }

    #expect(try fileNumber() == number)
    #expect(sqlite3_exec(other, "COMMIT", nil, nil, nil) == SQLITE_OK)
    #expect(try index.search("hello") == ["a"])
  }

  @Test func anIndexThatAnotherCopyMadeAgainIsKept() throws {
    let index = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "hello"))])
    try FileManager.default.removeItem(at: file)
    try SearchIndex(file: file).update([capture("a", .note(text: "hello"))])
    let number = try fileNumber()

    try index.update([capture("a", .note(text: "changed"))])

    #expect(try fileNumber() == number)
    #expect(try index.search("changed") == ["a"])
  }

  @Test func findsItsOwnTextAfterAnotherCopyWroteOlderText() throws {
    let index = SearchIndex(file: file)
    let other = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "old"))])
    try other.update([capture("a", .note(text: "old"))])
    try FileManager.default.removeItem(at: file)
    try index.update([capture("a", .note(text: "persimmon"))])

    try other.update([capture("a", .note(text: "old")), capture("b", .note(text: "new"))])

    #expect(try index.search("persimmon") == ["a"])
    #expect(try other.search("old") == ["a"])
  }

  @Test func replacesARowThatAnotherCopyWroteWhileThisOneWaited() throws {
    let index = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "hello"))])
    nonisolated(unsafe) var other: OpaquePointer?
    try #require(sqlite3_open(file.path, &other) == SQLITE_OK)
    defer { sqlite3_close(other) }
    let insert = "BEGIN IMMEDIATE; INSERT INTO captures (id, text) VALUES ('b', 'old')"
    try #require(sqlite3_exec(other, insert, nil, nil, nil) == SQLITE_OK)
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
      sqlite3_exec(other, "COMMIT", nil, nil, nil)
    }

    try index.update([capture("a", .note(text: "hello")), capture("b", .note(text: "new"))])

    #expect(try index.search("old") == [])
    #expect(try index.search("new") == ["b"])
  }

  // A NUL is dropped, and Swift takes a space and an accent after it for one whitespace Character.
  @Test(arguments: ["", " ", "\0", " \0 ", " \0\u{301}"])
  func aTextWithoutWordsIsNotSearched(text: String) throws {
    let index = SearchIndex(file: file)
    try index.update([capture("a", .note(text: "hello"))])

    #expect(try index.search(text) == nil)
  }

  // File names come decomposed from the path API, and the keyboard types them composed.
  @Test func findsComposedAndDecomposedText() throws {
    let index = SearchIndex(file: file)
    try index.update([
      capture("a", .file(path: "files/회의록.pdf".decomposedStringWithCanonicalMapping, size: 3)),
      capture("b", .note(text: "ガイド".precomposedStringWithCanonicalMapping)),
    ])

    #expect(try index.search("회의록.pdf".precomposedStringWithCanonicalMapping) == ["a"])
    #expect(try index.search("ガイド".decomposedStringWithCanonicalMapping) == ["b"])
  }

  // SQLite ends a text at a NUL, and Swift takes a quotation mark and a joiner for one Character.
  @Test(arguments: ["\"\u{200D}", "\"\u{301}", "\0"])
  func findsPastedTextWithOddCharacters(odd: String) throws {
    let index = SearchIndex(file: file)
    try index.update([
      capture("a", .note(text: "say \(odd)hello there")), capture("b", .note(text: "goodbye")),
    ])

    #expect(try index.search("\(odd)hello") == ["a"])
    #expect(try index.search("\(odd) OR goodbye") == [])
    #expect(try index.search("there") == ["a"])
  }

  @Test func theTextOfARemovedCaptureIsErasedFromTheFile() throws {
    let index = SearchIndex(file: file)
    let kept = (0..<50).map { capture("kept \($0)", .note(text: "Kept note \($0)")) }
    let removed = (0..<50).map { capture("removed \($0)", .note(text: "zanzibar \($0)")) }
    try index.update(kept + removed)
    #expect(try Data(contentsOf: file).range(of: Data("zanzibar".utf8)) != nil)

    try index.update(kept)

    #expect(try Data(contentsOf: file).range(of: Data("zanzibar".utf8)) == nil)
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

  /// Another number means that the file was deleted and made again.
  private func fileNumber() throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int
  }

  private func capture(_ id: String, _ contents: Entry.Content...) -> Capture {
    var capture = Capture(folder: URL(filePath: "/captures/\(id)"), startedAt: .now)
    capture.entries = contents.map { Entry(time: 0, content: $0) }
    return capture
  }
}
