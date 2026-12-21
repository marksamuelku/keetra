import CoreGraphics
import Testing

@testable import Keetra

@MainActor
struct ScreenshotViewerTests {
  @Test(arguments: [
    // Past the edges.
    (
      CGSize(width: 900, height: -900), CGSize(width: 1500, height: 900),
      CGSize(width: 250, height: -100)
    ),
    // Within them.
    (
      CGSize(width: -40, height: 30), CGSize(width: 1500, height: 900),
      CGSize(width: -40, height: 30)
    ),
    // The height fits, so only the width moves.
    (
      CGSize(width: 100, height: 100), CGSize(width: 1500, height: 300),
      CGSize(width: 100, height: 0)
    ),
  ])
  func panStopsAtThePicturesEdges(pan: CGSize, picture: CGSize, expected: CGSize) {
    let area = CGSize(width: 1000, height: 700)
    #expect(ScreenshotViewer.clampedPan(pan, picture: picture, area: area) == expected)
  }
}
