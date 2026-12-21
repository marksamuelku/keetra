# 0009. A damaged capture stays in the list, and nothing in it changes

- **Date:** 2026-12-21
- **Status:** accepted
- **Supersedes:** one consequence in `0003-entries-in-json.md`: that a capture whose `entries.json` or
  `capture.json` can't be read is left out of the list. The rest of 0003 still holds.

## Context

A capture that was left out of the list looked deleted, though its folder was still on disk.

## Decision

A folder with a `capture.json` is always listed. When that file or `entries.json` can't be read, the
capture is marked as damaged and names each file. Whatever can still be read is shown. Without a
readable `capture.json`, the folder's creation date stands in for the start.

The first entry writes both `entries.json` and `capture.md`, so a capture with only `capture.md` counts
as damaged too. As an empty timeline, its next save would overwrite the text that is left.

Notes, files and screenshots can't be added to a damaged capture, and its transcript text can't be
corrected or put back. Each of these rewrites `capture.md`, which can hold the only good copy of the
start date or the text.

Rejected: repairing the files. Keetra can't know what they held, and a wrong repair would overwrite
what a person could still restore.

## Consequences

- A folder copied from another place can show the date of the copy while its `capture.json` is damaged.
- A repaired file is read at the next launch, or when the capture's waiting final pass runs again.
- A transcript that was saved only halfway stays that way until the capture is repaired.
- A folder whose `capture.json` is missing is still not listed: it can't be told from a folder that
  isn't a capture.
