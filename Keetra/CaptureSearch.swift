import Foundation
import Observation
import os

/// The list's search: what the person typed, and what the index found for it. It asks the index one
/// thing at a time and waits for it off the main actor, because a locked one holds each call up for a
/// second.
@MainActor
@Observable
final class CaptureSearch {
  /// With the query it answers, because the person can have typed on since.
  struct Matches: Equatable {
    let query: String
    let ids: Set<Capture.ID>
    /// The captures that the index held. Whether a newer one matches isn't known yet.
    let searched: Set<Capture.ID>
  }

  enum Trouble {
    /// The index is locked, and the query is tried again.
    case tryingAgain
    /// It was still locked at the last try.
    case busy
    case notWorking
  }

  /// Each waits up to a second for the lock.
  private static let tries = 4

  private(set) var query = ""
  /// The latest answer. It stays until the next one, so the list doesn't change in between. Nil while
  /// nothing is searched, and after a search that failed: the list then shows every capture.
  private(set) var matches: Matches?
  /// Not a `CaptureModel.Problem`, because another notice would hide it and the list would look like the
  /// result.
  private(set) var trouble: Trouble?
  /// Nil once the latest query has its answer.
  @ObservationIgnored private(set) var running: Task<Void, Never>?
  /// Whether the query or the captures changed since the index was last asked.
  @ObservationIgnored private var isStale = false
  /// Nil once the index has them. It keeps them after a failure too.
  @ObservationIgnored private var changedCaptures: [Capture]?
  @ObservationIgnored private var indexed: Set<Capture.ID> = []
  private let index: SearchIndex
  private let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "search")

  init(file: URL) {
    index = SearchIndex(file: file)
  }

  func find(_ text: String) {
    query = text
    if !SearchIndex.hasWords(text) {
      // At once, because this needs no index.
      matches = nil
      trouble = nil
    }
    run()
  }

  /// Makes the index hold exactly these captures, and searches them again.
  func update(_ captures: [Capture]) {
    changedCaptures = captures
    run()
  }

  private func run() {
    isStale = true
    guard running == nil else { return }
    running = Task {
      while isStale { await answer() }
      running = nil
    }
  }

  /// Returns without an answer once the query changes. Not when only the captures do: files being added
  /// change them again and again, and the answer would wait for the last one.
  private func answer() async {
    let query = query
    for triesLeft in (0..<Self.tries).reversed() {
      isStale = false
      do {
        if let captures = changedCaptures {
          changedCaptures = nil
          indexed = Set(captures.map(\.id))
          try await index.update(captures)
        }
        let ids = try await index.search(query)
        if query != self.query { return }
        matches = ids.map { Matches(query: query, ids: $0, searched: indexed) }
        trouble = nil
        return
      } catch {
        logger.error("Couldn't search or update the index: \(error)")
        // Without a query, the next change or search writes what the index misses.
        if query != self.query || !SearchIndex.hasWords(query) { return }
        let isBusy = (error as? SearchIndex.SQLiteError)?.isBusy == true
        guard isBusy, triesLeft > 0 else {
          matches = nil
          trouble = isBusy ? .busy : .notWorking
          return
        }
        trouble = .tryingAgain
        // SQLite can also refuse a lock without waiting for it.
        try? await Task.sleep(for: .milliseconds(250))
        if query != self.query { return }
      }
    }
  }
}
