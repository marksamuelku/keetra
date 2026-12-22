import AVFoundation
import Accelerate
import Synchronization

/// One recording's audio, held only in memory: 16 kHz mono, which the speech model takes. An hour is
/// about 230 MB.
final class RecordedAudio: Sendable {
  static let sampleRate = 16_000.0

  private struct State {
    var samples: [Float] = []
    var converter: AVAudioConverter?
    var mix = Mix(channelCount: 1)
  }

  /// The gain of each channel, and the recent sound it comes from.
  fileprivate struct Mix {
    var gains: [Float]
    /// The average product of every two channels' samples, a row per channel. A channel with itself
    /// gives its power.
    var products: [Float]
    /// The power of each channel in the last block alone.
    var lastPowers: [Float]
    /// Whether each channel was the loudest one with its sound in the last block.
    var leads: [Bool]

    init(channelCount: Int) {
      gains = Array(repeating: 1, count: channelCount)
      products = Array(repeating: 0, count: channelCount * channelCount)
      lastPowers = Array(repeating: 0, count: channelCount)
      leads = Array(repeating: false, count: channelCount)
    }
  }

  private let state = Mutex(State())
  private let sampleCount = Atomic(0)
  private let hasHeardSound = Atomic(false)

  /// Returns the buffer's level, from 0 (silent) to 1. The format may change between calls, as it
  /// does when the person switches microphones.
  func append(_ buffer: AVAudioPCMBuffer) throws -> Float {
    try state.withLock { state in
      let sampleRate = buffer.format.sampleRate
      if state.converter?.inputFormat.sampleRate != sampleRate,
        let input = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
        let mono = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1)
      {
        state.converter = AVAudioConverter(from: input, to: mono)
        // The default setting weakens the high sounds of speech and adds noise from above 8 kHz.
        state.converter?.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
        state.converter?.sampleRateConverterQuality = AVAudioQuality.medium.rawValue
      }
      // The resampler can hand back a few frames it held from the previous buffer.
      let capacity =
        AVAudioFrameCount(Double(buffer.frameLength) * Self.sampleRate / sampleRate) + 64
      guard let converter = state.converter,
        let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
      else { throw CocoaError(.featureUnsupported) }

      // Read here because the converter deadlocks when its properties are read inside the block.
      let inputFormat = converter.inputFormat
      let channelCount = Int(buffer.format.channelCount)
      var mix =
        state.mix.gains.count == channelCount ? state.mix : Mix(channelCount: channelCount)
      var offset = 0
      var conversionError: NSError?
      converter.convert(to: output, error: &conversionError) { _, status in
        guard
          let slice = Self.monoSlice(
            of: buffer, from: offset, format: inputFormat, mix: &mix)
        else {
          status.pointee = .noDataNow
          return nil
        }
        offset += Int(slice.frameLength)
        status.pointee = .haveData
        return slice
      }
      state.mix = mix
      if let conversionError { throw conversionError }
      if let channel = output.floatChannelData?[0] {
        state.samples += UnsafeBufferPointer(start: channel, count: Int(output.frameLength))
      }
      sampleCount.store(state.samples.count, ordering: .relaxed)
      let decibels = Self.decibels(of: output)
      // Far below a quiet room, which the level already shows as 0. A muted input sends zeros, or a
      // little noise of its own.
      if decibels > -80 { hasHeardSound.store(true, ordering: .relaxed) }
      // Speech sits between about -50 dB and -10 dB.
      return min(max((decibels + 50) / 40, 0), 1)
    }
  }

  /// Read while recording without waiting for `append`.
  var duration: TimeInterval { Double(sampleCount.load(ordering: .relaxed)) / Self.sampleRate }

  /// Whether the microphone has sent anything but silence so far.
  var hasSound: Bool { hasHeardSound.load(ordering: .relaxed) }

  var samples: [Float] { state.withLock { $0.samples } }

  /// Up to a second of audio, and nothing at the end of what is recorded so far.
  func second(from position: Int) -> [Float] {
    state.withLock { Array($0.samples[position...].prefix(Int(Self.sampleRate))) }
  }

  /// Mixes the channels by hand: `AVAudioConverter` turns an audio interface's discrete channels
  /// into silence. The channels are added up, because an average makes one microphone quieter with
  /// every unused input. Channels with the same sound, such as a stereo microphone's, would add up
  /// to more than any of them, so each is turned down by how much of its sound the others share.
  ///
  /// Slices stay within 4096 frames because the converter holds back the rest of a longer one, and
  /// it would be lost when recording stops. Returns nil at the end of the buffer.
  private static func monoSlice(
    of buffer: AVAudioPCMBuffer, from offset: Int, format: AVAudioFormat, mix: inout Mix
  ) -> AVAudioPCMBuffer? {
    let count = min(Int(buffer.frameLength) - offset, 4096)
    guard count > 0, let channels = buffer.floatChannelData,
      let slice = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
      let mono = slice.floatChannelData?[0]
    else { return nil }
    slice.frameLength = AVAudioFrameCount(count)
    vDSP_vclr(mono, 1, vDSP_Length(count))

    // Blocks of about 10 ms, so that a bang doesn't set the gains of the speech before it.
    let blockCount = max(Int((Double(count) * 100 / format.sampleRate).rounded()), 1)
    for block in 0..<blockCount {
      let start = count * block / blockCount
      let end = count * (block + 1) / blockCount
      mix.add(
        channels, from: offset + start, count: end - start, stride: buffer.stride,
        sampleRate: format.sampleRate, to: mono + start)
    }
    return slice
  }

  private static func decibels(of buffer: AVAudioPCMBuffer) -> Float {
    guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else {
      return -.infinity
    }
    var rms: Float = 0
    vDSP_rmsqv(samples, 1, &rms, vDSP_Length(buffer.frameLength))
    return 20 * log10(max(rms, .leastNormalMagnitude))
  }
}

extension RecordedAudio.Mix {
  /// Adds one block of every channel to `mono`, each with its own gain.
  fileprivate mutating func add(
    _ channels: UnsafePointer<UnsafeMutablePointer<Float>>, from offset: Int, count: Int,
    stride: Int, sampleRate: Double, to mono: UnsafeMutablePointer<Float>
  ) {
    let previous = self
    update(channels, from: offset, count: count, stride: stride, sampleRate: sampleRate)
    for channel in gains.indices {
      // A jump would click, unless the sound before it was much quieter. There a slow change would
      // give the start of a phrase the gain of the pause.
      let earlierPart =
        previous.lastPowers[channel] / max(lastPowers[channel], .leastNormalMagnitude)
      let rampCount = Int(Float(count) * min(earlierPart, 1))
      let samples = channels[channel] + offset * stride
      var gain = previous.gains[channel]
      var step = (gains[channel] - gain) / Float(max(rampCount, 1))
      vDSP_vrampmuladd(samples, stride, &gain, &step, mono, 1, vDSP_Length(rampCount))
      vDSP_vsma(
        samples + rampCount * stride, stride, &gains[channel], mono + rampCount, 1,
        mono + rampCount, 1, vDSP_Length(count - rampCount))
    }
  }

  private mutating func update(
    _ channels: UnsafePointer<UnsafeMutablePointer<Float>>, from offset: Int, count: Int,
    stride: Int, sampleRate: Double
  ) {
    let channelCount = gains.count
    var block = products
    for row in 0..<channelCount {
      for column in 0...row {
        var product: Float = 0
        vDSP_dotpr(
          channels[row] + offset * stride, stride, channels[column] + offset * stride, stride,
          &product, vDSP_Length(count))
        block[row * channelCount + column] = product / Float(count)
        block[column * channelCount + row] = product / Float(count)
      }
    }
    let powers = (0..<channelCount).map { block[$0 * channelCount + $0] }
    // A broken sample would otherwise stay in the products and spoil the rest of the recording.
    guard powers.allSatisfy(\.isFinite) else { return }
    lastPowers = powers

    // A block holds too little sound to show how the channels relate, so about 50 ms of earlier
    // sound counts too. It counts for less where it was over 10 times as powerful, because a bang on
    // every input would hold the next words down. Smaller drops happen within a word. A block of a
    // few samples removes less, because its power depends on which part of a wave it holds.
    let fade = exp(-Float(count) / Float(sampleRate * 0.05))
    let certainty = min(Float(count) / Float(sampleRate / 100), 1)
    let keep = (0..<channelCount).map { channel in
      let earlier = products[channel * channelCount + channel]
      let limit = 10 * powers[channel]
      return earlier > limit ? pow(limit / earlier, certainty) : 1
    }
    for row in 0..<channelCount {
      for column in 0..<channelCount {
        let index = row * channelCount + column
        products[index] =
          products[index] * keep[row] * keep[column] * fade + block[index] * (1 - fade)
      }
    }

    let average = (0..<channelCount).map { products[$0 * channelCount + $0] }
    for row in 0..<channelCount where average[row] > 0 {
      // 1 for the channel itself, 1 for each equal one and 0 for each unrelated one. A quieter
      // channel with the same sound adds less.
      var shared: Float = 0
      for column in 0..<channelCount {
        let product = products[row * channelCount + column] / average[row]
        shared += product * product * min(average[row] / average[column], 1)
      }
      gains[row] = 1 / shared
    }
    // Many quieter copies turn a channel down by more than they add back. The loudest channel with a
    // sound makes up the difference. One that shares its sound with a louder channel must not: a late
    // copy would cancel more of that sound.
    //
    // A leading channel keeps the lead until another is 1 dB louder. With opposite channels, every
    // change of the lead takes the sound through silence, and a little hiss would change it often.
    let strength = (0..<channelCount).map { average[$0] * (leads[$0] ? 1.25 : 1) }
    let missing = (0..<channelCount).map { row in
      guard average[row] > 0 else { return Float(0) }
      var kept: Float = 0
      var sharedWithLouder: Float = 0
      for column in 0..<channelCount where average[column] > 0 {
        let product = products[row * channelCount + column]
        // The product of two tiny powers would round to 0.
        let correlation = product / average[row].squareRoot() / average[column].squareRoot()
        // Divided by the louder power. A small chance correlation with a much louder channel would
        // otherwise count for more than the channel's own sound.
        kept += gains[column] * correlation * abs(product) / max(average[row], average[column])
        // Of two equally loud channels the first leads. If both made up the difference, opposite ones
        // would still cancel each other.
        if (strength[column], row) > (strength[row], column) {
          sharedWithLouder += correlation * correlation
        }
      }
      // Unrelated sounds correlate a little by chance, so the limit is a tenth and not 0.
      leads[row] = sharedWithLouder < 0.1
      return max(1 - kept, 0) * max(1 - 10 * sharedWithLouder, 0)
    }
    vDSP.add(gains, missing, result: &gains)
  }
}
