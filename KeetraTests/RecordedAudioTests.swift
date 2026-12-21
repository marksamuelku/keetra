import AVFoundation
import Testing

@testable import Keetra

struct RecordedAudioTests {
  private let audio = RecordedAudio()

  @Test func keepsRecordingWhenTheMicrophoneFormatChanges() throws {
    for (rate, channels) in [(48_000.0, 1), (44_100, 2), (16_000, 1), (48_000, 4)] {
      for _ in 0..<10 {
        let level = try audio.append(tone(seconds: 0.1, sampleRate: rate, channels: channels))
        #expect(level > 0.5, "\(channels) channels at \(rate) Hz")
      }
    }

    // The converter holds back about 10 ms for each format.
    #expect(abs(audio.duration - 4) < 0.05)
    #expect(audio.duration == Double(audio.samples.count) / 16_000)
  }

  @Test(arguments: [(7_500.0, 0.9..<1.1), (9_000, 0..<0.01)])
  func keepsHighSpeechSoundsAndDropsWhatTheModelCannotHear(
    frequency: Double, level: Range<Float>
  ) throws {
    for _ in 0..<10 { _ = try audio.append(tone(seconds: 0.1, frequency: frequency)) }

    // Without the ends, where the tone starts and stops.
    let peak = try #require(audio.samples[2000..<14_000].map(abs).max())
    #expect(level.contains(peak / 0.5))
  }

  /// Live text takes its times from its place in this audio, and notes from its length, so audio
  /// lost at the start or between two reads would move the text.
  @Test func readingAGrowingRecordingKeepsEverySoundAtItsTime() throws {
    var samples: [Float] = []
    for step in 0..<30 {
      _ = try audio.append(tone(seconds: 0.1, amplitude: step < 20 ? 0 : 0.5))
      samples += audio.second(from: samples.count)
    }

    #expect(samples == audio.samples)
    let firstSound = try #require(samples.firstIndex { abs($0) > 0.1 })
    #expect(abs(Double(firstSound) / 16_000 - 2) < 0.02)
  }

  @Test func silenceHasNoLevel() throws {
    #expect(try audio.append(tone(seconds: 0.1, amplitude: 0)) == 0)
  }
}

func tone(
  seconds: Double, sampleRate: Double = 48_000, channels: Int = 1, amplitude: Float = 0.5,
  frequency: Double = 440
) throws -> AVAudioPCMBuffer {
  let layout = try #require(
    AVAudioChannelLayout(
      layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | AudioChannelLayoutTag(channels)))
  let format = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, interleaved: false,
    channelLayout: layout)
  let frames = AVAudioFrameCount(seconds * sampleRate)
  let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
  buffer.frameLength = frames
  let samples = try #require(buffer.floatChannelData)
  for channel in 0..<channels {
    for frame in 0..<Int(frames) {
      samples[channel][frame] =
        amplitude * Float(sin(Double(frame) * 2 * .pi * frequency / sampleRate))
    }
  }
  return buffer
}
