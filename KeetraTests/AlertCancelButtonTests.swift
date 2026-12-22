import AppKit
import Testing

@testable import Keetra

@MainActor
struct AlertCancelButtonTests {
  private final class Target: NSObject {
    var pressed: String?
    @objc func press(_ button: NSButton) { pressed = button.title }
  }

  @Test(arguments: ["\r", "\u{1B}"])
  func returnAndEscapeCancel(key: String) throws {
    let alert = NSAlert()
    alert.addCancelButton()
    alert.addButton(withTitle: "Move to Trash")
    alert.layout()
    let target = Target()
    for button in alert.buttons {
      button.target = target
      button.action = #selector(Target.press)
    }

    _ = alert.window.performKeyEquivalent(with: try keyDown(key))

    #expect(target.pressed == "Cancel")
  }

  @Test func accessibilityFindsOnlyTheButtonsWithATitle() {
    let alert = NSAlert()
    alert.addCancelButton()
    alert.addButton(withTitle: "Move to Trash")
    alert.layout()

    #expect(Set(buttonTitles(in: alert.window)) == ["Cancel", "Move to Trash"])
  }

  private func buttonTitles(in element: any NSAccessibilityProtocol) -> [String] {
    let children = (element.accessibilityChildren() ?? []).compactMap {
      $0 as? any NSAccessibilityProtocol
    }
    let title = element.accessibilityRole() == .button ? [element.accessibilityTitle() ?? ""] : []
    return title + children.flatMap(buttonTitles)
  }
}

@MainActor
func keyDown(_ key: String) throws -> NSEvent {
  try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
      context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
      keyCode: 0))
}
