import Foundation

/// The HUD's edge of the display and its place along it. Both fit any display, so it keeps them when
/// the display changes. Areas and frames are in AppKit's screen coordinates, whose origin is at the
/// bottom left.
struct HUDPosition: Codable, Equatable {
  enum Edge: String, Codable {
    case top, bottom, left, right

    var isVertical: Bool { self == .left || self == .right }
  }

  private(set) var edge = Edge.bottom
  /// The place of the HUD's middle, from 0 at the left or the bottom.
  private(set) var fraction = 0.5

  init() {}

  /// Where the HUD goes when the person lets go of it: to the edge nearest to the pointer.
  init(pointer: CGPoint, center: CGPoint, in area: CGRect) {
    let distances = [
      (Edge.bottom, pointer.y - area.minY), (.top, area.maxY - pointer.y),
      (.left, pointer.x - area.minX), (.right, area.maxX - pointer.x),
    ]
    edge = distances.min { $0.1 < $1.1 }!.0
    let place =
      edge.isVertical
      ? (center.y - area.minY) / area.height : (center.x - area.minX) / area.width
    fraction = min(max(place, 0), 1)
  }

  /// Against the edge, and never outside the area.
  func frame(for size: CGSize, in area: CGRect) -> CGRect {
    let middle = CGPoint(
      x: area.minX + area.width * fraction, y: area.minY + area.height * fraction)
    let origin =
      switch edge {
      case .bottom: CGPoint(x: middle.x - size.width / 2, y: area.minY)
      case .top: CGPoint(x: middle.x - size.width / 2, y: area.maxY - size.height)
      case .left: CGPoint(x: area.minX, y: middle.y - size.height / 2)
      case .right: CGPoint(x: area.maxX - size.width, y: middle.y - size.height / 2)
      }
    return Self.frame(at: origin, size, in: area)
  }

  /// Beside the HUD, on the side away from the edge.
  func frame(for size: CGSize, beside hud: CGRect, in area: CGRect) -> CGRect {
    let gap = 8.0
    let origin =
      switch edge {
      case .bottom: CGPoint(x: hud.midX - size.width / 2, y: hud.maxY + gap)
      case .top: CGPoint(x: hud.midX - size.width / 2, y: hud.minY - gap - size.height)
      case .left: CGPoint(x: hud.maxX + gap, y: hud.midY - size.height / 2)
      case .right: CGPoint(x: hud.minX - gap - size.width, y: hud.midY - size.height / 2)
      }
    return Self.frame(at: origin, size, in: area)
  }

  private static func frame(at origin: CGPoint, _ size: CGSize, in area: CGRect) -> CGRect {
    CGRect(
      x: max(area.minX, min(origin.x, area.maxX - size.width)).rounded(),
      y: max(area.minY, min(origin.y, area.maxY - size.height)).rounded(),
      width: size.width, height: size.height)
  }
}
