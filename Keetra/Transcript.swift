import FluidAudio

extension [Entry] {
  /// Groups words into entries that are short enough to sit between the notes and files around them.
  /// A new entry starts after a pause, or after a sentence once the entry is long enough. Speech
  /// without punctuation is split at 30 seconds.
  static func transcript(from words: [WordTiming]) -> [Entry] {
    var groups: [[WordTiming]] = []
    for word in words {
      if let group = groups.last, let first = group.first, let last = group.last {
        let length = last.endTime - first.startTime
        let endsSentence = last.word.last.map(".?!".contains) ?? false
        // From start to start, because FluidAudio can stretch a word's end over the pause after it.
        // A pause of 2 seconds gives at least 1.6, and speech without one rarely more than 1.4.
        if word.startTime - last.startTime < 1.5, length < 30, !(endsSentence && length >= 8) {
          groups[groups.count - 1].append(word)
          continue
        }
      }
      groups.append([word])
    }
    return groups.map { group in
      Entry(
        time: group[0].startTime,
        content: .transcript(text: group.map(\.word).joined(separator: " ")))
    }
  }

  /// Puts a new transcript in place of the old one, between the other entries.
  func replacingTranscript(with transcript: [Entry]) -> [Entry] {
    (filter { !$0.isTranscript } + transcript).sorted { $0.time < $1.time }
  }
}

extension Entry {
  var isTranscript: Bool { if case .transcript = content { true } else { false } }
}
