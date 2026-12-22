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

  @Test func dropsACopyOfTheOlderModelThatDoesNotLoad() async throws {
    let older = try makeModel(named: "parakeet-tdt-0.6b-v2-coreml")
    let before = try files(in: older)
    let parakeet = Parakeet(sharedModels: shared, ownModels: own)
    #expect(!parakeet.isDownloaded)

    await confirmation("a complete copy is read before the download") { isRead in
      await #expect(throws: URLError.self) { try await parakeet.load { if $0 == nil { isRead() } } }
    }

    #expect(!parakeet.isDownloaded)
    #expect(try files(in: older) == before)
    // Nothing that doesn't load gets the name that other apps look for.
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: shared.path) == [older.lastPathComponent])
  }

  @Test func copiesTheFilesBehindLinks() async throws {
    let target = try makeModel(named: "another-app")
    // Without its vocabulary the copy isn't read, so it stays for the download to complete.
    try FileManager.default.removeItem(at: target.appending(path: "parakeet_vocab.json"))
    let links = shared.appending(path: "links")
    try FileManager.default.createDirectory(at: links, withIntermediateDirectories: true)
    for bundle in try FileManager.default.contentsOfDirectory(atPath: target.path) {
      try FileManager.default.createSymbolicLink(
        atPath: links.appending(path: bundle).path, withDestinationPath: "../another-app/\(bundle)")
    }
    try FileManager.default.createSymbolicLink(
      atPath: shared.appending(path: "parakeet-tdt-0.6b-v2-coreml").path,
      withDestinationPath: "links")
    // An incomplete model under the current name doesn't hide the older one.
    try FileManager.default.createDirectory(
      at: shared.appending(path: "parakeet-tdt-0.6b-v2"), withIntermediateDirectories: true)

    await #expect(throws: URLError.self) {
      try await Parakeet(sharedModels: shared, ownModels: own).load { _ in }
    }

    let copy = own.appending(path: "parakeet-tdt-0.6b-v2")
    #expect(try copy.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false)
    #expect(try files(in: copy) == files(in: target))
  }

  @Test func usesAModelThatCouldNotBeMovedToTheSharedFolder() throws {
    _ = try makeModel(named: "parakeet-tdt-0.6b-v2")
    #expect(Parakeet(sharedModels: own, ownModels: shared).isDownloaded)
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
