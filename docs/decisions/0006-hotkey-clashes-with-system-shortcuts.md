# 0006. Keetra finds hotkey clashes only with the Mac's own shortcuts

- **Date:** 2026-12-21
- **Status:** accepted
- **Supersedes:** two parts of `0005-hotkeys-and-region-screenshots.md`. First, that
  `RegisterEventHotKey` fails for a combination another app has registered, and that this is how
  Keetra knows to show its message. Second, that Keetra opens System Settings as soon as Screen
  Recording permission is missing: see the last consequence below. The rest of 0005 still holds.

## Context

The ticket asks for a clear message when another app already owns a Keetra hotkey. On macOS 27.2,
`RegisterEventHotKey` returns `noErr` for ⌃⌥T in two processes at once, and in a third. It fails
(`eventHotKeyExistsErr`, -9878) only when the same process registers a combination twice. No public
API lists the hotkeys of other apps.

`CopySymbolicHotKeys` lists the shortcuts in System Settings › Keyboard › Keyboard Shortcuts: 234 on
the Mac where this was checked. Each has a key code, Carbon modifier flags and whether it is turned
on. Some flags are not keys, such as 0x20000 on arrow and function keys.

## Decision

At launch, Keetra compares its hotkeys with the shortcuts that are turned on, on the key code and
the four modifier keys only. A match shows "Your Mac uses ⌃⌥T", with the matching hotkey, and says
where to turn the shortcut off.

Rejected:

- **No message at all:** a clash with a system shortcut can be found, and is the case a person can
  fix in one place.

## Consequences

- A hotkey that another app holds is not found. Both apps may then react to the key, or only one.
  The person sees no message.
- A system shortcut changed while Keetra runs is found only at the next launch.
- Screen Recording permission has the same limit: no public API tells a first request from an
  earlier refusal. So the first screenshot without it asks macOS and shows a notice that fits both,
  and only later ones open System Settings.
