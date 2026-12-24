# 0023. capture.json says when there was no recording

- **Date:** 2026-12-24
- **Status:** accepted
- **Adds to:** `0015-capture-names.md`: `capture.json` gets one more optional field

## Context

A person can now make a capture without recording (#164): notes, files and screenshots only. Until then
every capture came from a recording, and a `capture.json` without a `duration` meant that a crash had cut
the recording off. The list shows such a capture as "Unknown length", and its timeline says why there is no
transcript. Neither is true for a capture that never had a recording.

## Decision

A capture without a recording has `"hasRecording": false` in `capture.json`. The field is missing in every
other capture, so the files of earlier versions, and those of recordings since, read as before.

Its entries are in `entries.json` like any other's, all with the time 0. They stay in the order in which
they were added, because a new entry goes after those with the same time. The timeline and the Markdown
leave the times out: every one would read 0:00.

The folder is made at once when the person asks for a new capture, so everything that works on a capture
works on this one. When nothing was put into it, Keetra deletes the folder once the person opens another
capture, records, closes the window or quits. It does so directly and not through the Trash, only when the
folder holds nothing but Keetra's own empty files, and only for a capture that was made since this launch.
Two copies of Keetra can run on the same captures folder, and one can't see what is being typed in the
other.

Rejected:

- **A `duration` of 0:** a recording that was stopped at once can have it too, and the list would show
  "0:00".
- **No `duration` and no transcript as the sign:** a recording that crashed before its first words looks
  the same.
- **The time since the capture was made as an entry's time:** it would say how long the person took to
  collect things, which tells an agent nothing.
- **A capture that is only in memory until something is added:** every way to add, name, export or show it
  would first have to make the folder.

## Consequences

- An older Keetra shows such a capture as "Unknown length", with 0:00 before each entry. When it renames
  the capture, it drops the field, and a newer one then takes it for a recording that was cut off.
- While `capture.json` is damaged, Keetra can't tell whether there was a recording. The timeline then shows
  the times, and doesn't say why there is no transcript.
- After a crash, or a quit while its first file is still being copied, an untouched new capture stays in the
  list until the person moves it to the Trash. New Capture uses it again while it is open.
