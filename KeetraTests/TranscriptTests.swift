import FluidAudio
import Testing

@testable import Keetra

struct TranscriptTests {
  private func words(_ text: String, from start: Double, every step: Double) -> [WordTiming] {
    text.split(separator: " ").enumerated().map { index, word in
      let time = start + Double(index) * step
      return WordTiming(word: String(word), startTime: time, endTime: time + step)
    }
  }

  @Test func splitsAfterALongEnoughSentence() {
    let entries = [Entry].transcript(
      from: words("One two three four. Five six seven eight. Nine ten.", from: 1, every: 1))

    #expect(
      entries == [
        Entry(time: 1, content: .transcript(text: "One two three four. Five six seven eight.")),
        Entry(time: 9, content: .transcript(text: "Nine ten.")),
      ])
  }

  @Test func splitsAtAPause() {
    let spoken = words("so this", from: 0, every: 0.5) + words("and that", from: 3, every: 0.5)

    #expect([Entry].transcript(from: spoken).map(\.time) == [0, 3])
  }

  /// Word times that Parakeet gave for pauses of 3.7 and 2 seconds. FluidAudio can stretch the end of
  /// the last word over the pause, and does it differently in live text and in the final pass.
  @Test(arguments: [(5.92, 7.6, 9.6), (5.92, 9.6, 9.52), (4.56, 6.24, 6.24)])
  func aNoteInAPauseStaysBetweenTheWordsAroundIt(
    lastStart: Double, lastEnd: Double, nextStart: Double
  ) {
    let spoken = [
      WordTiming(word: "down.", startTime: lastStart, endTime: lastEnd),
      WordTiming(word: "And", startTime: nextStart, endTime: nextStart + 0.2),
    ]
    let note = Entry(time: lastStart + 1, content: .note(text: "a"))

    #expect(
      [note].replacingTranscript(with: .transcript(from: spoken)) == [
        Entry(time: lastStart, content: .transcript(text: "down.")), note,
        Entry(time: nextStart, content: .transcript(text: "And")),
      ])
  }

  /// The longest gap that Parakeet's final pass gave in 200 seconds of read speech.
  @Test func doesNotSplitAtAShortGap() {
    let spoken = [
      WordTiming(word: "stockings.", startTime: 0, endTime: 1.36),
      WordTiming(word: "And", startTime: 1.36, endTime: 1.6),
    ]

    #expect([Entry].transcript(from: spoken).count == 1)
  }

  @Test func splitsLongSpeechWithoutPunctuation() {
    let spoken = words(
      Array(repeating: "word", count: 70).joined(separator: " "), from: 0, every: 1)

    #expect([Entry].transcript(from: spoken).map(\.time) == [0, 30, 60])
  }

  @Test func replacingTheTranscriptKeepsNotesInTimeOrder() {
    let note = Entry(time: 5, content: .note(text: "a"))
    let old = [Entry(time: 0, content: .transcript(text: "old")), note]
    let new = [3.0, 8].map { Entry(time: $0, content: .transcript(text: "new")) }

    #expect(old.replacingTranscript(with: new) == [new[0], note, new[1]])
  }
}
