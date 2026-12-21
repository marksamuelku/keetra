# Architecture

<!--
How the system fits together, for an agent about to change it. Keep it to what the code
doesn't show at a glance. Update it in the same PR that adds, removes or moves a module,
service, data store, external dependency or data flow. Why a choice was made goes in
docs/decisions/, not here.
-->

## Overview

One native macOS app with no server. Today it records the microphone into capture
folders, transcribes them on the Mac, adds typed notes, files, screenshots and stars to them, lists
them, searches them, and copies them as Markdown. Global hotkeys and the HUD do the same from any app.
The sections below say what is planned; the ticket that builds a part moves it into Parts.

## Parts

| Part | Where | Owns |
|---|---|---|
| App | `Keetra/KeetraApp.swift`, `Keetra/MainView.swift` and the views it holds | The entry point and the two-pane window |
| Theme | `Keetra/Theme.swift`, `Keetra/Fonts/` | `DESIGN.md`'s colour and type tokens, button styles, and the bundled Fraunces (OFL) |
| Capture model | `Keetra/CaptureModel.swift` | What the window shows: the recording's state, the list, the selection and the current problem |
| Capture store | `Keetra/CaptureStore.swift` | Reading, writing, recovering and exporting capture folders |
| Search index | `Keetra/SearchIndex.swift` | The SQLite full-text index the list's search reads, and replacing it when it is damaged |
| Entries | `Keetra/Entry.swift` | What a timeline entry is, and turning a capture into Markdown |
| File drops | `Keetra/FileDropTarget.swift` | Files dropped anywhere on the window |
| HUD | `Keetra/HUD.swift` | The floating bar, in a panel that never takes the focus and shows on every Space |
| Hotkeys | `Keetra/Hotkey.swift` | Registering the global hotkeys through Carbon, and finding clashes with the Mac's own shortcuts |
| Recorder | `Keetra/MicrophoneRecorder.swift`, `Keetra/AudioWriter.swift` | The microphone, and writing its buffers to disk off the main thread |
| Speech model | `Keetra/SpeechModel.swift`, `Keetra/Parakeet.swift` | When Parakeet is downloaded, loaded and unloaded, and running it through FluidAudio |
| Transcript | `Keetra/Transcript.swift` | Grouping words into timeline entries |
| App icon sources | `design/icon/` | The SVGs that `make icon` exports into `Keetra/Assets.xcassets` |
| Tests | `KeetraTests/` | Swift Testing tests, run inside the app |
| Speech benchmark | `Tools/SpeechBench/` | A separate Swift package that measures Parakeet through FluidAudio. `make bench` runs it; the app links FluidAudio but not this package and CI doesn't build it |

## Data

One folder per capture under `~/Library/Application Support/Keetra/Captures`, named by its start
time. The list is read from these folders; nothing else stores it.

| File | Holds |
|---|---|
| `capture.json` | `startedAt`, and `duration` in seconds once the audio is saved |
| `audio.m4a` | The finished recording |
| `recording.caf` | The audio while recording. While it exists, `audio.m4a` is missing or may be cut short |
| `entries.json` | The timeline's entries in time order. Missing until the first one is added |
| `capture.md` | The same entries as Markdown, with paths relative to the folder. Written from `entries.json` and never read back (`docs/decisions/0003-entries-in-json.md`) |
| `transcript.json` | The raw transcript: the final pass's entries, in the same format. Never changed after it is written |
| `.transcript-pending` | Empty. The audio is saved, and the final pass hasn't transcribed it yet |
| `files/` | Copies of the files the person added |
| `screenshots/` | Region screenshots, as PNG |

The speech model is in `~/Library/Application Support/Keetra/Models`.

The search index is `~/Library/Application Support/Keetra/Search.sqlite`: one FTS5 row per capture,
holding its transcript text, typed notes and file names. It holds nothing the folders don't, so it
can be deleted at any time (`docs/decisions/0007-search-index.md`). A capture deleted in Finder is
erased from it the next time Keetra reads the folders.

## External services

| Service | Used for | Config |
|---|---|---|
| Hugging Face (`huggingface.co`, and its file host, today `us.aws.cdn.hf.co`) | Downloading the Parakeet model, through FluidAudio. The app does it at launch when the model isn't on disk, and again if a load finds it damaged | none |

Planned: GitHub Releases, for Sparkle's appcast and app downloads.

## Flows

**Recording.** Record creates the folder and `capture.json`, then the microphone's buffers are
written to `recording.caf` as they arrive. CAF stays readable when the app dies; an unclosed `.m4a`
doesn't. Stop exports `audio.m4a`, adds the duration to `capture.json` and the
`.transcript-pending` mark, and deletes `recording.caf` last.

**Recovery.** At launch, every folder that still has a `recording.caf` goes through the same export.
A file lock on `recording.caf` keeps a second copy of the app, such as a debug build, away from a
capture that is being recorded or saved. When the export fails, `recording.caf` stays and the next
launch tries again. A folder without any audio is listed and never removed: another copy of the app
may be about to record into it.

**Adding.** A note or file gets the recording's current time, or the end of a finished capture. A file
is first copied into `files/` under a hidden name, then renamed, so a copy that is cut off never looks
complete. Then `capture.md` and, last, `entries.json` are written.

**Live text.** While recording, `Parakeet` reads `recording.caf` as it grows and gives it to
FluidAudio in 3-second chunks. It starts from the beginning of the file, so speech from before the
model was loaded isn't lost. The chunks are in memory, and are saved in `entries.json` at Stop.

**Screenshot.** The time is read when the person asks, before the selection. macOS's
`screencapture -i` writes the region to a temporary folder; Escape writes nothing, and nothing is
added. The image is then copied into `screenshots/` like a file. Without Screen Recording
permission, the first press asks macOS and shows a notice, and later presses open its System
Settings page.

**Final pass.** Every capture with a `.transcript-pending` mark is transcribed from `audio.m4a`,
newest first: at launch, when a recording starts (it loads the model), after Stop, and when a person
retries. `transcript.json` is written first, then `capture.md` and `entries.json`, where the new
entries replace the chunks. The mark is removed last. Without a model, or when the pass fails, the
mark and the chunks stay.

**Times.** Every entry counts from the moment the microphone runs. Notes and files take the length
of the audio saved so far, and transcript text its place in that audio, so both skip the time no
audio is saved, such as while the Mac sleeps.
`capture.json`'s `startedAt` is when the person pressed Record, which can be seconds earlier.

**Search.** Every time the list changes, the index is brought in line with it: only the captures
whose text changed are written. Typing runs a query on each change. A file that fails to open or to
answer is deleted, made again and filled from the list in memory.

**Model memory.** `SpeechModel` loads Parakeet for the first user, a recording or a final pass, and
unloads it 5 minutes after the last one ends.
