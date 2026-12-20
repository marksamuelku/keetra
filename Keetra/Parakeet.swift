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
  /// Returns no words for audio without speech.
  func transcribe(_ audio: URL) async throws -> [WordTiming]
  /// Follows a recording from its start while it grows, until the task is cancelled. Each update holds
  /// all words so far, because a later one can correct an earlier one.
  func follow(
    _ recording: URL, onUpdate: @escaping @MainActor ([WordTiming]) -> Void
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

  func transcribe(_ audio: URL) async throws -> [WordTiming] {
    guard let manager = loaded?.manager else { throw ASRError.notInitialized }
    let file = try AVAudioFile(forReading: audio)
    // FluidAudio throws for a recording this short, and no word fits in it.
    guard
      Double(file.length) / file.processingFormat.sampleRate
        > ASRConstants.minimumAudioDurationSeconds
    else { return [] }
    var state = TdtDecoderState.make()
    let result = try await manager.transcribe(audio, decoderState: &state)
    return buildWordTimings(from: result.tokenTimings ?? [])
  }

  func follow(
    _ recording: URL, onUpdate: @escaping @MainActor ([WordTiming]) -> Void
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
        group.addTask { try await Self.feed(recording, to: live) }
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

  /// Reads the file instead of taking the microphone's buffers, so speech from before the model was
  /// loaded isn't lost. Once the model is ready, all of that speech waits in memory until it is
  /// transcribed, about 230 MB for an hour; feed it at the model's pace if that matters.
  private static func feed(_ recording: URL, to live: SlidingWindowAsrManager) async throws {
    var source: RecordingReader?
    var position: AVAudioFramePosition = 0
    while true {
      // Opened again each time, because an open file doesn't see what is written after it. It can't
      // be opened until the first sound is on disk.
      if let file = try? AVAudioFile(forReading: recording), file.length > position {
        file.framePosition = position
        let reader = try source ?? RecordingReader(format: file.processingFormat)
        source = reader
        while let buffer = try reader.next(from: file) { await live.streamAudio(buffer) }
        position = file.framePosition
      }
      try await Task.sleep(for: .milliseconds(250))
    }
  }
}

/// Converts a growing file to the 16 kHz that the model takes. One converter serves the whole
/// recording, because a new one for each piece would click where the pieces meet.
struct RecordingReader {
  private let converter: AVAudioConverter

  init(format: AVAudioFormat) throws {
    guard let output = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
      let converter = AVAudioConverter(from: format, to: output)
    else { throw CocoaError(.fileReadUnknown) }
    self.converter = converter
  }

  /// Returns up to a second of audio, or nil when the file has no more for now.
  func next(from file: AVAudioFile) throws -> sending AVAudioPCMBuffer? {
    guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 16_000)
    else { throw CocoaError(.fileReadUnknown) }
    // Read here because the converter deadlocks when its properties are read inside the block.
    let inputFormat = converter.inputFormat
    var readError: (any Error)?
    var conversionError: NSError?
    converter.convert(to: output, error: &conversionError) { _, status in
      status.pointee = .noDataNow
      guard file.framePosition < file.length,
        let input = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: 4096)
      else { return nil }
      do {
        try file.read(into: input)
      } catch {
        readError = error
        return nil
      }
      status.pointee = .haveData
      return input
    }
    if let error = readError ?? conversionError { throw error }
    return output.frameLength > 0 ? output : nil
  }
}
