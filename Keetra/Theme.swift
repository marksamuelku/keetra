import AppKit
import SwiftUI

/// The colour tokens in `DESIGN.md`, under the same names. `accent` is its `primary`, which SwiftUI
/// already uses for text.
extension Color {
  static let accent = token(light: 0x2F6B4F, dark: 0x58A680)
  static let onAccent = token(light: 0xFFFFFF, dark: 0x12231A)
  static let accentContainer = token(light: 0xE2EFE7, dark: 0x21382C)
  static let onAccentContainer = token(light: 0x1E4A35, dark: 0xC5E8D5)
  static let surface = token(light: 0xF6F1E8, dark: 0x1E1C19)
  static let surfaceCard = token(light: 0xFFFDF9, dark: 0x26231F)
  static let surfaceSidebar = token(light: 0xEFE8DB, dark: 0x181613)
  static let onSurface = token(light: 0x23201B, dark: 0xF2EDE4)
  static let onSurfaceMuted = token(light: 0x6E675C, dark: 0xA8A093)
  static let outline = token(light: 0xE3DACB, dark: 0x3A352E)
  static let outlineStrong = token(light: 0xCFC4B2, dark: 0x4E473E)
  static let pending = token(light: 0xC9912B, dark: 0xC9912B)
  static let pendingContainer = token(light: 0xFAF1DE, dark: 0xFAF1DE)
  static let onPendingContainer = token(light: 0x78520E, dark: 0x78520E)
  static let recording = token(light: 0xD9623B, dark: 0xD9623B)

  private static func token(light: Int, dark: Int) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
          blue: Double(hex & 0xFF) / 255, alpha: 1)
      })
  }
}

/// The type tokens in `DESIGN.md`.
extension Font {
  static let headlineLarge = Font.custom("Fraunces-SemiBold", fixedSize: 22)
  static let headlineMedium = Font.custom("Fraunces-SemiBold", fixedSize: 17)
  static let titleText = Font.system(size: 14, weight: .semibold)
  static let bodyText = Font.system(size: 14)
  static let bodySmall = Font.system(size: 13)
  static let labelText = Font.system(size: 12, weight: .medium)
  static let mono = Font.system(size: 12, design: .monospaced)

  static func registerFraunces() {
    guard let url = Bundle.main.url(forResource: "Fraunces", withExtension: "ttf") else {
      preconditionFailure("Fraunces.ttf is missing from the app bundle")
    }
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
  }
}

struct CapsuleButtonStyle: ButtonStyle {
  enum Kind { case primary, record }

  let kind: Kind

  func makeBody(configuration: Configuration) -> some View {
    CapsuleButton(kind: kind, configuration: configuration)
  }

  private struct CapsuleButton: View {
    let kind: Kind
    let configuration: Configuration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
      configuration.label
        .font(.titleText)
        .foregroundStyle(kind == .primary ? Color.onAccent : Color.onSurface)
        .padding(.horizontal, kind == .primary ? 12 : 16)
        .padding(.vertical, kind == .primary ? 6 : 8)
        .background(kind == .primary ? Color.accent : Color.surfaceCard, in: .capsule)
        .overlay {
          Capsule().fill(
            Color.onSurface.opacity(configuration.isPressed ? 0.12 : isHovered ? 0.06 : 0))
        }
        .overlay {
          if kind == .record { Capsule().strokeBorder(Color.outlineStrong) }
        }
        .opacity(isEnabled ? 1 : 0.5)
        .contentShape([.interaction, .focusEffect], .capsule)
        .onHover { isHovered = $0 && isEnabled }
    }
  }
}
