import SwiftUI

/// The words a person searches for, found in a text by the rules of `SearchIndex`, which only says which
/// captures match: whole or as the start of a longer word, whatever their case and accents.
struct SearchWords: Equatable {
  /// One per word typed. The parts of one, such as the three of "plan-v2.txt", follow each other in the
  /// text, with any punctuation between them.
  private var phrases: [[String]]

  var isEmpty: Bool { phrases.isEmpty }

  init(_ query: String) {
    phrases = query.split(whereSeparator: \.isWhitespace)
      .map { word in word.split { !$0.isPartOfWord }.map(String.init) }
      .filter { !$0.isEmpty }
  }

  func ranges(in text: String) -> [Range<String.Index>] {
    phrases.flatMap { phrase in
      var ranges: [Range<String.Index>] = []
      while let next = Self.range(
        of: phrase, in: text, from: ranges.last?.upperBound ?? text.startIndex)
      {
        ranges.append(next)
      }
      return ranges
    }
  }

  /// How many of the words the text holds.
  func count(in text: String) -> Int {
    phrases.count { Self.range(of: $0, in: text, from: text.startIndex) != nil }
  }

  /// The words that the text doesn't hold.
  func missing(from text: String) -> SearchWords {
    var missing = self
    missing.phrases.removeAll { Self.range(of: $0, in: text, from: text.startIndex) != nil }
    return missing
  }

  /// The text with the words marked, as the timeline shows it.
  func marked(in text: String) -> AttributedString {
    var marked = AttributedString(text)
    for range in ranges(in: text) {
      guard let range = Range(range, in: marked) else { continue }
      marked[range].swiftUI.backgroundColor = .accentContainer
      marked[range].swiftUI.underlineStyle = Text.LineStyle(color: .accent)
    }
    return marked
  }

  /// False when the text surely lacks the word. `range(of:)` is slow, and most entries of a long capture
  /// lack the words. ASCII has no accents, so there the bytes tell.
  private static func canHold(_ word: String, in text: String) -> Bool {
    // The counts are equal only for ASCII.
    guard text.utf8.count == text.utf16.count, word.utf8.count == word.utf16.count else {
      return true
    }
    var text = text.lowercased()
    var word = word.lowercased()
    return text.withUTF8 { text in
      word.withUTF8 { memmem(text.baseAddress, text.count, $0.baseAddress, $0.count) != nil }
    }
  }

  private static func range(
    of phrase: [String], in text: String, from start: String.Index
  ) -> Range<String.Index>? {
    // Once for each text, and not again for its next match.
    if start == text.startIndex, !canHold(phrase[0], in: text) { return nil }
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    var start = start
    while let first = text.range(of: phrase[0], options: options, range: start..<text.endIndex) {
      start = first.upperBound
      let startsWord =
        first.lowerBound == text.startIndex
        || !text[text.index(before: first.lowerBound)].isPartOfWord
      let end = phrase.dropFirst().reduce(first.upperBound as String.Index?) { end, part in
        guard let end else { return nil }
        let gap = text[end...].prefix { !$0.isPartOfWord }
        guard !gap.isEmpty else { return nil }
        return text.range(
          of: part, options: options.union(.anchored), range: gap.endIndex..<text.endIndex)?
          .upperBound
      }
      if startsWord, let end { return first.lowerBound..<end }
    }
    return nil
  }
}

extension Character {
  /// As FTS5's `unicode61` splits a text.
  fileprivate var isPartOfWord: Bool { isLetter || isNumber }
}

extension Capture {
  /// The index of the first entry that holds all the words, or else the most of those that the name
  /// lacks. Not of the first with any: a short word such as "the" is in nearly every entry.
  func bestMatch(for words: SearchWords) -> Int? {
    guard !words.isEmpty else { return nil }
    let all = entries.firstIndex { $0.searchableText.map(words.missing)?.isEmpty == true }
    if let all { return all }
    let others = words.missing(from: name ?? "")
    let counts = entries.map { entry in entry.searchableText.map(others.count) ?? 0 }
    guard let most = counts.max(), most > 0 else { return nil }
    return counts.firstIndex(of: most)
  }

  /// The text that a search found, from a little before the match, because a row shows only about 35
  /// characters.
  func preview(for words: SearchWords) -> String? {
    guard let index = bestMatch(for: words), let text = entries[index].searchableText,
      let match = words.ranges(in: text).map(\.lowerBound).min()
    else { return nil }
    let before = text[..<match].suffix(16)
    if before.startIndex == text.startIndex { return text.shortened }
    let start = before.firstIndex(where: \.isWhitespace) ?? match
    return "…" + text[start...].shortened
  }
}
