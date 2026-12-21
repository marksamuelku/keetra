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

  /// WCAG's contrast ratio.
  private func contrast(_ one: Color, _ other: Color, in name: NSAppearance.Name) throws -> Double {
    let appearance = try #require(NSAppearance(named: name))
    func luminance(_ color: Color) -> Double {
      var parts: [Double] = []
      appearance.performAsCurrentDrawingAppearance {
        let resolved = NSColor(color).usingColorSpace(.sRGB)!
        parts = [resolved.redComponent, resolved.greenComponent, resolved.blueComponent].map {
          $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
        }
      }
      return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
    let values = [luminance(one), luminance(other)].sorted()
    return (values[1] + 0.05) / (values[0] + 0.05)
  }
}
