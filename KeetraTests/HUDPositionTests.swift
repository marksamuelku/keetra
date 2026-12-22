import Foundation
import Testing

@testable import Keetra

struct HUDPositionTests {
  /// With a menu bar above, a Dock below and another display to its right.
  private let area = CGRect(x: -1000, y: 80, width: 1000, height: 800)

  @Test func itStartsAtTheBottomCentre() {
    #expect(
      HUDPosition().frame(for: CGSize(width: 60, height: 20), in: area)
        == CGRect(x: -530, y: 80, width: 60, height: 20))
  }

  @Test(arguments: [
    (CGPoint(x: -990, y: 480), HUDPosition.Edge.left, CGPoint(x: -1000, y: 450)),
    (CGPoint(x: -10, y: 480), .right, CGPoint(x: -20, y: 450)),
    (CGPoint(x: -500, y: 870), .top, CGPoint(x: -510, y: 820)),
    // Over the Dock.
    (CGPoint(x: -990, y: 5), .bottom, CGPoint(x: -1000, y: 80)),
  ])
  func itGoesToTheNearestEdgeAndStaysInside(
    pointer: CGPoint, edge: HUDPosition.Edge, origin: CGPoint
  ) {
    let position = HUDPosition(pointer: pointer, center: pointer, in: area)

    #expect(position.edge == edge)
    #expect(position.frame(for: CGSize(width: 20, height: 60), in: area).origin == origin)
  }

  @Test func itKeepsItsPlaceAlongTheEdgeOnAnotherDisplay() {
    let position = HUDPosition(
      pointer: CGPoint(x: -5, y: 280), center: CGPoint(x: -10, y: 280), in: area)

    let frame = position.frame(
      for: CGSize(width: 20, height: 60), in: CGRect(x: 0, y: 0, width: 2000, height: 1600))

    #expect(frame.midY == 400 && frame.maxX == 2000)
  }

  @Test(arguments: [
    (CGPoint(x: -500, y: 80), CGPoint(x: -600, y: 128)),
    (CGPoint(x: -500, y: 880), CGPoint(x: -600, y: 782)),
    (CGPoint(x: -1000, y: 480), CGPoint(x: -952, y: 455)),
    (CGPoint(x: 0, y: 480), CGPoint(x: -248, y: 455)),
    // In a corner, only the text moves along to stay on the display.
    (CGPoint(x: -970, y: 80), CGPoint(x: -1000, y: 128)),
  ])
  func theTextIsOnTheSideAwayFromTheEdge(place: CGPoint, origin: CGPoint) {
    let position = HUDPosition(pointer: place, center: place, in: area)
    let hud = position.frame(for: CGSize(width: 40, height: 40), in: area)

    let text = position.frame(for: CGSize(width: 200, height: 50), beside: hud, in: area)

    #expect(text.origin == origin)
  }

  @Test(arguments: [("Fix a label", "Fix a label"), ("Look at the label", "…the label")])
  func theHUDShowsTheLastWords(text: String, end: String) {
    #expect(text.ending(maxLength: 11) == end)
  }
}
