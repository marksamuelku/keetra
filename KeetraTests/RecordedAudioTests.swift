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

  /// The amplitudes are about -63 dB, a very quiet room, and -93 dB, the noise of a muted input.
  @Test(arguments: [(Float(0.001), true), (0.000_03, false), (0, false)])
  func tellsAQuietRoomFromASilentInput(amplitude: Float, hasSound: Bool) throws {
    #expect(try audio.append(tone(seconds: 0.1, amplitude: amplitude)) == 0)
    #expect(audio.hasSound == hasSound)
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

  /// Two people take turns on inputs 3 and 6. The other inputs carry the hiss of open preamps.
  @Test func oneMicrophoneOfManyKeepsItsLevelWithoutClicks() throws {
    for step in 0..<20 {
      let buffer = try tone(seconds: 0.1, channels: 8)
      let channels = try #require(buffer.floatChannelData)
      for channel in 0..<8 where channel != (step < 10 ? 2 : 5) {
        for frame in 0..<Int(buffer.frameLength) {
          channels[channel][frame] = .random(in: -0.001...0.001)
        }
      }
      _ = try audio.append(buffer)
    }

    let samples = audio.samples
    for turn in [2000..<14_000, 18_000..<30_000] {
      let peak = try #require(samples[turn].map(abs).max())
      #expect((0.45..<0.55).contains(peak))
    }
    // A 440 Hz tone at this level moves at most 0.09 between samples.
    let steps = zip(samples[2000..<30_000], samples[2001..<30_001]).map { abs($0 - $1) }
    #expect(try #require(steps.max()) < 0.12)
  }

  /// Input 7 is silent or carries a constant louder than the speech, which doesn't change how far the
  /// samples swing.
  @Test(arguments: [0, 0.2] as [Float])
  func quietSpeechKeepsItsLevelAfterAPauseAndBesideALouderInput(constant: Float) throws {
    for step in 0..<30 {
      let speech = try tone(
        seconds: 0.1, channels: 8, amplitude: step < 10 || step >= 20 ? 0.05 : 0)
      let channels = try #require(speech.floatChannelData)
      for frame in 0..<Int(speech.frameLength) {
        for channel in 0..<8 where channel != 2 { channels[channel][frame] = 0 }
        for channel in 0..<8 { channels[channel][frame] += .random(in: -0.001...0.001) }
        channels[6][frame] += constant
      }
      _ = try audio.append(speech)
    }

    let phraseStart = audio.samples[32_000..<32_320]
    let swing = try #require(phraseStart.max()) - #require(phraseStart.min())
    #expect((0.08..<0.12).contains(swing))
  }

  @Test func equalInputsKeepTheirLevelFromTheFirstSample() throws {
    _ = try audio.append(tone(seconds: 0.1, channels: 8))

    let peak = try #require(audio.samples.map(abs).max())
    #expect((0.45..<0.55).contains(peak))
  }

  @Test(arguments: [2, 8])
  func aPhraseOnEveryInputKeepsItsLevelFromTheStart(channels: Int) throws {
    for step in 0..<12 {
      let buffer = try tone(seconds: 0.1, channels: channels, amplitude: step < 10 ? 0 : 0.5)
      try addHiss(to: buffer)
      _ = try audio.append(buffer)
    }

    // The first 10 ms after the pause.
    let peak = try #require(audio.samples[16_000..<16_160].map(abs).max())
    #expect((0.4..<0.55).contains(peak))
  }

  @Test func oneInputKeepsItsLevelBesideQuieterCopiesOfIt() throws {
    for _ in 0..<5 {
      let buffer = try tone(seconds: 0.1, channels: 8, amplitude: 0.25)
      let close = try tone(seconds: 0.1)
      try #require(buffer.floatChannelData)[0].update(
        from: #require(close.floatChannelData)[0], count: Int(close.frameLength))
      _ = try audio.append(buffer)
    }

    let peak = try #require(audio.samples.map(abs).max())
    #expect((0.45..<0.55).contains(peak))
  }

  /// The hiss makes one input and then the other a little louder.
  @Test func equalInputsOfOppositePolarityDoNotCancelEachOther() throws {
    for _ in 0..<10 {
      let buffer = try tone(seconds: 0.1, channels: 2)
      let second = try #require(buffer.floatChannelData)[1]
      for frame in 0..<Int(buffer.frameLength) { second[frame] = -second[frame] }
      try addHiss(to: buffer)
      _ = try audio.append(buffer)
    }

    #expect((0.45..<0.55).contains(speechLevel()))
  }

  /// Each of the first three inputs is 0.8 dB louder than the one before, and the second is opposite.
  @Test func almostEqualInputsKeepTheirLevelBesideQuieterCopies() throws {
    for _ in 0..<10 {
      let buffer = try tone(seconds: 0.1, channels: 10)
      let channels = try #require(buffer.floatChannelData)
      for channel in 0..<10 {
        let gain: Float = channel < 3 ? [0.83, -0.91, 1][channel] : 0.3
        for frame in 0..<Int(buffer.frameLength) { channels[channel][frame] *= gain }
      }
      _ = try audio.append(buffer)
    }

    #expect((0.45..<0.55).contains(speechLevel()))
  }

  @Test func aCloseInputKeepsItsLevelBesideQuieterCopiesAndALouderHum() throws {
    for _ in 0..<10 {
      let buffer = try tone(seconds: 0.1, channels: 9, amplitude: 0.025)
      let channels = try #require(buffer.floatChannelData)
      let close = try tone(seconds: 0.1, amplitude: 0.05)
      let hum = try tone(seconds: 0.1, amplitude: 0.5, frequency: 60)
      channels[0].update(
        from: try #require(close.floatChannelData)[0], count: Int(close.frameLength))
      channels[8].update(from: try #require(hum.floatChannelData)[0], count: Int(hum.frameLength))
      _ = try audio.append(buffer)
    }

    #expect((0.045..<0.055).contains(speechLevel()))
  }

  /// Within 50 ms, tones of 440 and 410 Hz look a little alike.
  @Test func aQuietInputKeepsItsLevelBesideAMuchLouderUnrelatedOne() throws {
    for _ in 0..<10 {
      let buffer = try tone(seconds: 0.1, channels: 2, amplitude: 0.005)
      let loud = try tone(seconds: 0.1, amplitude: 0.5, frequency: 410)
      try #require(buffer.floatChannelData)[1].update(
        from: #require(loud.floatChannelData)[0], count: Int(loud.frameLength))
      _ = try audio.append(buffer)
    }

    #expect((0.0045..<0.0055).contains(speechLevel()))
  }

  @Test func speechBeforeABangOnEveryInputKeepsItsLevel() throws {
    for step in 0..<10 {
      let buffer = try tone(seconds: 0.1, channels: 8, amplitude: 0.05)
      let channels = try #require(buffer.floatChannelData)
      for channel in 0..<8 where channel != 2 {
        channels[channel].update(repeating: 0, count: Int(buffer.frameLength))
      }
      if step == 9 {
        for channel in 0..<8 { for frame in 3840..<4080 { channels[channel][frame] = 0.9 } }
      }
      _ = try audio.append(buffer)
    }

    // The bang is 80 ms into the last buffer. This is 70 to 20 ms before it.
    let peak = try #require(audio.samples[14_560..<15_360].map(abs).max())
    #expect((0.045..<0.055).contains(peak))
  }

  @Test func speechOnTwoInputsKeepsItsLevelBesideALoudHum() throws {
    for _ in 0..<10 {
      let buffer = try tone(seconds: 0.1, channels: 3, amplitude: 0.05)
      let hum = try tone(seconds: 0.1, amplitude: 0.5, frequency: 60)
      try #require(buffer.floatChannelData)[2].update(
        from: #require(hum.floatChannelData)[0], count: Int(hum.frameLength))
      _ = try audio.append(buffer)
    }

    #expect((0.045..<0.055).contains(speechLevel()))
  }

  /// 4196 frames are worked through as 4096 and then 100.
  @Test func aShortPieceAfterALongOneKeepsTheLevelSteady() throws {
    let seconds = 4196 * 20 / 48_000.0
    let shared = try tone(seconds: seconds, amplitude: 0.2, frequency: 110)
    let own = try tone(seconds: seconds, amplitude: 0.1, frequency: 170)
    let sharedSamples = try #require(shared.floatChannelData)[0]
    let ownSamples = try #require(own.floatChannelData)[0]
    for start in stride(from: 0, to: 4196 * 20, by: 4196) {
      let buffer = try tone(seconds: 4196 / 48_000.0, channels: 2)
      let channels = try #require(buffer.floatChannelData)
      for frame in 0..<Int(buffer.frameLength) {
        channels[0][frame] = sharedSamples[start + frame] + ownSamples[start + frame]
        channels[1][frame] = sharedSamples[start + frame] - ownSamples[start + frame]
      }
      _ = try audio.append(buffer)
    }

    // The inputs' own parts cancel out, which leaves the 110 Hz tone. Each piece holds a peak of it.
    let samples = audio.samples
    let peaks = stride(from: 3200, to: 25_600, by: 80).map { samples[$0..<$0 + 80].map(abs).max()! }
    #expect(try #require(peaks.max()) / #require(peaks.min()) < 1.05)
  }

  @Test func soundThatMovesToOneInputDuringSilenceKeepsItsLevel() throws {
    for step in 0..<11 {
      let buffer = try tone(
        seconds: 0.1, channels: 8, amplitude: (5..<10).contains(step) ? 0 : 0.5)
      if step == 10 {
        for channel in 1..<8 {
          try #require(buffer.floatChannelData)[channel].update(
            repeating: 0, count: Int(buffer.frameLength))
        }
      }
      _ = try audio.append(buffer)
    }

    // 10 to 60 ms after the silence.
    let peak = try #require(audio.samples[16_160..<16_960].map(abs).max())
    #expect((0.45..<0.55).contains(peak))
  }

  /// The quiet sound comes from another microphone, or from one input of the same interface.
  @Test(arguments: [1, 8])
  func aBangOnEveryInputDoesNotHoldTheNextSoundDown(channels: Int) throws {
    _ = try audio.append(tone(seconds: 0.1, channels: 8, amplitude: 0.9))
    for _ in 0..<10 {
      let quiet = try tone(seconds: 0.1, channels: channels, amplitude: 0.05)
      for channel in 1..<channels {
        try #require(quiet.floatChannelData)[channel].update(
          repeating: 0, count: Int(quiet.frameLength))
      }
      _ = try audio.append(quiet)
    }

    // From 0.1 to 0.2 s after the bang.
    let peak = try #require(audio.samples[3200..<4800].map(abs).max())
    #expect((0.045..<0.055).contains(peak))
  }

  @Test func silenceHasNoLevel() throws {
    #expect(try audio.append(tone(seconds: 0.1, amplitude: 0)) == 0)
  }

  /// Only the 440 Hz part. It and a 60 Hz hum fit 0.5 s a whole number of times, so the hum adds
  /// nothing.
  private func speechLevel() -> Double {
    let samples = audio.samples
    var (sine, cosine) = (0.0, 0.0)
    for index in 4000..<12_000 {
      let angle = Double(index) * 2 * .pi * 440 / RecordedAudio.sampleRate
      sine += Double(samples[index]) * sin(angle) / 4000
      cosine += Double(samples[index]) * cos(angle) / 4000
    }
    return hypot(sine, cosine)
  }

  private func addHiss(to buffer: AVAudioPCMBuffer) throws {
    let channels = try #require(buffer.floatChannelData)
    for channel in 0..<Int(buffer.format.channelCount) {
      for frame in 0..<Int(buffer.frameLength) {
        channels[channel][frame] += .random(in: -0.001...0.001)
      }
    }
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
