import FluidAudio
import Foundation
import Observation
import os

/// Keeps the speech model in memory only while something uses it.
@MainActor
@Observable
final class SpeechModel {
  /// Callers catch this instead of reading `status`, which a retry can already have changed by then.
  struct LoadFailure: Error {}

  enum Status: Equatable {
    /// On disk, but not in memory.
    case unloaded
    case downloading(Double)
    /// macOS prepares the model after a download, which takes longer than a load.
    case preparing
    /// From disk into memory.
    case loading
    case ready
    case failed

    /// Whether a recording gets its text without a download or macOS's preparation first.
    var isUsable: Bool {
      switch self {
      case .unloaded, .loading, .ready: true
      case .downloading, .preparing, .failed: false
      }
    }
  }

  private(set) var status: Status

  private let recognizer: any SpeechRecognizer
  private let idleTime: Duration
  @ObservationIgnored private var users = 0
  @ObservationIgnored private var loading: Task<Void, any Error>?
  @ObservationIgnored private var unloading: Task<Void, Never>?
  private let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "speech")

  /// Without `isPrepared`, a model on disk isn't usable until its first load ends: another app can have
  /// put it there, or a quit can have cut macOS's preparation off. That load takes about 20 seconds.
  init(recognizer: any SpeechRecognizer, idleTime: Duration, isPrepared: Bool = true) {
    self.recognizer = recognizer
    self.idleTime = idleTime
    status =
      if !recognizer.isDownloaded { .downloading(0) } else { isPrepared ? .unloaded : .preparing }
  }

  /// Loads the model when it isn't in memory, and downloads it first when it isn't on disk.
  func use<Result: Sendable>(
    _ work: (any SpeechRecognizer) async throws -> Result
  ) async throws -> Result {
    users += 1
    defer {
      users -= 1
      if users == 0, status == .ready { unloadWhenIdle() }
    }
    unloading?.cancel()
    // An unload that has already started must end first, or it would drop the new model.
    await unloading?.value
    try await load()
    try Task.checkCancellation()
    return try await work(recognizer)
  }

  /// Reports the words of a recording while it grows, until the task is cancelled. When the model
  /// doesn't load, it waits for a retry that does, and then starts from the first word.
  func follow(
    _ audio: RecordedAudio, onUpdate: @escaping @MainActor ([WordTiming]) -> Void
  ) async throws {
    do {
      try await use { _ in }
    } catch is LoadFailure {
      while status != .ready { try await Task.sleep(for: .milliseconds(500)) }
    }
    try await use { try await $0.follow(audio, onUpdate: onUpdate) }
  }

  private func load() async throws {
    if status == .ready { return }
    if let loading { return try await loading.value }
    let task = Task {
      defer { loading = nil }
      do {
        try await loadShowingProgress()
        status = .ready
      } catch {
        logger.error("Couldn't load the speech model: \(error)")
        status = .failed
        throw LoadFailure()
      }
    }
    loading = task
    try await task.value
  }

  private func loadShowingProgress() async throws {
    if !recognizer.isDownloaded {
      status = .downloading(0)
    } else {
      // A retry shows that it runs, or the failure would only go away and come back.
      status = status.isUsable ? .loading : .preparing
    }
    let (progress, continuation) = AsyncStream<Double?>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    async let load: Void = {
      defer { continuation.finish() }
      try await recognizer.load { continuation.yield($0) }
    }()
    for await fraction in progress {
      if let fraction {
        status = .downloading(fraction)
      } else if status != .loading {
        status = .preparing
      }
    }
    try await load
  }

  private func unloadWhenIdle() {
    unloading = Task {
      guard (try? await Task.sleep(for: idleTime)) != nil else { return }
      status = .unloaded
      await recognizer.unload()
    }
  }
}
