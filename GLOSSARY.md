# Glossary

<!--
The project's domain terms. Agents use these words in code, tickets, specs and UI copy, and
avoid the synonyms listed. Add a term when it first appears; update it in the same PR when its
meaning changes. Alphabetical.
-->

| Term | Meaning | Avoid |
|---|---|---|
| Capture | A recording and everything added to it, or only notes, files and screenshots without one, kept as one folder. | session, note, recording (for the whole thing) |
| Chunk | A short piece of transcript that appears while recording. | partial, segment |
| Damaged capture | A capture whose `capture.json` or `entries.json` can't be read, or whose `entries.json` was removed. It stays in the list, and nothing in it can be added or changed. | corrupt, broken |
| Entry | One item in a timeline: transcript text, a screenshot, a file or a typed note. | event, block |
| Export folder | Saving a copy of a capture's folder somewhere else. | share |
| Final pass | The transcription of the whole recording after it stops, which replaces the chunks. | cleanup, reprocessing |
| HUD | The thin line at an edge of the active display that opens into a small capsule of buttons. | overlay, widget, pill |
| Latest capture | The one with the newest start, whichever is open. Its hotkey copies it from any app. | last, current |
| Pending transcript | A recording that has stopped and waits for its final pass, such as while the model isn't ready. Its audio is only in memory. | queued, processing |
| Permission helper | The panel on the System Settings window that helps the person add Keetra to a permission's list: with a tile to drag there, or from macOS 27.3 on by naming the + button. | drag panel, onboarding |
| Raw transcript | The final pass's output, kept unchanged when the user edits the text. | original, backup |
| Search index | The SQLite file the list's search reads. It is made from the capture folders, and can be deleted. | database, cache |
| Speech model | The on-device model that turns audio into text. In v1 that is Parakeet TDT v2, which knows only English. | AI, engine |
| Star | A mark the user puts on a moment to say it matters. | bookmark, favourite, flag |
| Timeline | All entries of one capture, in time order. Without a recording, in the order they were added. | feed, transcript (for the whole list) |
| Typed note | Text the user types or pastes into a capture. | comment, thought |
| Welcome window | The five screens a new person sees once: Welcome, Permissions, Get Parakeet, the record hotkey and Try It. | onboarding, tour, wizard |
