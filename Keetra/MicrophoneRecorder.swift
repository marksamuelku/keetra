import AVFoundation

/// Records the default microphone into a file, and keeps going when the person switches microphones.
@MainActor
final class MicrophoneRecorder {
  struct NoMicrophone: Error {}

  /// One level per buffer, from 0 to 1. Throws when recording can't go on; what was recorded until
  /// then is in the file.
  let levels: AsyncThrowingStream<Float, any Error>

  private let engine = AVAudioEngine()
  private let writer: AudioWriter
  private let continuation: AsyncThrowingStream<Float, any Error>.Continuation
  private var deviceChanges: Task<Void, Never>?

  init(file: URL) throws {
    writer = try AudioWriter(file: file)
    (levels, continuation) = AsyncThrowingStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    // Subscribed before the engine starts, because a change during the start would be missed.
    let changes = NotificationCenter.default
      .notifications(named: .AVAudioEngineConfigurationChange, object: engine).map { _ in }
    try listen()
    deviceChanges = Task { [weak self] in
      for await _ in changes {
        guard let self else { return }
        do {
          try listen()
        } catch {
          continuation.finish(throwing: error)
        }
      }
    }
  }

  func stop() {
    deviceChanges?.cancel()
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    writer.close()
    continuation.finish()
  }

  private func listen() throws {
    let input = engine.inputNode
    input.removeTap(onBus: 0)
    let format = input.outputFormat(forBus: 0)
    // Installing a tap without a microphone raises an Objective-C exception, which can't be caught.
    guard format.sampleRate > 0, format.channelCount > 0 else { throw NoMicrophone() }
    // Without @Sendable the closure would inherit the main actor and trap on the audio thread.
    input.installTap(onBus: 0, bufferSize: 4096, format: format) {
      @Sendable [writer, continuation] buffer, _ in
      do {
        continuation.yield(try writer.append(buffer))
      } catch {
        continuation.finish(throwing: error)
      }
    }
    engine.prepare()
    try engine.start()
  }
}
