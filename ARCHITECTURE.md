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
| App | `Keetra/KeetraApp.swift`, `Keetra/MainView.swift` and the views it holds, `Keetra/CaptureCommands.swift`, `Keetra/CopyButton.swift`, `Keetra/UnreadableScreenshots.swift`, `Keetra/FilePanel.swift`, `Keetra/QuitQuestion.swift`, `Keetra/AlertCancelButton.swift` | The entry point, the two-pane window, the menu bar's commands, the copy button the window shares with the HUD, the file panels of Add files and Export folder, the question before a quit loses audio or text, and the Cancel button of the alerts that ask first |
| Theme | `Keetra/Theme.swift`, `Keetra/Fonts/` | `DESIGN.md`'s colour and type tokens, button styles, and the bundled Geist Sans and Geist Mono, release 1.10.0 of `vercel/geist-font` (OFL) |
| Capture model | `Keetra/CaptureModel.swift` | What the window shows: the recording's state, the list and the selection |
| Latest capture | `Keetra/LatestCapture.swift` | Which capture the copy hotkey takes, why it can't, and what the HUD says after it |
| Notices | `Keetra/Notices.swift`, `Keetra/ProblemNotice.swift` | Which notice shows, which ones wait behind it and what dismissing removes, and the notice's text and buttons |
| Capture store | `Keetra/CaptureStore.swift` | Reading, writing and exporting capture folders |
| Search | `Keetra/CaptureSearch.swift` | The query, its latest result, and trying again while the index is busy |
| Search index | `Keetra/SearchIndex.swift` | The SQLite full-text index the list's search reads, and replacing it when it is damaged. An actor with a thread of its own |
| Search words | `Keetra/SearchWords.swift` | Finding the searched words in one capture's entries, for the marks, the scroll and the row's preview |
| Entries | `Keetra/Entry.swift` | What a timeline entry is, and turning a capture into Markdown |
| File drops | `Keetra/FileDropTarget.swift` | Files dropped anywhere on the window |
| HUD | `Keetra/HUD.swift`, `Keetra/HUDFeedback.swift`, `Keetra/HUDPanel.swift`, `Keetra/HUDPosition.swift` | The line and its capsule, in a panel that never takes the focus and shows on every Space. A second panel beside it holds its messages and the live text. `HUDFeedback.swift` decides what the messages say |
| Permissions | `Keetra/Permission.swift`, `Keetra/PermissionHelper.swift` | Reading the Microphone and Screen Recording permissions, opening their System Settings pages, and the panel that helps the person add Keetra to the list |
| Hotkeys | `Keetra/GlobalHotkeys.swift`, `Keetra/Hotkey.swift` | Registering the global hotkeys through Carbon, changing and saving them, and finding clashes with other apps and the Mac's own shortcuts |
| Settings | `Keetra/SettingsView.swift`, `Keetra/HotkeySettings.swift` | The Settings window: launch at login through `SMAppService`, whose state is read from the system and not stored, and the hotkey recorder |
| Updates | `Keetra/Updates.swift` | The menu item and the setting for Sparkle, whose own windows show an update. `AppDelegate` holds the updater and starts it, except in a Debug build |
| Welcome window | `Keetra/WelcomeView.swift`, `Keetra/DrawnKeyboard.swift` | The Welcome, Permissions, Get Parakeet, record hotkey and Try It screens, and when they show. `DrawnKeyboard.swift` draws the keyboard and presses its keys |
| Recorder | `Keetra/MicrophoneRecorder.swift`, `Keetra/RecordedAudio.swift` | The microphone, and holding its audio in memory |
| Speech model | `Keetra/SpeechModel.swift`, `Keetra/Parakeet.swift` | When Parakeet is downloaded, loaded and unloaded, and running it through FluidAudio |
| Transcript | `Keetra/Transcript.swift` | Grouping words into timeline entries |
| App icon sources | `design/icon/` | The SVGs that `make icon` exports into `Keetra/Assets.xcassets` |
| Website | `site/` | The one-page website: static files with no build step, holding their own copies of the fonts and icon because only this folder is published. `.github/workflows/pages.yml` publishes it to GitHub Pages when a person runs it. `design/website/` is the design it started from; the published page has moved on from it in the navbar, the install section and the first-launch steps |
| Releases | `.github/workflows/release.yml`, `.github/keetra.rb`, `design/dmg/` | Building, signing and publishing a pushed version tag, the Homebrew cask, and the disk image's window. `docs/releasing.md` says how to cut one |
| Tests | `KeetraTests/` | Swift Testing tests, run inside the app |
| Speech benchmark | `Tools/SpeechBench/` | A separate Swift package that measures Parakeet through FluidAudio. `make bench` runs it; the app links FluidAudio but not this package and CI doesn't build it |

## Data

One folder per capture under `~/Library/Application Support/Keetra/Captures`, named by its start
time. The list is read from these folders; nothing else stores it.

| File | Holds |
|---|---|
| `capture.json` | `startedAt`, `duration` in seconds once the recording has stopped, `name` once the person has given one (`docs/decisions/0015-capture-names.md`), and `hasRecording`, which is `false` in a capture without a recording and missing in any other (`docs/decisions/0023-captures-without-a-recording.md`) |
| `entries.json` | The timeline's entries in time order. Missing until the first one is added or the recording stops |
| `capture.md` | The same entries as Markdown, with paths relative to the folder. Written from `entries.json` and never read back (`docs/decisions/0003-entries-in-json.md`) |
| `transcript.json` | The raw transcript: the final pass's entries, in the same format. Never changed after it is written |
| `.transcript.json` | The whole timeline with the final transcript, from the start of its save until `entries.json` and `transcript.json` hold it |
| `.note-draft.txt` | The note that wasn't added yet when Keetra quit. Not in an export |
| `files/` | Copies of the files the person added |
| `screenshots/` | Region screenshots, as PNG |

A folder without `capture.json` isn't listed. When `capture.json` or `entries.json` can't be read,
or `entries.json` is missing beside a `capture.md`, the capture is listed as damaged, and nothing in
it can be added or changed
(`docs/decisions/0009-damaged-captures-stay-listed.md`).

Captures from before 2026-12-21 can also hold `audio.m4a`, `recording.caf` or `.transcript-pending`.
Keetra leaves them as they are and doesn't read them.

The speech model is in `~/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v2`, the
folder that apps with FluidAudio share, or under the same name in `Keetra/Models`
(`docs/decisions/0019-english-parakeet-in-the-shared-folder.md`). The user default `parakeetV2Prepared`
says that macOS has prepared the model for Keetra.

A hotkey the person changed or cleared is in the app's user defaults, one key each. One with its
default keys isn't saved. When a new version's default has keys that another hotkey was given, the new one
is saved as cleared at launch.

The HUD's edge and its place along it are in the app's user defaults as `hud.position`, once the person
has dragged it.

The Settings tab that was open last is there as `settings.pane`. The notice about taken hotkeys sets it.

Sparkle keeps its settings in the app's user defaults too: whether to check for updates, and when it
last did. A Debug or QA build has its own bundle ID, and so its own defaults.

Once the Welcome window is finished, skipped or closed, or a launch finds captures, the app's user
defaults hold `welcomeCompleted`.

The search index is `~/Library/Application Support/Keetra/Search.sqlite`: one FTS5 row per capture,
holding its name, transcript text, typed notes and file names. It holds nothing the folders don't, so it
can be deleted at any time (`docs/decisions/0007-search-index.md`). A capture deleted in Keetra is
erased from it right after, and one deleted in Finder when the next recording stops, or at the next
launch.

## External services

| Service | Used for | Config |
|---|---|---|
| Hugging Face (`huggingface.co`, and its file host, today `us.aws.cdn.hf.co`) | Downloading the Parakeet model, through FluidAudio. The app does it at launch when no app has put the model on disk, and again if a load finds it damaged | none |
| GitHub Releases (`github.com`, and its file host) | Sparkle's appcast, read once a day if the person allows it or when they choose Check for Updates…, and the update they choose to install | `SUFeedURL` and `SUPublicEDKey` in `project.yml` |

## Flows

**First launch.** `AppDelegate` starts the model's download and reads the captures, whichever window
opens. Before SwiftUI opens the first window, `AppDelegate` looks for capture folders. When there are
none, the captures folder isn't unreadable, and `welcomeCompleted` isn't set, only the Welcome window
opens. The main window opens when it closes, and a recording goes on. Quitting while the Welcome window is
open doesn't complete it, because macOS can quit and reopen Keetra after a Screen Recording grant.

**Without a window.** Closing the main window leaves Keetra running
(`docs/decisions/0021-running-without-a-window.md`). `CaptureModel` belongs to `AppDelegate` and holds the
selection, the recording and the unsent notes, so the window that opens next shows the same. A click on the
Dock icon and the HUD's Show open it. A launch always opens it, with the newest capture.

**Recording.** Record starts the microphone, and creates the folder and `capture.json` once the first
audio has arrived, so a quit before that leaves nothing. The microphone's buffers are converted to
16 kHz mono and kept in memory (`RecordedAudio`), about 230 MB an hour. No audio is written to disk
(`docs/decisions/0008-audio-stays-in-memory.md`). Stop adds the duration to
`capture.json`, saves the live text again and hands the samples to the final pass. When Stop can't
save, the final pass saves the duration, and an added entry, an export or a quit before that tries both
again.

**A capture without a recording.** New Capture makes the folder at once, with `hasRecording` as `false`.
Everything that adds to a finished capture then works on it. The screenshot in a new capture makes the
folder only once there is an image, so Escape leaves nothing. Each time the selection changes, the main
window closes or Keetra quits, `CaptureModel` deletes the folders of captures without a recording, a name,
an entry or a draft, except the open one. It does so only for captures that it made since the launch:
another running copy of Keetra can have an older one open. An open name field, a file being copied and a
screenshot being taken keep a capture too, so it looks again when one of those ends. The store checks each
folder first, and keeps one that holds anything this launch didn't put there, also a name in
`capture.json` or text in `capture.md` that another app wrote, or a draft that another copy saved. When
the last read of the captures folder failed, a new capture first reads it again, or it would be alone in
the list.

**After a crash.** `entries.json` holds the live text, notes and files saved so far, and
`capture.json` has no duration. The next launch lists the capture like any other. The only thing it
repairs is a final transcript that was saved halfway: the entries in `.transcript.json` are put in
the timeline, with the notes and stars that a restored `entries.json` misses. In a damaged capture
it waits for the first launch after a repair. A quit during a recording saves the live text and the
duration first.

**Adding.** A note or file gets the recording's current time, or the end of a finished capture. Without a
recording that is always 0, and entries stay in the order in which they were added. A file
is first copied into the hidden `.copying/` folder beside the captures, then moved into `files/`, so a
copy cut off by a quit or a crash never looks complete and never ends up in an export. The next launch
deletes it once the captures are listed, unless a file lock shows that another copy of the app is
still copying. On a drive that refuses file locks, files are added without one, and a copy that was cut
off stays. Then `capture.md` and, last, `entries.json` are written.

`CaptureModel` knows which capture each batch of files goes to, so the copy button, Export folder, the
composer and Move to Trash of any other capture don't wait for it.

**Unsent notes.** `CaptureModel` holds the text in the composer for each capture. A quit writes it to
`.note-draft.txt` in the capture's folder, also when Finder renamed that folder since the last Stop.
Adding the note deletes the file at once, and clearing the text deletes it at the next quit. Move to Trash
writes it first, so Put Back in Finder returns the note too. A crash loses what was typed since the launch.

**Silent microphone.** When a recording's first 10 seconds have no sound above -80 dB, a notice names the
input. The first sound above that removes it. The input levels can't tell: they are 0 below -50 dB, and so
in a quiet room too. A microphone that goes silent later isn't noticed.

**Live text.** While recording, `Parakeet` reads `RecordedAudio` as it grows and FluidAudio
transcribes it in 3-second chunks. It starts from the beginning, so speech from before the model was
loaded isn't lost. Every update of the chunks is saved in `entries.json`.

**Screenshot.** The time is read when the person asks, before the selection. macOS's
`screencapture -i` writes the region to a temporary folder; Escape writes nothing, and nothing is
added. The image is then copied into `screenshots/` like a file. Without Screen Recording
permission, a press shows a notice and opens its System Settings page, with the permission helper
on it.

**Copying from any app.** The copy hotkey takes the capture with the newest start and asks
`CaptureModel.markdown(of:)` for the text, as the copy button does. So it also saves an open name or
correction first, and one that can't be saved stops the copy. During a recording, and after Stop until
there is text, it refuses instead of taking an older capture.

**HUD.** The panel is as small as what it shows, and grows when the pointer enters it, so everything
around it stays clickable. It tells a drag from a click before its buttons get the events: after 4 pt,
the button under the pointer is let go without being pressed. It moves to the display that holds the
pointer when another app comes to the front, on a hotkey, and when the displays change. `CaptureModel`
remembers the capture that the last Stop ended until the HUD's offer to copy it is dismissed or has run
out, or a recording starts.

**Permissions.** Keetra reads a refused permission again each time it becomes active, and drops the
notice once the permission is granted. The permission helper reads it every second while it is open,
and the Welcome window's Permissions screen reads both every second.

**Final pass.** `CaptureModel` holds the samples of every stopped recording until they are
transcribed, newest first: after Stop, when a recording starts (it loads the model), and when a
person retries. The timeline with the transcript is written to `.transcript.json` first, then
`capture.md` and `entries.json`, where the new entries replace the chunks. Then `transcript.json` is
written, `.transcript.json` is deleted, and the samples are dropped. When `entries.json` is damaged,
`.transcript.json` is still written, so a quit keeps the transcript and the notes. Without a model,
or when the pass fails, the samples and the chunks stay until Keetra quits. While samples wait,
quitting asks first. The question also says when Stop couldn't save the live
text.

**Repairs.** The files of a capture that waits for its final pass are checked again when Keetra
becomes active and when a person retries, also without a model. Once damaged files can be read, or a
folder that couldn't be written to can be, the live text and duration are saved again. When the capture's folder was deleted, its samples are
dropped and quitting no longer asks about it. When it was only renamed, or when the whole captures
folder can't be read or was moved away, they are kept
(`docs/decisions/0013-repairs-are-noticed-while-open.md`). A restored `entries.json` can be older than
what Keetra holds, so every save also writes the notes, files, screenshots, stars and transcript text
in memory that the file misses, and a quit saves the waiting captures again
(`docs/decisions/0018-keetra-wins-over-an-older-file-while-open.md`).

**Unsaved text.** When live text, Stop or a repair can't be saved, a notice says so. A newer notice
goes in front of it, and it comes back after that one until the capture is saved or gone. Once the
person dismisses it, it stays away for that capture. Quitting still asks.

**Renamed folders.** Stop looks for the folders of the listed captures. One that was renamed in Finder
is found by its file number and listed under its new name, and one that was deleted leaves the list.
A capture that waits for its final pass keeps its old name, so that the folder can be renamed back. When
the folder of a finished capture has that name, the waiting one moves to its own folder's new name
instead, and its pass runs again. When the folder that took the name belongs to another capture that
also waits, both keep their old names until the folders are renamed back. Until the next Stop, nothing
is written to a folder that now holds another capture, and a notice asks for the old names, also when
that stops a final pass. The start in `capture.json` tells the captures apart. When it can't be read, Move
to Trash and Export folder refuse a folder with another file number. A save goes on, because a folder
restored from a backup has another number too.

**Correcting.** Once the final pass is done, a person can change a transcript entry's text. The new
text replaces that entry's text in `entries.json`, and `capture.md` is written again; the time stays.
`transcript.json` doesn't change, and putting an entry back copies its text from there, matched by
time. Until the pass is done the text can't be changed, because the pass would replace it.
When Keetra quits before the pass, the capture has no `transcript.json`, and its live text stays
read-only.
The open correction is held in `CaptureModel`, not in the view. It is saved when the person clicks
elsewhere, opens another capture, starts another action, copies, exports or quits. When saving
fails it stays open: quitting asks first, and the window shows it again when it was closed meanwhile.
Closing the window saves it too. No other line can be
corrected until it is saved or cancelled. Its notice waits behind any other one. When it stops
something the person asked for, such as a copy, an export, a quit or another correction, its notice comes to the
front and the other one waits. When the list
changes and its capture is damaged or gone, it is closed without saving, with a notice that can copy
the text the person typed. That notice waits behind others, and goes only when it is dismissed. Quitting
before that asks first, and brings the notice to the front.

**Exporting.** The folder is copied as it is on disk. A final pass waits until the copy is done. When
another change is saved during the copy and makes it fail, the copy starts again.

**Renaming.** The name goes into `capture.json`, and `capture.md` is written again with the name as its
title. The folder's own name, `entries.json` and `transcript.json` keep their content. The open name
field is held in `CaptureModel`, like a correction, so a click elsewhere and a quit can save it. A name
that can't be saved is kept in memory, and is in the field the next time it opens.

**Deleting.** The capture's folder is moved to the Trash in one step, once no export runs and no files
are being copied into it, because a folder that moves would cut the copy off. Then its open correction
is dropped without saving, the samples it still has for a final pass are let go, and it leaves the list
and the search index. A pass that is running ends without saving. When the move fails, nothing else
changes.

**Times.** Every entry counts from the moment the microphone runs. Notes and files take the length
of the audio so far, and transcript text its place in that audio, so both skip the time no audio
arrives, such as while the Mac sleeps. The recording timer shows the length of the audio too.
`capture.json`'s `startedAt` is when the person pressed Record, which can be seconds earlier.

**Updates.** Sparkle reads the latest release's `appcast.xml`, checks the zip against `SUPublicEDKey`
and the running copy's signature, and asks the app to quit with an ordinary quit event. So an update asks
the same question as a quit before a recording, or audio that waits for its transcript, is lost. When the
person cancels, the update waits and is installed after the next quit, and Keetra opens again
(`docs/decisions/0016-releases-follow-slashie.md`).

**The quit question.** The app delegate asks in a panel of its own, for a log out too. SwiftUI's own
dialog belongs to a window, which can be closed, hidden, on another Space or under a file panel. When
nothing is at risk any more, the panel closes unanswered: a quit the person asked for is cancelled, and a
log out goes on. The file panels of Add files and Export folder are AppKit's, not SwiftUI's `fileImporter`:
that one closes when a recording starts or stops, and still counts as open.

**Search.** `CaptureSearch` runs one task at a time against the index, off the main thread
(`docs/decisions/0022-search-off-the-main-thread.md`). Each run brings the index in line with the list,
writing only the captures whose text changed, and then runs the query. After a key typed or a list changed
meanwhile, the task runs again with the latest of both. The answer to an older query is dropped. One that
only misses the latest list is shown, because files being added change the list again and again. Each
answer names the captures it covers, and a newer one counts as found until the next answer. A busy
index is tried 4 times, each waiting up to 1 second for the lock. Until an answer comes, the list, its
previews and the scroll keep to the last query that was answered. SQLite checks the whole file when
it opens. A damaged one is deleted, made again and filled from the list in memory, but not one that a
second copy of Keetra has locked or replaced (`docs/decisions/0014-search-index-check.md`). A failed
search is part of the search result, shown under the search field, not a notice.
The index only says which captures match. Where the words are in one is found again in memory, by
`SearchWords`, which has to split and compare words as the index's tokenizer does.

**Menu bar.** The main window publishes its search field, and the open capture with what its header can do,
as focused values. The commands read those, so they are off while another window is in front.

**Model files.** Without a complete model in its own folder or the shared one, Keetra copies the shared
one that has FluidAudio's older name into its own folder, and reads it there. When there is none, or no
model loads, it downloads one into its own folder and moves it to the shared folder once it is whole. A
download that can't be moved, such as to another disk, is read where it is. A shared model that doesn't
load stays until a whole one can replace it; one in Keetra's own folder is deleted. macOS prepares the
model for each app, which takes about 20 seconds, and a quit can cut that off. So until the first load has
succeeded, Keetra loads a model on disk at launch and shows that it is being prepared.

**Model memory.** `SpeechModel` loads Parakeet for the first user, a recording or a final pass, and
unloads it 5 minutes after the last one ends.
