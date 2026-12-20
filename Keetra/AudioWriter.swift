import AVFoundation
import Accelerate
import Synchronization

/// Writes microphone buffers to disk as they arrive, as 48 kHz mono, so a crash loses only the last
/// moment. The file is CAF because an unclosed `.m4a` can't be read back.
final class AudioWriter: Sendable {
  private struct State {
    let file: AVAudioFile
    let lock: FileHandle
    var converter: AVAudioConverter?
  }

  private let state: Mutex<State?>
  private let framesWritten = Atomic(0)

  init(file url: URL) throws {
    let file = try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: 48_000,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
      ],
      commonFormat: .pcmFormatFloat32, interleaved: false)
    state = Mutex(State(file: file, lock: try FileHandle.recordingLock(on: url)))
  }

  /// Returns the buffer's level, from 0 (silent) to 1. The format may change between calls, as it
  /// does when the person switches microphones. Does nothing after `close()`.
  func append(_ buffer: AVAudioPCMBuffer) throws -> Float {
    try state.withLock { state in
      guard let file = state?.file else { return 0 }
      let sampleRate = buffer.format.sampleRate
      if state?.converter?.inputFormat.sampleRate != sampleRate,
        let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
      {
        state?.converter = AVAudioConverter(from: mono, to: file.processingFormat)
      }
      let ratio = file.processingFormat.sampleRate / sampleRate
      // The resampler can hand back a few frames it held from the previous buffer.
      let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
      guard let converter = state?.converter,
        let output = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capacity)
      else { throw CocoaError(.fileWriteUnknown) }

      // Read here because the converter deadlocks when its properties are read inside the block.
      let inputFormat = converter.inputFormat
      var offset = 0
      var conversionError: NSError?
      converter.convert(to: output, error: &conversionError) { _, status in
        guard let slice = Self.monoSlice(of: buffer, from: offset, format: inputFormat)
        else {
          status.pointee = .noDataNow
          return nil
        }
        offset += Int(slice.frameLength)
        status.pointee = .haveData
        return slice
      }
      if let conversionError { throw conversionError }
      try file.write(from: output)
      framesWritten.add(Int(output.frameLength), ordering: .relaxed)
      return Self.level(of: output)
    }
  }

  /// The length of the audio in the file. Read while recording without waiting for `append`.
  var duration: TimeInterval { Double(framesWritten.load(ordering: .relaxed)) / 48_000 }

  func close() {
    state.withLock { state in
      state?.file.close()
      state = nil
    }
  }

  /// Averages the channels by hand: `AVAudioConverter` turns an audio interface's discrete channels
  /// into silence. Slices stay within 4096 frames because the converter holds back the rest of a
  /// longer one, and it would be lost when recording stops. Returns nil at the end of the buffer.
  private static func monoSlice(
    of buffer: AVAudioPCMBuffer, from offset: Int, format: AVAudioFormat
  ) -> AVAudioPCMBuffer? {
    let count = min(Int(buffer.frameLength) - offset, 4096)
    guard count > 0, let channels = buffer.floatChannelData,
      let slice = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
      let mono = slice.floatChannelData?[0]
    else { return nil }
    slice.frameLength = AVAudioFrameCount(count)
    vDSP_vclr(mono, 1, vDSP_Length(count))
    var share = 1 / Float(buffer.format.channelCount)
    for channel in 0..<Int(buffer.format.channelCount) {
      vDSP_vsma(
        channels[channel] + offset * buffer.stride, buffer.stride, &share, mono, 1, mono, 1,
        vDSP_Length(count))
    }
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
