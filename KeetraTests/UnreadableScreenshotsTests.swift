import AppKit
import Testing

@testable import Keetra

@MainActor
struct UnreadableScreenshotsTests {
  @Test func aFileIsCheckedAgainAfterItChanges() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    let file = folder.appending(path: "Screenshot.png")
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 200, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    let png = try #require(bitmap.representation(using: .png, properties: [:]))
    let screenshots = UnreadableScreenshots()

    await screenshots.check(file)
    #expect(screenshots.contains(file), "missing")

    try png.write(to: file)
    await screenshots.check(file)
    #expect(!screenshots.contains(file), "whole")

    // A PNG's header takes 33 bytes.
    for damaged in [Data(), Data("not a picture".utf8), png.prefix(60)] {
      try damaged.write(to: file)
      await screenshots.check(file)
      #expect(screenshots.contains(file), "\(damaged.count) bytes")
    }
  }
}
