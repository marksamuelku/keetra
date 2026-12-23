import Foundation
import SQLite3
import os

/// The full-text index behind the list's search. The capture folders stay the source of truth: the
/// file can be deleted at any time, and a damaged one is replaced and filled again.
actor SearchIndex {
  struct SQLiteError: Error {
    let code: Int32
    let message: String

    /// Another copy of Keetra has locked the file.
    var isBusy: Bool { code & 0xff == SQLITE_BUSY }
  }

  private static let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "search")

  /// Its own thread, because waiting for a lock would hold up one that Swift's other tasks share.
  private let queue = DispatchSerialQueue(label: "dev.marksamuelku.Keetra.search")
  nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  private let file: URL
  private var database: OpaquePointer?
  /// Each capture's text, from the last update, with the name and entries it was made from. Kept apart from
  /// `indexed`, so a failure never loses what still has to be written. Nil before the first update,
  /// when the file must stay as it is.
  private var wanted: [Capture.ID: (name: String?, entries: [Entry], text: String)]?
  /// What the open file holds, so only what changed is written.
  private var indexed: [Capture.ID: String] = [:]
  /// Changes when another copy of Keetra writes to the open file. Nil before `indexed` is read.
  private var version: String?

  init(file: URL) {
    self.file = file
  }

  /// Makes the index hold exactly these captures.
  func update(_ captures: [Capture]) throws {
    // Composing text that isn't all ASCII takes 0.4 s for 800 captures of 5,000 words, so only the
    // changed ones are made again.
    let last = wanted ?? [:]
    wanted = Dictionary(
      uniqueKeysWithValues: captures.map { capture in
        if let same = last[capture.id], same.name == capture.name, same.entries == capture.entries {
          return (capture.id, same)
        }
        return (capture.id, (capture.name, capture.entries, Self.text(of: capture)))
      })
    try repairingOnce {}
  }

  /// The captures that hold every word of the text, each one whole or as the start of a longer word.
  /// Nil for a text without words.
  func search(_ text: String) throws -> Set<Capture.ID>? {
    let words = Self.words(in: text)
    guard !words.isEmpty else { return nil }
    // Quoted, so the person's text is never read as FTS5 syntax.
    // Literal, because Swift takes a quotation mark and a joiner after it for one Character.
    let query =
      words
      .map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\"", options: .literal))\"*" }
      .joined(separator: " ")
    return try repairingOnce {
      let statement = try prepare("SELECT id FROM captures WHERE captures MATCH ?", [query])
      defer { sqlite3_finalize(statement) }
      var ids: Set<Capture.ID> = []
      while try step(statement) { ids.insert(try column(0, of: statement)) }
      return ids
    }
  }

  /// Whether `search` looks for anything.
  static func hasWords(_ text: String) -> Bool { !words(in: text).isEmpty }

  private static func words(in text: String) -> [Substring] {
    searchable(text).split(whereSeparator: \.isWhitespace)
  }

  /// Composed, because the path API splits characters such as "ガ" into parts, and FTS5 takes the two
  /// forms for different words. Without NULs, because SQLite ends a text at the first one.
  private static func searchable(_ text: String) -> String {
    text.replacingOccurrences(of: "\0", with: "", options: .literal)
      .precomposedStringWithCanonicalMapping
  }

  private static func text(of capture: Capture) -> String {
    let texts = [capture.name] + capture.entries.map(\.searchableText)
    return searchable(texts.compactMap { $0 }.joined(separator: "\n"))
  }

  /// A damaged file fails here, and a new one is made and filled. A failure that a new file doesn't
  /// fix, such as a full disk, is thrown, and the next call starts over. A second copy of Keetra can
  /// use the same file: one it has locked, or has made again, isn't damaged and stays.
  private func repairingOnce<T>(_ body: () throws -> T) throws -> T {
    do {
      return try inStep(body)
    } catch let error as SQLiteError where !error.isBusy {
      // SQLITE_IOERR_VNODE and SQLITE_READONLY_DBMOVED, which Swift doesn't import: the open file is no
      // longer at its path.
      if ![SQLITE_IOERR | (27 << 8), SQLITE_READONLY | (4 << 8)].contains(error.code) {
        Self.logger.error("Making the search index again: \(error)")
        for suffix in ["", "-journal"] {
          try? FileManager.default.removeItem(at: URL(filePath: file.path + suffix))
        }
      }
      return try inStep(body)
    }
  }

  private func inStep<T>(_ body: () throws -> T) throws -> T {
    do {
      try open()
      try readRows()
      if let wanted { try write(wanted.mapValues(\.text)) }
      return try body()
    } catch {
      sqlite3_close_v2(database)
      database = nil
      version = nil
      throw error
    }
  }

  private func open() throws {
    guard database == nil else { return }
    let status = sqlite3_open_v2(
      file.path, &database,
      SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_EXRESCODE, nil)
    guard status == SQLITE_OK else { throw failure(status) }
    // Another copy of Keetra usually holds its lock for well under a second.
    sqlite3_busy_timeout(database, 1000)
    // A file that isn't a database opens without an error, and fails here.
    // Erases a removed row's text. Its words in the full-text index need the merge in `write`.
    try execute(
      """
      PRAGMA secure_delete = ON;
      CREATE VIRTUAL TABLE IF NOT EXISTS captures
      USING fts5(id UNINDEXED, text, tokenize = 'unicode61 remove_diacritics 2')
      """)
    // Some damage gives no error, and only leaves captures out of the results.
    try execute("INSERT INTO captures (captures) VALUES ('integrity-check')")
  }

  /// Another copy of Keetra can have written its own, older list since the last call.
  private func readRows() throws {
    let pragma = try prepare("PRAGMA data_version", [])
    defer { sqlite3_finalize(pragma) }
    _ = try step(pragma)
    let current = try column(0, of: pragma)
    guard current != version else { return }
    indexed = [:]
    let statement = try prepare("SELECT id, text FROM captures", [])
    defer { sqlite3_finalize(statement) }
    while try step(statement) {
      indexed[try column(0, of: statement)] = try column(1, of: statement)
    }
    version = current
  }

  private func write(_ texts: [Capture.ID: String]) throws {
    guard indexed != texts else { return }
    // Waits for a lock here. Taken later, inside the transaction, it can fail without waiting.
    try execute("BEGIN IMMEDIATE")
    do {
      // Another copy of Keetra can have written during that wait.
      try readRows()
      let stale = indexed.keys.filter { indexed[$0] != texts[$0] }
      let new = texts.filter { indexed[$0.key] != $0.value }
      for id in stale { try run("DELETE FROM captures WHERE id = ?", [id]) }
      for (id, text) in new {
        try run("INSERT INTO captures (id, text) VALUES (?, ?)", [id, text])
      }
      // Merging drops a removed capture's words from the file. FTS5's own secure-delete does it too,
      // but makes every change several times slower.
      if stale.contains(where: { texts[$0] == nil }) {
        try execute("INSERT INTO captures (captures) VALUES ('optimize')")
      }
      try execute("COMMIT")
    } catch {
      sqlite3_exec(database, "ROLLBACK", nil, nil, nil)
      throw error
    }
    indexed = texts
  }

  private func execute(_ sql: String) throws {
    let status = sqlite3_exec(database, sql, nil, nil, nil)
    guard status == SQLITE_OK else { throw failure(status) }
  }

  private func run(_ sql: String, _ values: [String]) throws {
    let statement = try prepare(sql, values)
    defer { sqlite3_finalize(statement) }
    while try step(statement) {}
  }

  private func prepare(_ sql: String, _ values: [String]) throws -> OpaquePointer? {
    var statement: OpaquePointer?
    let status = sqlite3_prepare_v2(database, sql, -1, &statement, nil)
    guard status == SQLITE_OK else { throw failure(status) }
    for (index, value) in values.enumerated() {
      // SQLITE_TRANSIENT, which Swift doesn't import: SQLite copies the string.
      sqlite3_bind_text(
        statement, Int32(index + 1), value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
    return statement
  }

  /// True while there is a row to read.
  private func step(_ statement: OpaquePointer?) throws -> Bool {
    let status = sqlite3_step(statement)
    guard status == SQLITE_ROW || status == SQLITE_DONE else { throw failure(status) }
    return status == SQLITE_ROW
  }

  /// No value is ever written as NULL, but SQLite reads one from a damaged row without an error.
  private func column(_ index: Int32, of statement: OpaquePointer?) throws -> String {
    guard let text = sqlite3_column_text(statement, index) else { throw failure(SQLITE_CORRUPT) }
    return String(cString: text)
  }

  private func failure(_ status: Int32) -> SQLiteError {
    SQLiteError(code: status, message: String(cString: sqlite3_errmsg(database)))
  }
}
