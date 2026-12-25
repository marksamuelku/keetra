import Carbon.HIToolbox
import SwiftUI

/// A Mac keyboard on which the keys of a hotkey go down: in a loop, and each time the person presses it.
struct DrawnKeyboard: View {
  /// Nil keeps the keyboard still.
  let hotkey: KeyCombination?
  let isLooping: Bool
  /// How often the person has pressed the hotkey.
  let presses: Int
  /// From `currentNames`, which the owner reads again when the keyboard layout changes.
  let names: [Int: String]
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var looped: Set<Int> = []
  @State private var isPressed = false
  /// False while the window is hidden, minimized, covered or on another Space.
  @State private var isInView = true

  var body: some View {
    let codes = Self.keyCodes(of: hotkey)
    let down = reduceMotion || isPressed ? Set(codes) : looped
    let codesToLoop = isLooping && isInView && !reduceMotion && !isPressed ? codes : []
    VStack(spacing: Self.gap) {
      ForEach(Self.rows, id: \.first?.code) { row in
        HStack(spacing: Self.gap) {
          ForEach(row, id: \.code) { key in
            if key.code == kVK_UpArrow {
              VStack(spacing: 2) {
                cap(key, height: Self.keyHeight / 2 - 1, down: down)
                cap(Key(code: kVK_DownArrow), height: Self.keyHeight / 2 - 1, down: down)
              }
            } else {
              cap(key, height: Self.keyHeight, down: down)
            }
          }
        }
      }
    }
    .padding(8)
    .background(Color.surfaceSidebar, in: .rect(cornerRadius: Radius.large))
    .overlay { RoundedRectangle(cornerRadius: Radius.large).strokeBorder(Color.outline) }
    .task(id: codesToLoop) { try? await loop(codesToLoop) }
    // SwiftUI goes on drawing in a window that is out of view, which took 2% of a core.
    .onReceive(
      NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)
    ) {
      guard let window = $0.object as? NSWindow, window.isWelcomeWindow else { return }
      isInView = window.occlusionState.contains(.visible)
    }
    .onChange(of: presses) { isPressed = true }
    .task(id: isPressed) {
      guard isPressed, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
      isPressed = false
    }
  }

  /// With any keys, it runs until its task is cancelled.
  private func loop(_ codes: [Int]) async throws {
    defer { looped = [] }
    while !codes.isEmpty {
      try await Task.sleep(for: .milliseconds(1200))
      for code in codes {
        looped.insert(code)
        try await Task.sleep(for: .milliseconds(200))
      }
      try await Task.sleep(for: .milliseconds(700))
      looped = []
    }
  }

  private func cap(_ key: Key, height: CGFloat, down: Set<Int>) -> some View {
    KeyCap(
      name: Self.words[key.code] ?? names[key.code] ?? "", symbol: Self.symbols[key.code],
      isDown: down.contains(key.code)
    )
    .frame(width: key.width * (Self.keyWidth + Self.gap) - Self.gap, height: height)
  }
}

extension DrawnKeyboard {
  /// The hotkey's keys that are on this keyboard, in the order they go down.
  static func keyCodes(of hotkey: KeyCombination?) -> [Int] {
    guard let hotkey else { return [] }
    let modifiers = [
      (controlKey, kVK_Control), (optionKey, kVK_Option), (shiftKey, kVK_Shift),
      (cmdKey, kVK_Command),
    ]
    return modifiers.filter { hotkey.modifiers & $0.0 != 0 }.map(\.1)
      + codes.filter { $0 == hotkey.keyCode }
  }

  /// What the current keyboard layout calls the keys that have no word on them.
  static var currentNames: [Int: String] {
    codes.filter { words[$0] == nil }.reduce(into: [:]) { names, code in
      // Without a modifier, the event would be no hotkey and get no name.
      names[code] =
        KeyCombination(keyCode: code, modifiers: controlKey, key: "").namedByCurrentLayout.key
    }
  }

  private struct Key {
    let code: Int
    /// In keys.
    var width = 1.0
  }

  private static let keyWidth = 36.0
  private static let keyHeight = 30.0
  private static let gap = 4.0
  private static let touchID = -1

  // An American keyboard. On another one, a hotkey on a key that only that one has shows just its
  // modifiers.
  private static let rows: [[Key]] = [
    [Key(code: kVK_Escape, width: 1.5)]
      + keys([
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11,
        kVK_F12, touchID,
      ]),
    keys([
      kVK_ANSI_Grave, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6,
      kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0, kVK_ANSI_Minus, kVK_ANSI_Equal,
    ]) + [Key(code: kVK_Delete, width: 1.5)],
    [Key(code: kVK_Tab, width: 1.5)]
      + keys([
        kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_E, kVK_ANSI_R, kVK_ANSI_T, kVK_ANSI_Y, kVK_ANSI_U,
        kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket,
        kVK_ANSI_Backslash,
      ]),
    [Key(code: kVK_CapsLock, width: 1.75)]
      + keys([
        kVK_ANSI_A, kVK_ANSI_S, kVK_ANSI_D, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_J,
        kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_Semicolon, kVK_ANSI_Quote,
      ]) + [Key(code: kVK_Return, width: 1.75)],
    [Key(code: kVK_Shift, width: 2.25)]
      + keys([
        kVK_ANSI_Z, kVK_ANSI_X, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_B, kVK_ANSI_N, kVK_ANSI_M,
        kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash,
      ]) + [Key(code: kVK_RightShift, width: 2.25)],
    keys([kVK_Function, kVK_Control, kVK_Option]) + [
      Key(code: kVK_Command, width: 1.25), Key(code: kVK_Space, width: 5),
      Key(code: kVK_RightCommand, width: 1.25),
    ] + keys([kVK_RightOption, kVK_LeftArrow, kVK_UpArrow, kVK_RightArrow]),
  ]

  private static func keys(_ codes: [Int]) -> [Key] { codes.map { Key(code: $0) } }

  /// The down arrow shares its place with the up arrow.
  private static let codes = rows.joined().map(\.code) + [kVK_DownArrow]

  private static let words = [
    kVK_Escape: "esc", touchID: "", kVK_Delete: "delete", kVK_Tab: "tab", kVK_CapsLock: "caps lock",
    kVK_Return: "return", kVK_Shift: "shift", kVK_RightShift: "shift", kVK_Function: "fn",
    kVK_Control: "control", kVK_Option: "option", kVK_RightOption: "option", kVK_Command: "command",
    kVK_RightCommand: "command",
  ]

  private static let symbols = [
    kVK_Shift: "⇧", kVK_RightShift: "⇧", kVK_Control: "⌃", kVK_Option: "⌥", kVK_RightOption: "⌥",
    kVK_Command: "⌘", kVK_RightCommand: "⌘",
  ]
}

private struct KeyCap: View {
  let name: String
  let symbol: String?
  let isDown: Bool

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 6)
    VStack(spacing: 0) {
      if let symbol { Text(symbol).font(.system(size: 11)) }
      Text(name)
        .font(.custom("Geist-Regular", fixedSize: name.count == 1 ? 13 : 9))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
    .foregroundStyle(isDown ? Color.onAccent : Color.onSurfaceMuted)
    .padding(.horizontal, 2)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(isDown ? Color.accent : Color.surfaceCard, in: shape)
    .overlay { shape.strokeBorder(isDown ? Color.accent : Color.outline) }
    .offset(y: isDown ? 2 : 0)
    // What the key stands on, which it covers while it is down.
    .background { shape.fill(Color.outlineStrong.opacity(0.6)).offset(y: 2) }
    .animation(.feedback, value: isDown)
  }
}
