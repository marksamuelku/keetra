# 0021. Keetra keeps running without a window

- **Date:** 2026-12-23
- **Status:** accepted

## Context

Closing the main window quit Keetra, and with it the hotkeys, the HUD and a running recording. A person
who works in another app closes that window to get it out of the way, and Settings promises that the
hotkeys work from login on. The maintainer decided on #158 that closing the window keeps Keetra running.

## Decision

Closing the main window closes only the window. It asks nothing, because nothing is lost: the recording,
the final passes, the selection and the unsent notes belong to the capture model, not to the window. ⌘Q,
the Dock's Quit and a log out quit Keetra. A click on the Dock icon and the HUD's Show open the window again.

Keetra stays an ordinary app with a Dock icon, and the HUD is always shown. They are how a person sees
that Keetra still runs.

The question before a quit is always Keetra's own panel. SwiftUI's quit dialog belongs to a window that
can now be missing, and it also stayed away while that window was hidden, on another Space or under a
file panel.

Rejected:

- **A menu bar item**, instead of or beside the Dock icon: the HUD already shows the state and starts a
  recording from any app.
- **Asking when the window closes** during a recording: the recording goes on, so there is nothing to
  decide.
- **A setting that hides the HUD:** without a window it would leave a recording that nothing on the
  screen shows.

## Consequences

- Keetra uses memory until the person quits it, also with no window open. The speech model still leaves
  memory when it isn't used.
- A log out while Keetra is hidden now asks before it loses a recording. Before, it went on without asking.
