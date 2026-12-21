# 0012. Keetra records hotkeys itself, and saves them in user defaults

- **Date:** 2026-12-21
- **Status:** accepted
- **Supersedes:** two parts of earlier records. In `0005-hotkeys-and-region-screenshots.md`, that the
  shortcut recorder is not in v1. In `0006-hotkey-clashes-with-system-shortcuts.md`, that a changed
  system shortcut is found only at the next launch: Keetra also looks each time a hotkey changes and
  each time Keetra becomes active.

## Context

A person can now change each global hotkey in Settings (#112). 0005 turned down the KeyboardShortcuts
package because its value is the recorder, which v1 didn't have, so that reason is gone.

## Decision

Keetra has its own recorder, after Slashie's. A local key monitor reads the keys while Settings is in
front, so it needs no permission. New keys need two of ⌃, ⌥ and ⌘, as in Slashie's
[record 0006](https://github.com/marksamuelku/slashie/blob/main/docs/decisions/0006-global-hotkeys-with-carbon.md).
Keys that another Keetra hotkey, the Mac or another app uses are refused, and the old ones stay.

Changed and cleared hotkeys are saved in user defaults. A hotkey with its default keys isn't saved.

Rejected:

- **The KeyboardShortcuts package:** Slashie's record found that it registers without the exclusive
  option, so it can't tell that another app holds the keys (`0010-exclusive-hotkeys.md`).
- **Turning off the Mac's shortcuts while recording** (`PushSymbolicHotKeyMode`): Apple's
  `CarbonEvents.h` says it only works with Accessibility permission.

## Consequences

- Keys can go to the Mac or to the app that holds them before Keetra sees them. Then the recorder goes
  on waiting and gives no reason.
- A Debug build has its own user defaults, so its hotkeys are apart from the installed app's.
