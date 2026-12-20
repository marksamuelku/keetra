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

  @Test func aFileWhoseEntryCannotBeSavedIsNotKept() async throws {
    let model = try await modelWithOpenCapture()
    let folder = try #require(model.selectedCapture).folder
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data("one".utf8).write(to: file)
    let files = folder.appending(path: "files")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    }

    await model.addFiles([file])

    #expect(try FileManager.default.contentsOfDirectory(atPath: files.path).isEmpty)
    guard case .cannotAddFiles(let reasons) = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(reasons.count == 1 && reasons[0].contains(file.lastPathComponent))
  }

  @Test func theNoticeNamesAnAddedFolderWithAnUnreadableFile() async throws {
    let model = try await modelWithOpenCapture()
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let inner = folder.appending(path: "inner.txt")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    try Data("one".utf8).write(to: inner)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: inner.path)

    await model.addFiles([folder])

    guard case .cannotAddFiles(let reasons) = model.problem else {
      Issue.record("No problem is shown")
      return
    }
    #expect(reasons.count == 1 && reasons[0].hasPrefix("“\(folder.lastPathComponent)”"))
    #expect(model.selectedCapture?.entries.isEmpty == true)
  }

  @Test func anUnreadableListIsRememberedAfterTheNoticeIsDismissed() async throws {
    try FileManager.default.createDirectory(
      at: store.root.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: store.root)
    let model = CaptureModel(store: store)
    await model.load()
    #expect(model.problem == .cannotReadCaptures)

    model.dismissProblem()

    #expect(model.isListUnreadable)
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
