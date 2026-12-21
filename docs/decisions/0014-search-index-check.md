# 0014. The search index is checked when it opens, and a locked one is kept

- **Date:** 2026-12-21
- **Status:** accepted; changes when `0007-search-index.md` makes the file again

## Context

`0007-search-index.md` deletes and refills the index after any SQLite error. Two cases were wrong:

- Some damage gives no error. A word is missing from the full-text index, and search leaves the
  capture out until the file is deleted.
- Two copies of Keetra can run at once and share the file. A lock, or a file the other copy had just
  made again, counted as damage, so each copy could delete the other's file.

## Decision

Opening the file runs FTS5's `integrity-check`, which compares the full-text index with the stored
text. A failure makes the file again, like any other damage.

A lock is waited for, up to 1 second. After that the search fails and the file stays. When the open
file is no longer the one at its path, Keetra opens the one that is there and deletes nothing.

Each copy brings the file in line with its own list, which can be older than the other's. So before
each search and change, SQLite's `data_version` says whether another copy has written to the file. If
so, Keetra reads the rows again and puts its own list back.

Rejected:

- **A check in the background, or only now and then:** search could leave captures out until it ran.
- **Refusing to run a second copy:** a debug build and the installed app are used side by side.

## Consequences

- With 800 captures of 5,000 words, the check adds about 0.4 s to each launch in an optimized build,
  on the main thread.
- Two copies with different lists rewrite each other's rows when the person switches between them.
- While another copy holds the lock, a search or a change to the list can hold up the window for a
  second. A refill of a large index is the only write that normally takes that long.
