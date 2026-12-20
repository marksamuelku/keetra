import AVFoundation
import Testing

@testable import Keetra

struct AudioWriterTests {
  private let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")

  @Test func keepsWritingWhenTheMicrophoneFormatChanges() throws {
    let writer = try AudioWriter(file: file)
    for (rate, channels) in [(48_000.0, 1), (44_100, 2), (16_000, 1), (48_000, 4)] {
      for _ in 0..<10 {
        let level = try writer.append(tone(seconds: 0.1, sampleRate: rate, channels: channels))
        #expect(level > 0.5, "\(channels) channels at \(rate) Hz")
      }
    }
    writer.close()

    let saved = try AVAudioFile(forReading: file)
    #expect(abs(Double(saved.length) / 48_000 - 4) < 0.01)
  }

  @Test func audioIsReadableBeforeTheFileIsClosed() throws {
    let writer = try AudioWriter(file: file)
    for _ in 0..<20 { _ = try writer.append(tone(seconds: 0.1)) }

    let saved = try AVAudioFile(forReading: file)
    #expect(Double(saved.length) / 48_000 > 1.8)
    writer.close()
  }

  @Test func durationIsTheAudioWrittenSoFar() throws {
    let writer = try AudioWriter(file: file)
    #expect(writer.duration == 0)
    for _ in 0..<10 { _ = try writer.append(tone(seconds: 0.1, sampleRate: 44_100, channels: 2)) }

    #expect(abs(writer.duration - 1) < 0.01)
    writer.close()

    let saved = try AVAudioFile(forReading: file)
    #expect(writer.duration == Double(saved.length) / 48_000)
  }

  @Test func silenceHasNoLevel() throws {
    let writer = try AudioWriter(file: file)
    #expect(try writer.append(tone(seconds: 0.1, amplitude: 0)) == 0)
  }
}

func tone(
  seconds: Double, sampleRate: Double = 48_000, channels: Int = 1, amplitude: Float = 0.5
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
      samples[channel][frame] = amplitude * sin(Float(frame) * 2 * .pi * 440 / Float(sampleRate))
    }
  }
  return buffer
}
