# 0005. Carbon hotkeys, and region screenshots from screencapture

- **Date:** 2026-12-21
- **Status:** accepted

## Context

Keetra records, takes region screenshots and stars a moment from any app, with ⌃⌥T, ⌃⌥S and ⌃⌥B
(`DESIGN.md`), without taking the focus from that app. A hotkey another app already holds must say
so. A region screenshot needs a selection overlay on every display, and Screen Recording permission.

## Decision

The hotkeys use Carbon's `RegisterEventHotKey`. It needs no permission, doesn't activate the app,
and fails for a combination another app has registered the same way, which is how Keetra knows to
show its message.

A region screenshot runs macOS's own `/usr/sbin/screencapture -i -x` into a temporary file, then
copies it into the capture. The selection is the one people know from ⇧⌘4, with Escape to cancel
and Space for a window.

Rejected:

- **A key-event tap** (`CGEvent.tapCreate` or `NSEvent` global monitors): it needs Input Monitoring
  or Accessibility permission, and can't tell that another app owns a combination.
- **A hotkey package** such as KeyboardShortcuts: it wraps the same Carbon call, and its value is
  the shortcut recorder, which is not in v1.
- **ScreenCaptureKit with Keetra's own selection overlay:** a window per display, a crosshair, the
  keyboard handling and Escape, for what `screencapture` already does.

## Consequences

- A hotkey taken by an app that reads keys another way, such as through an event tap, isn't
  detected: both apps then get the key.
- `screencapture` runs as Keetra's child, so macOS checks Keetra's Screen Recording permission.
  Keetra checks it first and, without it, opens System Settings instead. macOS applies a new
  permission only after Keetra restarts.
- The selection's look and keys follow macOS, not `DESIGN.md`.
- Carbon is deprecated as a whole, but `RegisterEventHotKey` has no replacement in AppKit.
