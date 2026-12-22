import AppKit

extension NSAlert {
  /// Both Return and Escape press it. `NSAlert` gives a button named Cancel only Escape, and a button
  /// has one key, so an invisible one takes Escape. Add it first, before the button that loses something.
  func addCancelButton() {
    let cancel = addButton(withTitle: "Cancel")
    cancel.keyEquivalent = "\r"
    let escape = NSButton(title: "", target: cancel, action: #selector(NSButton.performClick))
    escape.frame = .zero
    escape.keyEquivalent = "\u{1B}"
    escape.refusesFirstResponder = true
    escape.isTransparent = true
    escape.cell?.setAccessibilityElement(false)
    window.contentView?.addSubview(escape)
  }
}
