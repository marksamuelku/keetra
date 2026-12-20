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
    case cannotAddNote
    /// One message from the system per file. Each names its file.
    case cannotAddFiles([String])
    case cannotExport(String)
  }

  static let levelCount = 32

  private(set) var phase = Phase.loading
  private(set) var problem: Problem?
  private(set) var captures: [Capture] = []
  /// The newest level is last.
  private(set) var levels: [Float] = []
  var selection: Capture.ID?

  private var filesBeingAdded = 0
  private var current: (capture: Capture, recorder: MicrophoneRecorder)?
  private let store: CaptureStore
  private let logger = Logger(subsystem: "dev.marksamuelku.Keetra", category: "recording")

  init(store: CaptureStore) {
    self.store = store
  }

  var selectedCapture: Capture? { captures.first { $0.id == selection } }
  var recordingCapture: Capture? { current?.capture }
  /// The capture that notes and files go to: the recording, even while another one is open.
  var additionTarget: Capture? { recordingCapture ?? selectedCapture }
  var isCopyingFiles: Bool { filesBeingAdded > 0 }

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
      phase = .recording(since: startedAt)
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

  func dismissProblem() { problem = nil }

  /// Returns false when the note couldn't be saved, so the person's text isn't cleared.
  func addNote(_ text: String) -> Bool {
    guard let capture = additionTarget else { return false }
    problem = nil
    do {
      try add(Entry(time: timeOfNewEntry(in: capture), content: .note(text: text)), to: capture)
      return true
    } catch {
      logger.error("Couldn't add a note: \(error)")
      problem = .cannotAddNote
      return false
    }
  }

  func addFiles(_ files: [URL]) async {
    guard let capture = additionTarget else { return }
    problem = nil
    // Read before copying, which can take a while.
    let time = timeOfNewEntry(in: capture)
    filesBeingAdded += files.count
    defer { filesBeingAdded -= files.count }
    var failures: [String] = []
    for file in files {
      do {
        let content = try await store.copyFile(file, into: capture)
        do {
          try add(Entry(time: time, content: content), to: capture)
        } catch {
          logger.error("Couldn't add a copied file to the timeline: \(error)")
          store.removeCopy(content, from: capture)
          // The system's message names the timeline's file, not the one the person added.
          failures.append(
            "“\(file.lastPathComponent)” couldn't be added. \(error.localizedDescription)")
        }
      } catch {
        logger.error("Couldn't copy a file: \(error)")
        failures.append(error.localizedDescription)
      }
    }
    if !failures.isEmpty { problem = .cannotAddFiles(failures) }
  }

  func export(_ capture: Capture, to directory: URL) async -> Bool {
    problem = nil
    do {
      try await store.export(capture, to: directory)
      return true
    } catch {
      logger.error("Couldn't export a capture: \(error)")
      problem = .cannotExport(error.localizedDescription)
      return false
    }
  }

  private func timeOfNewEntry(in capture: Capture) -> TimeInterval {
    guard case .recording(let start) = phase else { return capture.endTime }
    // The clock can be set back while recording.
    return max(0, Date.now.timeIntervalSince(start))
  }

  private func add(_ entry: Entry, to capture: Capture) throws {
    let entries = try store.add(entry, to: capture)
    if capture.id == current?.capture.id {
      current?.capture.entries = entries
      // Shows the recording, so the person sees where the entry went.
      selection = nil
    } else if let index = captures.firstIndex(where: { $0.id == capture.id }) {
      captures[index].entries = entries
    }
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
