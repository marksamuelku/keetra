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
    var weights: [Float] = []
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
      var weights = state.weights
      var offset = 0
      var conversionError: NSError?
      converter.convert(to: output, error: &conversionError) { _, status in
        guard
          let slice = Self.monoSlice(
            of: buffer, from: offset, format: inputFormat, weights: &weights)
        else {
          status.pointee = .noDataNow
          return nil
        }
        offset += Int(slice.frameLength)
        status.pointee = .haveData
        return slice
      }
      state.weights = weights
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
  /// into silence. Each channel counts by its share of the power, because a plain average makes one
  /// microphone quieter with every unused input. `weights` holds the shares the previous slice ended
  /// with, and the mix moves from them gradually, because a jump would click.
  ///
  /// Slices stay within 4096 frames because the converter holds back the rest of a longer one, and
  /// it would be lost when recording stops. Returns nil at the end of the buffer.
  private static func monoSlice(
    of buffer: AVAudioPCMBuffer, from offset: Int, format: AVAudioFormat, weights: inout [Float]
  ) -> AVAudioPCMBuffer? {
    let count = min(Int(buffer.frameLength) - offset, 4096)
    guard count > 0, let channels = buffer.floatChannelData,
      let slice = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
      let mono = slice.floatChannelData?[0]
    else { return nil }
    slice.frameLength = AVAudioFrameCount(count)
    vDSP_vclr(mono, 1, vDSP_Length(count))

    let powers = (0..<Int(buffer.format.channelCount)).map { channel in
      var power: Float = 0
      vDSP_measqv(
        channels[channel] + offset * buffer.stride, buffer.stride, &power, vDSP_Length(count))
      return power
    }
    let total = powers.reduce(0, +)
    guard total > 0 else { return slice }
    let shares = powers.map { $0 / total }
    let previous = weights.count == shares.count ? weights : shares
    for channel in shares.indices {
      var weight = previous[channel]
      var step = (shares[channel] - weight) / Float(count)
      vDSP_vrampmuladd(
        channels[channel] + offset * buffer.stride, buffer.stride, &weight, &step, mono, 1,
        vDSP_Length(count))
    }
    weights = shares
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
