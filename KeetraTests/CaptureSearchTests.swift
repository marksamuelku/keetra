import Foundation
import SQLite3
import Testing

@testable import Keetra

@MainActor
struct CaptureSearchTests {
  private let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")

  @Test func aLockedIndexBlocksNothingAndIsSearchedAgainOnceItIsFree() async throws {
    let search = await search(over: ["a": "hello", "b": "goodbye"])
    await search.answer(to: "hello")
    let lock = try lockedIndex()
    defer { sqlite3_close(lock) }

    search.find("good")
    // The lock is waited for on another thread, so this one goes on.
    var turns = 0
    while search.trouble == nil {
      try await Task.sleep(for: .milliseconds(10))
      turns += 1
    }
    #expect(turns > 5)
    #expect(search.trouble == .tryingAgain)
    #expect(search.matches?.query == "hello" && search.matches?.ids == ["a"])

    #expect(sqlite3_exec(lock, "COMMIT", nil, nil, nil) == SQLITE_OK)
    await search.settle()
    #expect(search.trouble == nil && search.matches?.query == "good")
    #expect(search.matches?.ids == ["b"])
  }

  @Test func anIndexThatStaysLockedIsGivenUpAndKept() async throws {
    let search = await search(over: ["a": "hello"])
    let lock = try lockedIndex()
    defer { sqlite3_close(lock) }

    await search.answer(to: "hello")
    #expect(search.trouble == .busy && search.matches == nil)

    #expect(sqlite3_exec(lock, "COMMIT", nil, nil, nil) == SQLITE_OK)
    await search.answer(to: "hell")
    #expect(search.trouble == nil && search.matches?.ids == ["a"])
  }

  @Test func onlyTheLatestQueryIsAnswered() async throws {
    let search = await search(over: ["a": "hello", "b": "goodbye"])
    await search.answer(to: "hello")
    let lock = try lockedIndex()
    defer { sqlite3_close(lock) }

    search.find("goodbye")
    while search.trouble == nil { try await Task.sleep(for: .milliseconds(10)) }
    search.find("zebra")
    #expect(sqlite3_exec(lock, "COMMIT", nil, nil, nil) == SQLITE_OK)
    var answered: Set<String?> = []
    while search.running != nil {
      answered.insert(search.matches?.query)
      await Task.yield()
    }

    #expect(answered.isSubset(of: ["hello", "zebra"]))
    #expect(search.matches?.query == "zebra" && search.matches?.ids == [])
  }

  /// As it does while files are added to a capture, once for each file.
  @Test func aListThatKeepsChangingDoesNotHoldBackTheAnswer() async {
    let search = await search(over: ["a": "hello"])
    search.find("hello")

    let end = ContinuousClock.now + .seconds(3)
    var files = 0
    while search.matches == nil, .now < end {
      files += 1
      search.update(captures(["a": "hello \(files)"]))
      await Task.yield()
    }

    #expect(search.matches?.ids == ["a"])
  }

  @Test func aLockedIndexIsGivenUpWhileTheListKeepsChanging() async throws {
    let search = await search(over: ["a": "hello"])
    let lock = try lockedIndex()
    defer { sqlite3_close(lock) }
    search.find("hello")

    let end = ContinuousClock.now + .seconds(15)
    while search.trouble != .busy, .now < end {
      search.update(captures(["a": "hello"]))
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect(search.trouble == .busy)
  }

  @Test func clearingTheSearchShowsEveryCaptureWhileTheIndexIsLocked() async throws {
    let search = await search(over: ["a": "hello"])
    await search.answer(to: "zebra")
    let lock = try lockedIndex()
    defer { sqlite3_close(lock) }
    search.find("hello")
    while search.trouble == nil { try await Task.sleep(for: .milliseconds(10)) }

    search.find("")

    #expect(search.matches == nil && search.trouble == nil)
    await search.settle()
    #expect(search.matches == nil && search.trouble == nil)
  }

  private func search(over notes: [String: String]) async -> CaptureSearch {
    let search = CaptureSearch(file: file)
    search.update(captures(notes))
    await search.settle()
    return search
  }

  private func captures(_ notes: [String: String]) -> [Capture] {
    notes.map { id, note in
      var capture = Capture(folder: URL(filePath: "/captures/\(id)"), startedAt: .now)
      capture.entries = [Entry(time: 0, content: .note(text: note))]
      return capture
    }
  }

  /// As a second copy of Keetra holds it.
  private func lockedIndex() throws -> OpaquePointer? {
    var other: OpaquePointer?
    try #require(sqlite3_open(file.path, &other) == SQLITE_OK)
    try #require(sqlite3_exec(other, "BEGIN EXCLUSIVE", nil, nil, nil) == SQLITE_OK)
    return other
  }
}

extension CaptureSearch {
  /// Returns once the index has answered the latest query.
  func settle() async { await running?.value }

  func answer(to query: String) async {
    find(query)
    await settle()
  }
}
