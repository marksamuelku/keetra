# 0004. Live text is built from FluidAudio's token stream

- **Date:** 2026-12-20
- **Status:** accepted
- **Supersedes:** one consequence of `0002-live-chunk-length.md`: that live text must come from the
  manager's `confirmedTranscript` and `volatileTranscript`. Its chunk length and the rest still hold.

## Context

`0002-live-chunk-length.md` asks for those two strings because a window can correct words that the
one before it showed. But they hold no times, and each chunk needs its time in the timeline.

## Decision

`Keetra/Parakeet.swift` reads `SlidingWindowAsrManager.tokenUpdates`. Each update has tokens with
times, and says how many of the earlier tokens still count, so corrections are followed. The same code
then groups the words of the live text and of the final pass into entries.

Measured through the app's code on chapter 5338/284437 of `0002-live-chunk-length.md`, with the audio
read faster than real time: a word error rate of 4.18% live and 3.51% for the final pass. That record
has 4.85% and 3.51%.

Rejected: matching the two strings against each update's times. It guesses where a correction landed.

## Consequences

- When one window fails, the stream ends and live text stops for the rest of that recording. The
  chunks so far stay, and the final pass covers the whole recording.
- The HUD must use the same words, not the two strings.
