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
      from: words("One two. Three four. Five six.", from: 1, every: 2))

    #expect(
      entries == [
        Entry(time: 1, content: .transcript(text: "One two. Three four.")),
        Entry(time: 9, content: .transcript(text: "Five six.")),
      ])
  }

  @Test func splitsAtAPause() {
    let spoken = words("so this", from: 0, every: 0.5) + words("and that", from: 3, every: 0.5)

    #expect([Entry].transcript(from: spoken).map(\.time) == [0, 3])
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
