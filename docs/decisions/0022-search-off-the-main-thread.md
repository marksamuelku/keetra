# 0022. The search index runs off the main thread, and a busy one is tried again

- **Date:** 2026-12-23
- **Status:** accepted; changes where the work of `0007-search-index.md` and `0014-search-index-check.md`
  runs, and what happens after a lock's 1 second

## Context

Opening, checking, filling and searching the index ran on the main thread. `0014-search-index-check.md`
accepted that a second copy of Keetra with the lock could hold up the window for a second. In practice each
key typed waited for that second again, so typing stopped. The search then failed and told the person to
check the disk, which had nothing to do with it.

## Decision

`SearchIndex` is an actor whose executor is a serial queue of its own. SQLite's wait for a lock blocks a
thread, and Swift's shared threads are too few to block one.

`CaptureSearch`, on the main actor, holds the query, the latest answer and one running task. A new key or a
changed list doesn't start a second task: the running one goes again after its answer. So work never piles
up behind a lock. A late answer to an older query is never shown. An answer that only misses the latest
list is shown, because files being added change the list again and again, and the search would wait for the
last one. It names the captures it covers, so a newer capture doesn't count as one that doesn't match.

A busy index is tried 4 times, 250 ms apart, each waiting up to 1 second. The person sees that Keetra is
trying again, and after the last try that another copy may be using the index. The file is kept, as `0014`
says. A new key starts the tries again. A changed list goes into the next try, and starts them again after
the last one.

Rejected:

- **A task per key, cancelled by the next one:** SQLite's wait for a lock doesn't end when a task is
  cancelled, so they would queue up behind it.
- **Trying without a limit:** a copy that hangs with the lock would leave a spinner that never says what
  to do.
- **A shorter wait in SQLite with more tries:** the same total wait, with more chances to miss the moment
  the lock is free.

## Consequences

- The list shows the last answer for a moment after a key, not the result for what is in the field.
- A deleted capture's text leaves the index a moment after the capture leaves the list. When Keetra quits
  or crashes in that moment, the next launch erases it.
- After the last try nothing runs until the person types or the list changes.
