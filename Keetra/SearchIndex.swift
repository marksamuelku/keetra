import Foundation
import SQLite3
import os

/// The full-text index behind the list's search. The capture folders stay the source of truth: the
/// file can be deleted at any time, and a damaged one is replaced and filled again.
@MainActor
final class SearchIndex {
  struct SQLiteError: Error {
    let code: Int32
    let message: String
  }

  private static let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "search")

  private let file: URL
  private var database: OpaquePointer?
  /// Each capture's indexed text, so an update writes only what changed, and a damaged file can be
  /// filled again without reading the folders.
  private var indexed: [Capture.ID: String] = [:]

  init(file: URL) {
    self.file = file
  }

  /// Makes the index hold exactly these captures.
  func update(_ captures: [Capture]) throws {
    let texts = Dictionary(uniqueKeysWithValues: captures.map { ($0.id, Self.text(of: $0)) })
    try repairingOnce { try write(texts) }
  }

  /// The captures that hold every word of the text, each one whole or as the start of a longer word.
  func search(_ text: String) throws -> Set<Capture.ID> {
    // Quoted, so the person's text is never read as FTS5 syntax.
    let query = text.split(whereSeparator: \.isWhitespace)
      .map { "\"\($0.replacing("\"", with: "\"\""))\"*" }
      .joined(separator: " ")
    return try repairingOnce {
      let statement = try prepare("SELECT id FROM captures WHERE captures MATCH ?", [query])
      defer { sqlite3_finalize(statement) }
      var ids: Set<Capture.ID> = []
      while try step(statement) { ids.insert(String(cString: sqlite3_column_text(statement, 0))) }
      return ids
    }
  }

  private static func text(of capture: Capture) -> String {
    capture.entries.compactMap { entry in
      switch entry.content {
      case .transcript(let text), .note(let text): text
      case .file(let path, _): URL(filePath: path).lastPathComponent
      case .screenshot, .star: nil
      }
    }
    .joined(separator: "\n")
  }

  /// A damaged or deleted file fails here, and a new one is made and filled. A failure that a new
  /// file doesn't fix, such as a full disk, is thrown.
  private func repairingOnce<T>(_ body: () throws -> T) throws -> T {
    do {
      try open()
      return try body()
    } catch {
      Self.logger.error("Making the search index again: \(error)")
      let texts = indexed
      sqlite3_close_v2(database)
      database = nil
      indexed = [:]
      for suffix in ["", "-journal"] {
        try? FileManager.default.removeItem(at: URL(filePath: file.path + suffix))
      }
      try open()
      try write(texts)
      return try body()
    }
  }

  private func open() throws {
    guard database == nil else { return }
    let status = sqlite3_open_v2(
      file.path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
    guard status == SQLITE_OK else { throw failure(status) }
    // A file that isn't a database opens without an error, and fails here.
    try execute(
      """
      CREATE VIRTUAL TABLE IF NOT EXISTS captures
      USING fts5(id UNINDEXED, text, tokenize = 'unicode61 remove_diacritics 2')
      """)
    let statement = try prepare("SELECT id, text FROM captures", [])
    defer { sqlite3_finalize(statement) }
    while try step(statement) {
      indexed[String(cString: sqlite3_column_text(statement, 0))] = String(
        cString: sqlite3_column_text(statement, 1))
    }
  }

  private func write(_ texts: [Capture.ID: String]) throws {
    let stale = indexed.keys.filter { indexed[$0] != texts[$0] }
    let new = texts.filter { indexed[$0.key] != $0.value }
    guard !stale.isEmpty || !new.isEmpty else { return }
    try execute("BEGIN")
    do {
      for id in stale { try run("DELETE FROM captures WHERE id = ?", [id]) }
      for (id, text) in new {
        try run("INSERT INTO captures (id, text) VALUES (?, ?)", [id, text])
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

  private func failure(_ status: Int32) -> SQLiteError {
    SQLiteError(code: status, message: String(cString: sqlite3_errmsg(database)))
  }
}
