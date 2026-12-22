# 0020. A hotkey needs only one of ⌃, ⌥ and ⌘

- **Date:** 2026-12-23
- **Status:** accepted
- **Supersedes:** in `0012-own-hotkey-recorder.md`, that new keys need two of ⌃, ⌥ and ⌘. The rest of
  0012 still holds.

## Context

0012 took that rule from Slashie, because apps use one modifier for their own commands (⌘C), accented
letters (⌥E) and text editing (⌃A). The maintainer wants ⌘. for "Start or stop recording" (#156).

## Decision

New keys need at least one of ⌃, ⌥ and ⌘. ⇧ alone, or no modifier, is refused, because that is typing.

⌘ alone with Q, W, C, V, X, Z or A is refused too. Someone who presses ⌘W to close Settings while it
records would otherwise lose ⌘W in every app. The letter is the one the keyboard layout gives with ⌘
held, which is what apps match: Russian, for example, types "с" on the key that copies.

The default hotkeys stay ⌃⌥T, ⌃⌥S and ⌃⌥B.

Rejected:

- **Refusing every common command**, such as ⌘S or ⌘F: no list is complete, and the person may not
  need that command.

## Consequences

- The chosen keys stop working in every other app while Keetra runs. With ⌘., that is "cancel" in
  dialogs and "stop" in apps such as Xcode. With ⌥ and a letter, it is the character those keys type.
- Keetra doesn't warn about this when the keys are recorded.
