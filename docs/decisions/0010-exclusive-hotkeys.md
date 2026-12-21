# 0010. Hotkeys are registered exclusively, to find the ones another app holds

- **Date:** 2026-12-21
- **Status:** accepted
- **Supersedes:** one part of `0006-hotkey-clashes-with-system-shortcuts.md`: that a hotkey another
  app holds can't be found. The rest of 0006 still holds, including the check for the Mac's own
  shortcuts.

## Context

0006 tested `RegisterEventHotKey` without options, where a second app's registration always
succeeds. Slashie's
[record 0006](https://github.com/marksamuelku/slashie/blob/main/docs/decisions/0006-global-hotkeys-with-carbon.md)
tested it with `kEventHotKeyExclusive`. Checked again for Keetra on macOS 27.2, with two processes:

- With the option in both, the second registration fails with `eventHotKeyExistsErr` (-9878). It
  succeeds once the first process has quit.
- With the option only in the first, both succeed.
- A combination that a system shortcut uses, such as ⌘Space, registers with the option.

## Decision

Keetra registers its hotkeys with `kEventHotKeyExclusive`, as Slashie does. Any failure counts as
held by another app. The notice names the hotkey, and Keetra tries it again every 10 seconds until
it is free, because Carbon doesn't report that. Then the notice goes. A dismissed notice doesn't
come back while Keetra runs.

## Consequences

- An app that registers a hotkey without the option isn't found, and the person sees no message.
  Apple's `CarbonEvents.h` says it gets no key events while Keetra holds the hotkey, so its shortcut
  stops working until Keetra quits.
- An app that reads keys through an event tap isn't found either. Both apps may then react to the
  key, or only one.
- An app that registers exclusively after Keetra is refused, instead of sharing the hotkey.
- A second copy of Keetra, such as a test build, shows the first one's hotkeys as taken.
