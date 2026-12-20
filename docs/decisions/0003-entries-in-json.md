# 0003. Entries live in entries.json, and capture.md is written from it

- **Date:** 2026-12-20
- **Status:** accepted

## Context

A capture's folder is the source of truth (`PRODUCT.md`). Its timeline has to be read back after a
restart, and `capture.md` has to hold the same content as Copy as Markdown. People paste anything
into a typed note, including Markdown that looks like Keetra's own.

## Decision

`entries.json` holds the timeline. Every change rewrites `capture.md` from it. Keetra never reads
`capture.md` back.

The entries are not in `capture.json`, because finishing a recording rewrites that file off the main
thread while a person may be adding a note.

Rejected: reading the timeline from `capture.md`. A pasted note that contains a line such as
`[0:12] File: …` would come back as a different entry.

## Consequences

- Changes made to `capture.md` in another app don't show in Keetra, and the next change in Keetra
  overwrites them.
- Corrected transcript text is saved in `entries.json` too, and reaches `capture.md` from there.
- A capture whose `entries.json` can't be read is left out of the list, like one with a damaged
  `capture.json`. Its files are not changed.
