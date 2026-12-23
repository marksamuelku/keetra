import AppKit
import SwiftUI
import Testing

@testable import Keetra

@MainActor
struct ThemeTests {
  /// By name, because SwiftUI shows the system font without a word when a face is missing.
  @Test(arguments: [
    ("Geist-Regular", 400), ("Geist-Medium", 500), ("Geist-SemiBold", 600),
    ("GeistMono-Regular", 400),
  ])
  func theBundledFaceIsUsed(name: String, weight: UInt16) throws {
    let font = try #require(NSFont(name: name, size: 15))
    #expect(font.fontName == name)
    let file = try #require(CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL)
    #expect(file.path.hasPrefix(Bundle.main.bundlePath))
    // The weight in the face's own OS/2 table.
    let table = try #require(CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), [])) as Data
    #expect(UInt16(table[4]) << 8 | UInt16(table[5]) == weight)
    #expect(Font.geistFaces.contains(name))
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func textCanBeReadOnEverySurfaceItIsOn(appearance: NSAppearance.Name) throws {
    let surfaces = [
      Color.surface, .surfaceCard, .surfaceSidebar, .surfaceNote, .accentContainer,
    ]
    let pairs =
      surfaces.flatMap { [(Color.onSurface, $0), (.onSurfaceMuted, $0), (.accent, $0)] } + [
        (.onAccent, .accent), (.onAccentContainer, .accentContainer),
        (.onPendingContainer, .pendingContainer),
      ]
    for (text, surface) in pairs {
      #expect(try contrast(text, surface, in: appearance) >= 4.5)
    }
    let shapes =
      surfaces.map { (Color.recording, $0) } + [
        (.pending, .pendingContainer), (.outlineStrong, .surface), (.outlineStrong, .surfaceCard),
      ]
    for (shape, surface) in shapes {
      #expect(try contrast(shape, surface, in: appearance) >= 3)
    }
  }

  /// Every text on a row, a button or a file chip, with the fill under it.
  @Test(
    arguments: [NSAppearance.Name.aqua, .darkAqua], [TintOpacity.hovered, TintOpacity.pressed])
  func textCanBeReadUnderThePointer(appearance: NSAppearance.Name, tint: Double) throws {
    let pairs =
      [Color.surface, .surfaceCard, .surfaceSidebar].flatMap {
        [(Color.onSurface, $0, Color.onSurface), (.onSurfaceMuted, $0, .onSurface)]
      } + [(.onAccent, .accent, .onAccent)]
    for (text, fill, tintColor) in pairs {
      #expect(try contrast(text, fill, tint: (tintColor, tint), in: appearance) >= 4.5)
    }
    // The star and the live dot of a row, and the symbol of a file chip.
    for (shape, fill) in [
      (Color.accent, Color.surfaceSidebar), (.recording, .surfaceSidebar), (.accent, .surface),
    ] {
      #expect(try contrast(shape, fill, tint: (.onSurface, tint), in: appearance) >= 3)
    }
  }

  /// WCAG's contrast ratio, with the tint over the second colour.
  private func contrast(
    _ one: Color, _ other: Color, tint: (color: Color, opacity: Double) = (.clear, 0),
    in name: NSAppearance.Name
  ) throws -> Double {
    let appearance = try #require(NSAppearance(named: name))
    func components(_ color: Color) -> [Double] {
      var parts: [Double] = []
      appearance.performAsCurrentDrawingAppearance {
        let resolved = NSColor(color).usingColorSpace(.sRGB)!
        parts = [resolved.redComponent, resolved.greenComponent, resolved.blueComponent]
      }
      return parts
    }
    func luminance(_ components: [Double]) -> Double {
      let parts = components.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
      return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
    let tinted = zip(components(other), components(tint.color)).map {
      $0 + ($1 - $0) * tint.opacity
    }
    let values = [luminance(components(one)), luminance(tinted)].sorted()
    return (values[1] + 0.05) / (values[0] + 0.05)
  }
}
