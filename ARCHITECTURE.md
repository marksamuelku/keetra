# Architecture

<!--
How the system fits together, for an agent about to change it. Keep it to what the code
doesn't show at a glance. Update it in the same PR that adds, removes or moves a module,
service, data store, external dependency or data flow. Why a choice was made goes in
docs/decisions/, not here.
-->

## Overview

One native macOS app with no server. Today it is a skeleton: a window with an empty state.
The sections below say what is planned; the ticket that builds a part moves it into Parts.

## Parts

| Part | Where | Owns |
|---|---|---|
| App | `Keetra/` | The app's entry point and main window |
| App icon sources | `design/icon/` | The SVGs that `make icon` exports into `Keetra/Assets.xcassets` |
| Tests | `KeetraTests/` | Swift Testing tests, run inside the app |
| Speech benchmark | `Tools/SpeechBench/` | A separate Swift package that measures Parakeet through FluidAudio. `make bench` runs it; the app doesn't link it and CI doesn't build it |

## Data

Nothing is stored yet. Planned: one folder per capture under
`~/Library/Application Support/Keetra/Captures`, holding `capture.md`, `audio.m4a`, `screenshots/`,
`files/` and a small metadata JSON file. `capture.md` holds the text with the user's edits; the raw
transcript is kept unchanged beside it. A `.transcript-pending` file marks audio that still needs
transcribing. A local SQLite index serves search and can be rebuilt from the folders.

## External services

The app uses none yet. The speech benchmark already downloads the model from Hugging Face. Planned:

| Service | Used for | Config |
|---|---|---|
| Hugging Face (`huggingface.co`, and its file host, today `us.aws.cdn.hf.co`) | Downloading the Parakeet model, through FluidAudio | none |
| GitHub Releases | Sparkle's appcast and app downloads | none |

## Flows

None yet. The first to document is a recording: microphone, audio file, transcript chunks,
timeline.
