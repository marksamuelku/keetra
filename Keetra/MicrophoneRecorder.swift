import AVFoundation

/// The input `CaptureModel` records from. Tests fake it, because the real one needs a microphone
/// and the person's permission.
protocol Microphone: Sendable {
  /// What macOS calls the input in use. Nil without one.
  var inputName: String? { get }
  func requestAccess() async -> Bool
  /// Returns once the input runs. The audio follows on the recording's levels.
  func start() async throws -> any Recording
}

protocol Recording: Actor {
  /// One level per buffer, from 0 to 1. Throws when recording can't go on; what was recorded until
  /// then is in the audio.
  nonisolated var levels: AsyncThrowingStream<Float, any Error> { get }
  nonisolated var audio: RecordedAudio { get }
  func stop()
}

struct SystemMicrophone: Microphone {
  var inputName: String? { AVCaptureDevice.default(for: .audio)?.localizedName }

  func requestAccess() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

  func start() async throws -> any Recording { try await MicrophoneRecorder() }
}

/// Records the default microphone into memory, and keeps going when the person switches microphones.
/// An actor because macOS can take seconds to start the microphone the first time, which would
/// freeze the window on the main actor.
actor MicrophoneRecorder: Recording {
  struct NoMicrophone: Error {}

  nonisolated let levels: AsyncThrowingStream<Float, any Error>
  nonisolated let audio = RecordedAudio()

  private let engine = AVAudioEngine()
  private let continuation: AsyncThrowingStream<Float, any Error>.Continuation
  private var deviceChanges: Task<Void, Never>?

  init() async throws {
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
      @Sendable [audio, continuation] buffer, _ in
      do {
        continuation.yield(try audio.append(buffer))
      } catch {
        continuation.finish(throwing: error)
      }
    }
    engine.prepare()
    try engine.start()
  }
}
