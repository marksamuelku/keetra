# 0015. A capture's name is in capture.json

- **Date:** 2026-12-22
- **Status:** accepted
- **Adds to:** `0003-entries-in-json.md`: `capture.md` also has the name, as its title, and is written
  again when it changes

## Context

A person can now name a capture (#136). The capture's folder is the source of truth, so the name has to
be in it. The heading that Keetra makes from the first sentence is only for display.

## Decision

The name is `name` in `capture.json`, beside the start and the length. It is missing until the person
types one, and an emptied name removes it. `capture.md` and Copy as Markdown have it as their title, with
the start date on the next line.

Rejected:

- **Renaming the folder:** the folder's name is the capture's id, and a recording that waits for its
  final pass is found by it. Names can also clash or hold characters a path can't.
- **An entry in `entries.json`:** a name has no time, and every reader of the timeline would have to
  skip it.
- **A file of its own:** one more file that can be missing or damaged.

## Consequences

- The final pass can write `capture.json` again, so it writes the name it holds in memory too.
- A capture whose `capture.json` is damaged shows its automatic heading, and can't be renamed.
- An older Keetra ignores the name. It drops the name only when it finishes that capture's recording.
- A name changed in `capture.json` by another app shows at the next launch.
