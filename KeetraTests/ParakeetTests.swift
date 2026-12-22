import FluidAudio
import Foundation
import Testing

@testable import Keetra

struct ParakeetTests {
  private let shared = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/FluidAudio")
  private let own = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/Keetra")

  init() {
    // Every download fails at once, and none reaches the network.
    ModelRegistry.baseURL = "none://"
  }

  @Test func aFailedDownloadLeavesAModelThatDoesNotLoadAlone() async throws {
    let model = try makeModel(named: "parakeet-tdt-0.6b-v2")
    let before = try files(in: model)
    let parakeet = Parakeet(sharedModels: shared, ownModels: own)
    #expect(parakeet.isDownloaded)

    await #expect(throws: URLError.self) { try await parakeet.load { _ in } }

    #expect(try files(in: model) == before)
  }

  @Test func usesACopyUnderTheOlderNameWithoutADownload() async throws {
    let older = try makeModel(named: "parakeet-tdt-0.6b-v2-coreml")
    let before = try files(in: older)
    let parakeet = Parakeet(sharedModels: shared, ownModels: own)
    #expect(!parakeet.isDownloaded)

    // Not a URLError: it gets as far as reading the model, which is only a stand-in.
    await #expect(throws: AsrModelsError.self) { try await parakeet.load { _ in } }

    #expect(parakeet.isDownloaded)
    #expect(try files(in: older) == before)
  }

  /// Has every file FluidAudio looks for, but its vocabulary is too short to load.
  private func makeModel(named name: String) throws -> URL {
    let model = shared.appending(path: name)
    for bundle in ["Preprocessor", "Encoder", "Decoder", "JointDecision"] {
      let folder = model.appending(path: "\(bundle).mlmodelc")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try Data("a".utf8).write(to: folder.appending(path: "coremldata.bin"))
      try Data("{}".utf8).write(to: folder.appending(path: "model.mil"))
    }
    try Data("{}".utf8).write(to: model.appending(path: "parakeet_vocab.json"))
    return model
  }

  private func files(in folder: URL) throws -> [String] {
    try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()
  }
}
