# 0013. A repaired capture that waits for its final pass is noticed while Keetra is open

- **Date:** 2026-12-21
- **Status:** accepted
- **Supersedes:** one consequence in `0009-damaged-captures-stay-listed.md`: that a repaired file is
  read at the next launch, or when the capture's waiting final pass runs again. The rest of 0009 still
  holds.

## Context

The final pass can't run while the speech model doesn't load. A capture damaged during its recording
then stayed marked as damaged after a repair, and reopening Keetra would have lost its audio.

## Decision

Keetra checks the damaged captures that wait for their final pass each time it becomes active, and
when the person retries. A person repairs a file in another app, so coming back to Keetra follows a
repair. Once the files can be read, the recording's live text and length are saved again, because a
backup can be older than they are.

Rejected: watching the folders. It would also notice a repair while Keetra stays in front, but Try
again covers that.

## Consequences

- A damaged capture that waits for nothing is still only read again at the next launch.
