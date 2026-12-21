# 0008. A recording's audio stays in memory and is never saved

- **Date:** 2026-12-21
- **Status:** accepted
- **Supersedes:** one reason in `0003-entries-in-json.md`: that finishing a recording rewrites
  `capture.json` off the main thread. It is now a small write on the main thread. The entries stay in
  `entries.json`, and the rest of 0003 still holds.

## Context

Keetra wrote each recording to `recording.caf`, exported it to `audio.m4a` at Stop, and finished
interrupted recordings at the next launch. The maintainer decided on 2026-12-21 that no recording
needs a sound file.

## Decision

The audio is held in memory as 16 kHz mono samples, the format Parakeet takes. The live text and the
final pass both read it there. It is dropped once the final pass has saved its transcript.

The live text is saved in `entries.json` at every update, because it is all that a crash leaves.

Rejected: writing the audio to disk and deleting it once the transcript is saved. It would survive a
crash, but the maintainer chose never to write it.

## Consequences

- A quit or crash loses all audio that isn't transcribed yet. Keetra asks before a quit does that,
  except when a log out, restart or shutdown quits it while it is hidden: asking would cancel that.
- A recording takes about 230 MB of memory an hour, until its final pass is done. When the model
  loads late, live text holds a second copy of what was recorded before that.
- A final pass can't run again after a restart, so a better model can't improve an old capture.
- There is nothing to recover at launch, and Stop has no export to wait for.
