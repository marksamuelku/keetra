import AVFoundation
import FluidAudio
import os

/// What Keetra asks of a speech model. The tests replace it, because the real one is a 464 MB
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

/// Parakeet TDT v2, which knows only English, through FluidAudio.
actor Parakeet: SpeechRecognizer {
  /// The user default that says macOS has prepared the model for Keetra. It does that for each app, so
  /// a model that another app put on disk still needs it.
  static let preparedKey = "parakeetV2Prepared"

  private static let name = "parakeet-tdt-0.6b-v2"

  private let sharedModels: URL
  private let ownModels: URL
  private var loaded: (models: AsrModels, manager: AsrManager)?
  private let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "speech")

  /// The model is kept in `sharedModels`, where other apps with FluidAudio look for it too.
  init(sharedModels: URL, ownModels: URL) {
    self.sharedModels = sharedModels
    self.ownModels = ownModels
    // Its debug messages hold transcript text.
    AppLogger.minimumLevel = .warning
  }

  private nonisolated var folder: URL { sharedModels.appending(path: Self.name) }

  nonisolated var isDownloaded: Bool { AsrModels.modelsExist(at: folder, version: .v2) }

  func load(progress: @escaping @Sendable (Double?) -> Void) async throws {
    if isDownloaded {
      progress(nil)
      do {
        loaded = try readFromDisk()
      } catch {
        logger.error("The speech model on disk doesn't load: \(error)")
      }
    }
    if loaded == nil {
      try await fetch(progress: progress)
      progress(nil)
      loaded = try readFromDisk()
    }
    UserDefaults.standard.set(true, forKey: Self.preparedKey)
  }

  /// FluidAudio's own `load` deletes files that don't load, and other apps use these.
  private func readFromDisk() throws -> (models: AsrModels, manager: AsrManager) {
    let models = try AsrModels.loadLocal(from: folder, version: .v2)
    return (models, AsrManager(models: models))
  }

  /// Fills Keetra's own folder and then moves the whole model, so a download that fails or is cut off
  /// changes nothing in the shared one.
  private func fetch(progress: @escaping @Sendable (Double?) -> Void) async throws {
    let files = FileManager.default
    let download = ownModels.appending(path: Self.name)
    for models in [ownModels, sharedModels] {
      try files.createDirectory(at: models, withIntermediateDirectories: true)
    }
    if !files.fileExists(atPath: folder.path), !files.fileExists(atPath: download.path) {
      // Apps with a FluidAudio from before 0.14 keep the model under this name.
      try? files.copyItem(at: sharedModels.appending(path: "\(Self.name)-coreml"), to: download)
    }
    if !AsrModels.modelsExist(at: download, version: .v2) {
      try await ModelHub.download(.parakeetV2, to: ownModels) { update in
        // FluidAudio counts a download as the first half of a load.
        if case .downloading = update.phase { progress(min(update.fractionCompleted * 2, 1)) }
      }
    }
    _ = try files.replaceItemAt(folder, withItemAt: download)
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
    // Measured in docs/decisions/0019-english-parakeet-in-the-shared-folder.md.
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
