import AVFoundation
import Testing

@testable import Keetra

struct ParakeetTests {
  /// Live text takes its times from its place in this audio, and notes from a clock that starts with
  /// the recording, so audio lost at the start or between two reads would move the text.
  @Test func readingAGrowingRecordingKeepsEverySoundAtItsTime() throws {
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
    let writer = try AudioWriter(file: file)
    var reader: RecordingReader?
    var position: AVAudioFramePosition = 0
    var samples: [Float] = []
    for step in 0..<30 {
      _ = try writer.append(tone(seconds: 0.1, amplitude: step < 20 ? 0 : 0.5))
      guard let recording = try? AVAudioFile(forReading: file) else { continue }
      recording.framePosition = position
      let current = try reader ?? RecordingReader(format: recording.processingFormat)
      reader = current
      while let buffer = try current.next(from: recording) {
        let channel = try #require(buffer.floatChannelData)[0]
        samples += UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
      }
      position = recording.framePosition
    }
    writer.close()

    let firstSound = try #require(samples.firstIndex { abs($0) > 0.1 })
    #expect(abs(Double(firstSound) / 16_000 - 2) < 0.02)
  }
}
