import AVFoundation
import FluidAudio

/// What Keetra asks of a speech model. The tests replace it, because the real one is a 483 MB
/// download.
protocol SpeechRecognizer: Actor {
  nonisolated var isDownloaded: Bool { get }
  /// Downloads the model when it is missing or damaged. Reports how much is downloaded, from 0 to 1,
  /// and then nil while macOS prepares it.
  func load(progress: @escaping @Sendable (Double?) -> Void) async throws
  func unload() async
  /// Takes 16 kHz mono samples. Returns no words for audio without speech.
  func transcribe(_ samples: [Float]) async throws -> [WordTiming]
  /// Follows a recording from its start while it grows, until the task is cancelled. Each update holds
  /// all words so far, because a later one can correct an earlier one.
  func follow(
    _ audio: RecordedAudio, onUpdate: @escaping @MainActor ([WordTiming]) -> Void
  ) async throws
}

/// Parakeet TDT v3, through FluidAudio.
actor Parakeet: SpeechRecognizer {
  private let folder: URL
  private var loaded: (models: AsrModels, manager: AsrManager)?

  init(modelsFolder: URL) {
    // FluidAudio looks for the model under this name, whatever the last part of the path says.
    folder = modelsFolder.appending(path: "parakeet-tdt-0.6b-v3")
    // Its debug messages hold transcript text.
    AppLogger.minimumLevel = .warning
  }

  nonisolated var isDownloaded: Bool { AsrModels.modelsExist(at: folder, version: .v3) }

  func load(progress: @escaping @Sendable (Double?) -> Void) async throws {
    let models = try await AsrModels.downloadAndLoad(to: folder) { update in
      switch update.phase {
      // Without files, it reports a model that is already on disk.
      case .downloading(_, let files) where files > 0:
        // The download is the first half of FluidAudio's scale, and loading is the second.
        progress(min(update.fractionCompleted * 2, 1))
      case .compiling: progress(nil)
      case .listing, .downloading: break
      }
    }
    loaded = (models, AsrManager(models: models))
  }

  func unload() async {
    let manager = loaded?.manager
    loaded = nil
    await manager?.cleanup()
  }

  func transcribe(_ samples: [Float]) async throws -> [WordTiming] {
    guard let manager = loaded?.manager else { throw ASRError.notInitialized }
    // FluidAudio throws for a recording this short, and no word fits in it.
    guard
      Double(samples.count) / RecordedAudio.sampleRate
        > ASRConstants.minimumAudioDurationSeconds
    else { return [] }
    var state = TdtDecoderState.make()
    let result = try await manager.transcribe(samples, decoderState: &state)
    return buildWordTimings(from: result.tokenTimings ?? [])
  }

  func follow(
    _ audio: RecordedAudio, onUpdate: @escaping @MainActor ([WordTiming]) -> Void
  ) async throws {
    guard let models = loaded?.models else { throw ASRError.notInitialized }
    // Measured in docs/decisions/0002-live-chunk-length.md.
    let live = SlidingWindowAsrManager(
      config: SlidingWindowAsrConfig(
        chunkSeconds: 3, leftContextSeconds: 10, rightContextSeconds: 2))
    try await live.loadModels(models)
    let updates = await live.tokenUpdates
    try await live.startStreaming()
    do {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await Self.feed(audio, to: live) }
        group.addTask {
          var tokens: [TokenTiming] = []
          for try await update in updates {
            tokens.removeSubrange(update.revision.retainedTokenCount...)
            tokens += update.tokens
            await onUpdate(buildWordTimings(from: tokens.filter { $0.token != "<unk>" }))
          }
        }
        defer { group.cancelAll() }
        try await group.next()
      }
    } catch {
      await live.cleanup()
      throw error
    }
    await live.cleanup()
  }

  /// Reads the recording instead of taking the microphone's buffers, so speech from before the model
  /// was loaded isn't lost. Once the model is ready, a second copy of that speech waits in memory
  /// until it is transcribed, about 230 MB for an hour; feed it at the model's pace if that matters.
  private static func feed(_ audio: RecordedAudio, to live: SlidingWindowAsrManager) async throws {
    var position = 0
    while true {
      let samples = audio.second(from: position)
      if samples.isEmpty {
        try await Task.sleep(for: .milliseconds(250))
      } else {
        await live.streamAudio(try buffer(of: samples))
        position += samples.count
      }
    }
  }

  private static func buffer(of samples: [Float]) throws -> sending AVAudioPCMBuffer {
    let count = AVAudioFrameCount(samples.count)
    guard
      let format = AVAudioFormat(
        standardFormatWithSampleRate: RecordedAudio.sampleRate, channels: 1),
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
      let channel = buffer.floatChannelData?[0]
    else { throw CocoaError(.featureUnsupported) }
    channel.update(from: samples, count: samples.count)
    buffer.frameLength = count
    return buffer
  }
}
