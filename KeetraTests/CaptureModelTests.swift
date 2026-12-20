import Foundation
import Testing

@testable import Keetra

@MainActor
struct CaptureModelTests {
  private let store = CaptureStore(
    root: .temporaryDirectory.appending(path: "\(UUID().uuidString)/Captures"))

  @Test func aFileThatCannotBeCopiedDoesNotStopTheOthers() async throws {
    let model = try await modelWithOpenCapture()
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)

    await model.addFiles([URL(filePath: "/missing.txt"), file])

    #expect(
      model.selectedCapture?.entries.map(\.content) == [
        .file(path: "files/\(file.lastPathComponent)", size: 3)
      ])
    guard case .cannotAddFiles(let reasons) = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(reasons.count == 1 && reasons[0].contains("missing.txt"))
  }

  @Test func aNoteThatCannotBeSavedIsReported() async throws {
    let model = try await modelWithOpenCapture()
    #expect(model.addNote("a"))
    try FileManager.default.removeItem(at: store.root)

    #expect(!model.addNote("b"))
    #expect(model.problem == .cannotAddNote)
    #expect(model.selectedCapture?.entries.count == 1)
  }

  private func modelWithOpenCapture() async throws -> CaptureModel {
    let capture = try store.create(startedAt: .now)
    let model = CaptureModel(store: store)
    await model.load()
    model.selection = capture.id
    return model
  }
}
