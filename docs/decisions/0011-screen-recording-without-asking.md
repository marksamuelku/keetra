# 0011. Keetra never asks macOS for Screen Recording itself

- **Date:** 2026-12-21
- **Status:** accepted
- **Supersedes:** one consequence in `0005-hotkeys-and-region-screenshots.md`: how Keetra checks
  Screen Recording and what it does without it. The rest of 0005 still holds.

## Context

A notice about a missing permission should go once the person has granted it. On macOS 27.2,
`CGRequestScreenCaptureAccess` runs once per process and keeps its answer. After it,
`CGPreflightScreenCaptureAccess` returns that kept answer until the app restarts. Without it, the
preflight asks macOS each time (read from the disassembly of SkyLight).

## Decision

Keetra only calls the preflight. Without the permission it opens the Screen Recording page in System
Settings with the permission helper beside it, and the person drags Keetra into the list. That also
works when Keetra isn't in the list yet, which asking used to take care of.

Rejected: asking first, as before. macOS shows its dialog only once, no public API tells that time
from an earlier refusal, and the answer it keeps would hide the grant.

## Consequences

- macOS offers to quit and reopen Keetra after the grant. The notice says to reopen Keetra if it is
  still there.
- macOS's own Screen Recording dialog no longer appears for Keetra.
- Calling `CGRequestScreenCaptureAccess` anywhere in the app breaks the check.
