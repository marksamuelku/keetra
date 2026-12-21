# 0007. Search uses SQLite's FTS5 through the system library, and matches the start of words

- **Date:** 2026-12-21
- **Status:** accepted

## Context

`PRODUCT.md` asks for search from the list, through a local SQLite index that can be deleted and
rebuilt from the capture folders. Results have to appear while the person types, so a half-typed
word has to match. The list already holds every capture's entries in memory.

## Decision

One FTS5 table in `Search.sqlite`, through the `libsqlite3` that macOS ships, with no wrapper
package. Each capture is one row: its transcript text, typed notes and file names. The `unicode61`
tokenizer with diacritics removed, so "resume" finds "Résumé".

Each word typed is quoted and matched as the start of a word, and a capture has to hold every word.
"plan" finds "planning", but "script" doesn't find "transcript".

The model keeps the index in step with the list in memory on every change, and writes only the rows
whose text changed. A file that SQLite can't open or query is deleted, made again and filled from
that list.

Rejected:

- **GRDB or another SQLite package:** one table and four statements don't need it.
- **Filtering the list in memory, without SQLite:** shorter, and fast enough for a few thousand
  captures, but `PRODUCT.md`'s storage limit names the SQLite index.
- **Matching inside words:** FTS5's trigram tokenizer does it, but nothing matches until three
  characters are typed, which breaks results while typing.

## Consequences

- Captures have no titles yet. When they get one, it goes into the row with the rest.
- Deleting the file while Keetra runs is safe: search goes on with the open file, and the next change
  to the list makes a new one.
- The index holds people's words, so removing a capture erases its text from the file and merges the
  full-text index. With 800 captures of 5,000 words, removing 100 took 1.5 s. FTS5's `secure-delete`
  option erases too, but took 14 s and slowed every other change.
- Every change to the list compares every capture's text with the index's. With 800
  captures of about 5,000 words, a debug build on a heavily loaded Mac took up to 0.75 s to add a
  note, nearly all of it here. If that shows in use, compare `entries.json` change dates instead.
