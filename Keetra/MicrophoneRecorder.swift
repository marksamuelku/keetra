import AVFoundation

/// The input `CaptureModel` records from. Tests fake it, because the real one needs a microphone
/// and the person's permission.
protocol Microphone: Sendable {
  func requestAccess() async -> Bool
  /// Returns once the input runs. The audio follows on the recording's levels.
  func start(recordingInto file: URL) async throws -> any Recording
}

protocol Recording: Actor {
  /// One level per buffer, from 0 to 1. Throws when recording can't go on; what was recorded until
  /// then is in the file.
  nonisolated var levels: AsyncThrowingStream<Float, any Error> { get }
  /// The length of the audio saved so far.
  nonisolated var duration: TimeInterval { get }
  func stop()
}

struct SystemMicrophone: Microphone {
  func requestAccess() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

  func start(recordingInto file: URL) async throws -> any Recording {
    try await MicrophoneRecorder(file: file)
  }
}

/// Records the default microphone into a file, and keeps going when the person switches microphones.
/// An actor because macOS can take seconds to start the microphone the first time, which would
/// freeze the window on the main actor.
actor MicrophoneRecorder: Recording {
  struct NoMicrophone: Error {}

  nonisolated let levels: AsyncThrowingStream<Float, any Error>

  private let engine = AVAudioEngine()
  private let writer: AudioWriter
  private let continuation: AsyncThrowingStream<Float, any Error>.Continuation
  private var deviceChanges: Task<Void, Never>?

  init(file: URL) async throws {
    writer = try AudioWriter(file: file)
    (levels, continuation) = AsyncThrowingStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    // Subscribed before the engine starts, because a change during the start would be missed.
    let changes = NotificationCenter.default
      .notifications(named: .AVAudioEngineConfigurationChange, object: engine).map { _ in }
    do {
      try listen()
      deviceChanges = Task { [weak self] in
        for await _ in changes {
          guard let self else { return }
          do {
            try await listen()
          } catch {
            continuation.finish(throwing: error)
          }
        }
      }
    } catch {
      stop()
      throw error
    }
  }

  nonisolated var duration: TimeInterval { writer.duration }

  /// Loads the audio components ahead of the first recording. Skipped until the person allows the
  /// microphone, so it never asks for it.
  static func warmUp() async {
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
    _ = AVAudioEngine().inputNode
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
    // Without @Sendable the closure would inherit the actor and trap on the audio thread.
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
