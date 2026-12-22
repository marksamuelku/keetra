# 0018. While Keetra is open, it keeps its newer notes and text over an older entries.json

- **Date:** 2026-12-22
- **Status:** accepted
- **Supersedes:** in `0013-repairs-are-noticed-while-open.md`, that the folder decides in a finished
  capture, and with it the consequence that the next change drops what a restored older file misses.
  The rest of 0013 still holds.
- **Changes:** the Storage limit in `PRODUCT.md`, which now names this exception.

## Context

A person can put an older `entries.json` in a capture's folder while Keetra is open. In a finished
capture, the next change then started from that file, so newer notes and corrections were lost. In a
capture that waits for its final pass, a quit before another save lost the newer notes.

## Decision

The maintainer decided on 2026-12-22: while Keetra is open, it keeps the newer notes and text it holds
over an older `entries.json`, in a waiting capture and in a finished one. To restore a backup, the
person quits Keetra first.

Every save of a capture's entries starts from the file, adds the notes, files, screenshots and stars
that Keetra holds and the file misses, and takes the transcript text that Keetra holds. A quit saves
every capture that waits for its final pass again. When the folder's `capture.json` has another start,
another capture's folder was given this one's name. Every save is then refused, and a notice asks for the
old names, because it would put one capture's text in the other's folder.

Rejected: telling an older file from one that another app edited, by its modification date. A copied
backup can have a new date.

## Consequences

- An entry that another app removes while Keetra is open comes back with the next change in Keetra. So
  does transcript text that another app changes or removes. To remove or change it for good, quit Keetra
  first.
- A note whose text another app edits still keeps the edited text, because Keetra can't edit notes.
- When nothing is changed in a finished capture after an older file is restored, that file stays, and
  the next launch shows it. An export before that copies it as it is.
- The line of an open correction can't disappear because another app removed it from the file.
