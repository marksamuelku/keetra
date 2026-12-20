# Architecture

<!--
How the system fits together, for an agent about to change it. Keep it to what the code
doesn't show at a glance. Update it in the same PR that adds, removes or moves a module,
service, data store, external dependency or data flow. Why a choice was made goes in
docs/decisions/, not here.
-->

## Overview

One native macOS app with no server. Today it records the microphone into capture
folders, adds typed notes and files to them, lists them, and copies them as Markdown.
The sections below say what is planned; the ticket that builds a part moves it into Parts.

## Parts

| Part | Where | Owns |
|---|---|---|
| App | `Keetra/KeetraApp.swift`, `Keetra/MainView.swift` and the views it holds | The entry point and the two-pane window |
| Theme | `Keetra/Theme.swift`, `Keetra/Fonts/` | `DESIGN.md`'s colour and type tokens, button styles, and the bundled Fraunces (OFL) |
| Capture model | `Keetra/CaptureModel.swift` | What the window shows: the recording's state, the list, the selection and the current problem |
| Capture store | `Keetra/CaptureStore.swift` | Reading, writing, recovering and exporting capture folders |
| Entries | `Keetra/Entry.swift` | What a timeline entry is, and turning a capture into Markdown |
| File drops | `Keetra/FileDropTarget.swift` | Files dropped anywhere on the window |
| Recorder | `Keetra/MicrophoneRecorder.swift`, `Keetra/AudioWriter.swift` | The microphone, and writing its buffers to disk off the main thread |
| App icon sources | `design/icon/` | The SVGs that `make icon` exports into `Keetra/Assets.xcassets` |
| Tests | `KeetraTests/` | Swift Testing tests, run inside the app |
| Speech benchmark | `Tools/SpeechBench/` | A separate Swift package that measures Parakeet through FluidAudio. `make bench` runs it; the app doesn't link it and CI doesn't build it |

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
| `files/` | Copies of the files the person added |

Planned: `screenshots/`, and the raw transcript, kept unchanged beside the text with the user's
edits. A `.transcript-pending` file marks audio that
still needs transcribing. A local SQLite index serves search and can be rebuilt from the folders.

## External services

The app uses none yet. The speech benchmark already downloads the model from Hugging Face. Planned:

| Service | Used for | Config |
|---|---|---|
| Hugging Face (`huggingface.co`, and its file host, today `us.aws.cdn.hf.co`) | Downloading the Parakeet model, through FluidAudio | none |
| GitHub Releases | Sparkle's appcast and app downloads | none |

## Flows

**Recording.** Record creates the folder and `capture.json`, then the microphone's buffers are
written to `recording.caf` as they arrive. CAF stays readable when the app dies; an unclosed `.m4a`
doesn't. Stop exports `audio.m4a`, adds the duration to `capture.json`, and deletes `recording.caf`
last.

**Recovery.** At launch, every folder that still has a `recording.caf` goes through the same export.
A file lock on `recording.caf` keeps a second copy of the app, such as a debug build, away from a
capture that is being recorded or saved. When the export fails, `recording.caf` stays and the next
launch tries again. A folder without any audio is listed and never removed: another copy of the app
may be about to record into it.

**Adding.** A note or file gets the recording's current time, or the end of a finished capture. A file
is first copied into `files/` under a hidden name, then renamed, so a copy that is cut off never looks
complete. Then `capture.md` and, last, `entries.json` are written.

Planned: transcript chunks.
