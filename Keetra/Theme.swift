import AppKit
import SwiftUI

/// The colour tokens in `DESIGN.md`, under the same names. `accent` is its `primary`, which SwiftUI
/// already uses for text.
extension Color {
  static let accent = token(light: 0x00685F, dark: 0x68DCC6)
  static let onAccent = token(light: 0xFFFFFF, dark: 0x141416)
  static let accentContainer = token(light: 0xCFE9E3, dark: 0x1E4442)
  static let onAccentContainer = token(light: 0x00685F, dark: 0x68DCC6)
  static let surface = token(light: 0xF3F8F7, dark: 0x27272A)
  static let surfaceCard = token(light: 0xFCFEFD, dark: 0x1C1C1E)
  static let surfaceSidebar = token(light: 0xECF4F2, dark: 0x141416)
  static let surfaceNote = token(light: 0xE6F5F1, dark: 0x203433)
  static let onSurface = token(light: 0x162B2A, dark: 0xF4F4F5)
  static let onSurfaceMuted = token(light: 0x485F5E, dark: 0xB8B8BF)
  /// With Increase Contrast on, it is as strong as `outlineStrong`.
  static let outline = token(
    light: 0xD3E2DF, dark: 0x363639, lightIncreased: 0x708884, darkIncreased: 0x77777F)
  static let outlineStrong = token(light: 0x708884, dark: 0x77777F)
  static let pending = token(light: 0x5259AE, dark: 0xB7B4FF)
  static let pendingContainer = token(light: 0xEEF0FF, dark: 0x2B2944)
  static let onPendingContainer = token(light: 0x353D85, dark: 0xE0DFFF)
  static let recording = token(light: 0xC12159, dark: 0xFF749F)

  private static func token(
    light: Int, dark: Int, lightIncreased: Int? = nil, darkIncreased: Int? = nil
  ) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let match = appearance.bestMatch(from: [
          .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
        ])
        let hex =
          switch match {
          case .darkAqua: dark
          case .accessibilityHighContrastAqua: lightIncreased ?? light
          case .accessibilityHighContrastDarkAqua: darkIncreased ?? dark
          default: light
          }
        return NSColor(
          srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
          blue: Double(hex & 0xFF) / 255, alpha: 1)
      })
  }
}

/// The type tokens in `DESIGN.md`.
extension Font {
  static let headlineLarge = Font.custom("Geist-SemiBold", fixedSize: 25)
  static let wordmark = Font.custom("Geist-SemiBold", fixedSize: 22)
  static let titleText = Font.custom("Geist-SemiBold", fixedSize: 14)
  static let bodyText = Font.custom("Geist-Regular", fixedSize: 15)
  static let bodySmall = Font.custom("Geist-Regular", fixedSize: 13)
  static let actionText = Font.custom("Geist-Medium", fixedSize: 13)
  static let labelText = Font.custom("Geist-Medium", fixedSize: 12)
  static let mono = Font.custom("GeistMono-Regular", fixedSize: 12)
  /// For the timer in the vertical HUD.
  static let monoSmall = Font.custom("GeistMono-Regular", fixedSize: 11)
  static let timer = Font.custom("GeistMono-Regular", fixedSize: 13)
  /// Geist has no glyphs for ⌃, ⌥ and ⌘.
  static let keys = Font.system(size: 12, design: .monospaced)
  static let keysLarge = Font.system(size: 25, weight: .semibold, design: .monospaced)

  /// The PostScript names, which are also the names of the bundled files.
  static let geistFaces = [
    "Geist-Regular", "Geist-Medium", "Geist-SemiBold", "GeistMono-Regular",
  ]

  static func registerGeist() {
    for face in geistFaces {
      guard let url = Bundle.main.url(forResource: face, withExtension: "ttf") else {
        preconditionFailure("\(face).ttf is missing from the app bundle")
      }
      CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
  }
}

/// The corner radii in `DESIGN.md`.
enum Radius {
  static let small: CGFloat = 4
  static let medium: CGFloat = 8
  static let control: CGFloat = 10
  static let large: CGFloat = 14
  /// Half of any control's height at most, so its ends are round.
  static let full: CGFloat = 9999
}

/// The space that brings Geist's lines to the 22 pt of `body` in `DESIGN.md`.
let bodyLineSpacing: CGFloat = 2.5

extension Animation {
  /// For what changes in answer to the pointer, or once an action has worked.
  static let feedback = Animation.easeOut(duration: 0.12)
}

/// The hover and pressed states in `DESIGN.md`. It goes between a fill and the text on it.
struct PointerTint<Outline: Shape>: View {
  let shape: Outline
  /// The colour of the text, so every fill changes about as much.
  var color = Color.onSurface
  let isHovered: Bool
  let isPressed: Bool

  var body: some View {
    let opacity = isPressed ? TintOpacity.pressed : isHovered ? TintOpacity.hovered : 0
    shape.fill(color)
      .opacity(opacity)
      // A press shows at once.
      .animation(isPressed ? nil : .feedback, value: opacity)
  }
}

enum TintOpacity {
  static let hovered = 0.08
  /// Any stronger, muted text on a pressed row has less than 4.5:1.
  static let pressed = 0.15
}

struct ControlButtonStyle: ButtonStyle {
  enum Kind {
    case primary, secondary
    /// Without a fill or a border, for actions in a row.
    case toolbar
    /// A capsule on the recording bar.
    case inset
    case hotkeyRecorder

    fileprivate var foreground: Color {
      switch self {
      case .primary: .onAccent
      case .secondary, .toolbar, .inset, .hotkeyRecorder: .onSurface
      }
    }

    fileprivate var background: Color {
      switch self {
      case .primary: .accent
      case .secondary, .hotkeyRecorder: .surfaceCard
      case .toolbar: .clear
      case .inset: .surface
      }
    }

    fileprivate var border: Color {
      switch self {
      case .primary, .toolbar: .clear
      case .secondary, .inset: .outline
      case .hotkeyRecorder: .outlineStrong
      }
    }

    fileprivate var radius: CGFloat {
      switch self {
      case .primary, .secondary, .toolbar: Radius.control
      case .inset, .hotkeyRecorder: Radius.full
      }
    }

    fileprivate var padding: CGSize {
      switch self {
      case .primary: CGSize(width: 14, height: 8)
      case .secondary: CGSize(width: 15, height: 10)
      case .toolbar: CGSize(width: 8, height: 7)
      case .inset, .hotkeyRecorder: CGSize(width: 12, height: 7)
      }
    }
  }

  let kind: Kind

  func makeBody(configuration: Configuration) -> some View {
    ControlButton(kind: kind, configuration: configuration)
  }

  private struct ControlButton: View {
    let kind: Kind
    let configuration: Configuration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
      let shape = RoundedRectangle(cornerRadius: kind.radius)
      configuration.label
        .font(.actionText)
        .foregroundStyle(kind.foreground)
        .padding(.horizontal, kind.padding.width)
        .padding(.vertical, kind.padding.height)
        .background {
          PointerTint(
            shape: shape, color: kind.foreground, isHovered: isEnabled && isHovered,
            isPressed: isEnabled && configuration.isPressed)
        }
        .background(kind.background, in: shape)
        .overlay { shape.strokeBorder(kind.border) }
        .opacity(isEnabled ? 1 : 0.5)
        .contentShape([.interaction, .focusEffect], shape)
        .onHover { isHovered = $0 }
    }
  }
}

/// A round button without a fill or a border. Its label needs an accessible name.
struct IconButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    IconButton(configuration: configuration)
  }

  private struct IconButton: View {
    let configuration: Configuration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
      configuration.label
        .labelStyle(.iconOnly)
        .foregroundStyle(Color.onSurface)
        .frame(width: 28, height: 28)
        .background {
          PointerTint(
            shape: .circle, isHovered: isEnabled && isHovered,
            isPressed: isEnabled && configuration.isPressed)
        }
        .opacity(isEnabled ? 1 : 0.5)
        .contentShape(.interaction, .rect)
        .contentShape(.focusEffect, .circle)
        .onHover { isHovered = $0 }
    }
  }
}
