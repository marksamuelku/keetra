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
    var mix = Mix()
  }

  /// Sets how loud the sum of the channels is. The sums of squares fade over about 30 s, so a pause
  /// between phrases doesn't change the gain.
  private struct Mix {
    var gain: Float = 1
    var loudestChannel: Float = 0
    var sum: Float = 0
  }

  private let state = Mutex(State())
  private let sampleCount = Atomic(0)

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
      var mix = state.mix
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
      return Self.level(of: output)
    }
  }

  /// Read while recording without waiting for `append`.
  var duration: TimeInterval { Double(sampleCount.load(ordering: .relaxed)) / Self.sampleRate }

  var samples: [Float] { state.withLock { $0.samples } }

  /// Up to a second of audio, and nothing at the end of what is recorded so far.
  func second(from position: Int) -> [Float] {
    state.withLock { Array($0.samples[position...].prefix(Int(Self.sampleRate))) }
  }

  /// Mixes the channels by hand: `AVAudioConverter` turns an audio interface's discrete channels
  /// into silence. The channels are added up, because an average makes one microphone quieter with
  /// every unused input, and the sum is scaled to the power of its loudest channel, because a stereo
  /// microphone's channels would add up to twice its level. The gain moves gradually, because a jump
  /// would click.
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

    var loudestChannel: Float = 0
    for channel in 0..<Int(buffer.format.channelCount) {
      let samples = channels[channel] + offset * buffer.stride
      var power: Float = 0
      vDSP_svesq(samples, buffer.stride, &power, vDSP_Length(count))
      loudestChannel = max(loudestChannel, power)
      vDSP_vadd(samples, buffer.stride, mono, 1, mono, 1, vDSP_Length(count))
    }
    var sum: Float = 0
    vDSP_svesq(mono, 1, &sum, vDSP_Length(count))

    let fade = exp(-Float(count) / Float(format.sampleRate * 30))
    loudestChannel += mix.loudestChannel * fade
    sum += mix.sum * fade
    var gain = mix.gain
    // A broken sample would otherwise stay in the sums and spoil the rest of the recording.
    if sum > 0, (loudestChannel + sum).isFinite {
      mix = Mix(
        gain: min((loudestChannel / sum).squareRoot(), 1), loudestChannel: loudestChannel, sum: sum)
    }
    var step = (mix.gain - gain) / Float(count)
    vDSP_vrampmul(mono, 1, &gain, &step, mono, 1, vDSP_Length(count))
    return slice
  }

  private static func level(of buffer: AVAudioPCMBuffer) -> Float {
    guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
    var rms: Float = 0
    vDSP_rmsqv(samples, 1, &rms, vDSP_Length(buffer.frameLength))
    // Speech sits between about -50 dB and -10 dB.
    return min(max((20 * log10(max(rms, .leastNormalMagnitude)) + 50) / 40, 0), 1)
  }
}
