import AVFoundation
import Observation
import os

@MainActor
@Observable
final class CaptureModel {
  enum Phase: Equatable {
    /// Finishing interrupted captures and reading the folders. Recording waits, so that recovery
    /// never sees a capture from this launch.
    case loading
    case idle
    case starting
    case recording(since: Date)
    case saving
  }

  enum Problem: Equatable {
    case microphoneRefused
    case noMicrophone
    case cannotStart
    case nothingRecorded
    case recordingInterrupted
    case cannotSave
    case cannotRecover
    case unreadableRecording
    case cannotReadCaptures
  }

  static let levelCount = 32

  private(set) var phase = Phase.loading
  private(set) var problem: Problem?
  private(set) var captures: [Capture] = []
  /// The newest level is last.
  private(set) var levels: [Float] = []
  var selection: Capture.ID?

  @ObservationIgnored private var current: (capture: Capture, recorder: MicrophoneRecorder)?
  private let store: CaptureStore
  private let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "recording")

  init(store: CaptureStore) {
    self.store = store
  }

  var selectedCapture: Capture? { captures.first { $0.id == selection } }

  var isRecording: Bool {
    if case .recording = phase { true } else { false }
  }

  func load() async {
    do {
      let failures = try await store.recoverInterrupted()
      if !failures.isEmpty {
        let allUnreadable = failures.allSatisfy { $0 is CaptureStore.UnreadableRecording }
        problem = allUnreadable ? .unreadableRecording : .cannotRecover
      }
    } catch {
      logger.error("Couldn't look for interrupted captures: \(error)")
    }
    await reload()
    phase = .idle
  }

  func record() async {
    guard phase == .idle else { return }
    phase = .starting
    problem = nil
    guard await AVCaptureDevice.requestAccess(for: .audio) else {
      problem = .microphoneRefused
      phase = .idle
      return
    }
    do {
      let startedAt = Date.now
      let capture = try store.create(startedAt: startedAt)
      do {
        current = (capture, try MicrophoneRecorder(file: capture.workingAudio))
      } catch {
        // Nothing was recorded, so the folder holds no audio to keep.
        try FileManager.default.removeItem(at: capture.folder)
        throw error
      }
      levels = []
      selection = nil
      // The microphone can take seconds to start, and the clock has to match the saved audio.
      phase = .recording(since: .now)
    } catch {
      logger.error("Couldn't start recording: \(error)")
      problem = error is MicrophoneRecorder.NoMicrophone ? .noMicrophone : .cannotStart
      phase = .idle
      return
    }
    await followLevels()
  }

  func stop() async {
    guard let (capture, recorder) = current else { return }
    current = nil
    phase = .saving
    recorder.stop()
    do {
      if try await !store.finish(capture) { problem = .nothingRecorded }
    } catch {
      logger.error("Couldn't save a capture: \(error)")
      problem = error is CaptureStore.UnreadableRecording ? .unreadableRecording : .cannotSave
    }
    await reload()
    selection = capture.id
    phase = .idle
  }

  private func followLevels() async {
    guard let recorder = current?.recorder else { return }
    do {
      for try await level in recorder.levels {
        levels = (levels + [level]).suffix(Self.levelCount)
      }
    } catch {
      logger.error("Recording was interrupted: \(error)")
      problem = .recordingInterrupted
      await stop()
    }
  }

  private func reload() async {
    do {
      captures = try await store.captures()
    } catch {
      logger.error("Couldn't read the captures folder: \(error)")
      problem = .cannotReadCaptures
    }
  }
}
