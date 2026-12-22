import AVFoundation
import FluidAudio

// One mode per process, because peak memory is a figure for the whole life of a process.

func wordErrorRate(_ text: String, against script: String) -> Double {
  func words(_ string: String) -> [String] {
    string.lowercased().replacing("’", with: "'")
      .split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
  }
  let expected = words(script)
  var row = Array(0...expected.count)
  for (i, word) in words(text).enumerated() {
    var diagonal = row[0]
    row[0] = i + 1
    for j in expected.indices {
      let substitution = diagonal + (expected[j] == word ? 0 : 1)
      diagonal = row[j + 1]
      row[j + 1] = min(substitution, row[j] + 1, diagonal + 1)
    }
  }
  return Double(row[expected.count]) / Double(expected.count)
}

struct Memory {
  let now: Double
  let peak: Double

  /// Megabytes charged to this process, including what Core ML holds on the Neural Engine.
  init() {
    var info = rusage_info_v6()
    let status = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
      }
    }
    precondition(status == 0, "proc_pid_rusage failed")
    now = Double(info.ri_phys_footprint + info.ri_neural_footprint) / 1e6
    peak = Double(info.ri_lifetime_max_phys_footprint + info.ri_lifetime_max_neural_footprint) / 1e6
  }
}

func seconds(_ body: () async throws -> Void) async rethrows -> Double {
  let start = ContinuousClock.now
  try await body()
  return (ContinuousClock.now - start) / .seconds(1)
}

func report(_ label: String, _ value: Double, _ unit: String) {
  print(
    "  \(label.padding(toLength: 34, withPad: " ", startingAt: 0))\(String(format: "%.2f", value)) \(unit)"
  )
}

func makeBuffer(_ samples: ArraySlice<Float>) -> sending AVAudioPCMBuffer {
  let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
  buffer.frameLength = buffer.frameCapacity
  for (i, sample) in samples.enumerated() { buffer.floatChannelData![0][i] = sample }
  return buffer
}

func runWhole(models directory: URL, samples: [Float], script: String) async throws {
  var models: AsrModels?
  let load = try await seconds { models = try await AsrModels.load(from: directory, version: .v2) }
  let manager = AsrManager(models: models)
  var state = TdtDecoderState.make()
  var text = ""
  let pass = try await seconds {
    text = try await manager.transcribe(samples, decoderState: &state).text
  }
  print("Whole recording")
  report("model load from disk", load, "s")
  report("time to transcribe", pass, "s")
  report("word error rate", wordErrorRate(text, against: script) * 100, "%")
  report("peak memory", Memory().peak, "MB")
  print("  text: \(text)")
}

func runLive(
  models directory: URL, samples: [Float], script: String, chunk: Double, left: Double,
  right: Double
) async throws {
  let manager = SlidingWindowAsrManager(
    config: SlidingWindowAsrConfig(
      chunkSeconds: chunk, leftContextSeconds: left, rightContextSeconds: right))
  try await manager.loadModels(AsrModels.load(from: directory, version: .v2))
  // Unlike transcriptionUpdates, this stream fails when a window fails, instead of only logging it.
  let updates = await manager.tokenUpdates
  try await manager.startStreaming()

  let start = Date()
  let delays = Task {
    var delays: [Double] = []
    var counted = -1.0
    for try await update in updates {
      let shown = Date().timeIntervalSince(start)
      // From the start of each word piece: FluidAudio ends a piece where the next one starts, pauses
      // included, so its end time would make the delay read short. A window can replace the last
      // pieces with more or fewer, so tell new ones by their time, not their position.
      let new = update.tokens.filter { $0.startTime > counted }
      delays += new.map { shown - $0.startTime }
      counted = new.last?.startTime ?? counted
    }
    return delays.sorted()
  }

  for offset in stride(from: 0, to: samples.count, by: 1_600) {
    let piece = samples[offset..<min(offset + 1_600, samples.count)]
    // A microphone delivers a buffer once its last sample has been spoken.
    let spoken = start.addingTimeInterval(Double(offset + piece.count) / 16_000)
    try await Task.sleep(for: .seconds(max(0, spoken.timeIntervalSinceNow)))
    await manager.streamAudio(makeBuffer(piece))
  }
  _ = try await manager.finish()
  let text = await [manager.confirmedTranscript, manager.volatileTranscript].joined(separator: " ")
  let peak = Memory().peak
  await manager.cleanup()
  let sorted: [Double]
  do {
    sorted = try await delays.value
  } catch {
    print("A window failed, so its words would count as lost: \(error)")
    exit(1)
  }
  guard !sorted.isEmpty else {
    print("No words recognised in this audio")
    exit(1)
  }

  print("Live, \(chunk) s chunks (\(left) s before, \(right) s after)")
  report("delay, median", sorted[sorted.count / 2], "s")
  report("delay, 95th percentile", sorted[sorted.count * 95 / 100], "s")
  report("word error rate", wordErrorRate(text, against: script) * 100, "%")
  report("peak memory", peak, "MB")
  print("  text: \(text)")
}

func runUnload(models directory: URL, samples: [Float]) async throws {
  print("Unload")
  let before = Memory().now
  report("memory before loading", before, "MB")
  // Memory right after an unload rises over the first rounds and falls by the twelfth, so fewer
  // rounds can't tell that from a leak.
  for round in 1...12 {
    let manager = AsrManager(models: try await AsrModels.load(from: directory, version: .v2))
    var state = TdtDecoderState.make()
    _ = try await manager.transcribe(samples, decoderState: &state)
    report("round \(round), loaded", Memory().now, "MB")
    await manager.cleanup()

    // The Neural Engine lets go of the model shortly after cleanup() has returned.
    let start = ContinuousClock.now
    while Memory().now > before + 100 {
      guard ContinuousClock.now - start < .seconds(10) else {
        report("round \(round), NOT given back", Memory().now, "MB")
        exit(1)
      }
      try await Task.sleep(for: .milliseconds(10))
    }
    report("round \(round), unloaded", Memory().now, "MB")
    report("round \(round), time to give it back", (ContinuousClock.now - start) / .seconds(1), "s")
  }
}

let arguments = CommandLine.arguments
let directory = URL(fileURLWithPath: arguments[2])
precondition(wordErrorRate("One, too three four", against: "one two three") == 2.0 / 3.0)

if arguments[1] == "download" {
  let time = try await seconds { _ = try await AsrModels.download(to: directory, version: .v2) }
  print("Download")
  report("time", time, "s")
} else {
  let samples = try AudioConverter().resampleAudioFile(URL(fileURLWithPath: arguments[3]))
  let script = try String(contentsOfFile: arguments[4], encoding: .utf8)
  switch arguments[1] {
  case "whole": try await runWhole(models: directory, samples: samples, script: script)
  case "unload": try await runUnload(models: directory, samples: samples)
  default:
    try await runLive(
      models: directory, samples: samples, script: script,
      chunk: Double(arguments[5])!, left: Double(arguments[6])!, right: Double(arguments[7])!)
  }
}
