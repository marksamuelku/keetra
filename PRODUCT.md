# Keetra

<!--
The whole product on one page: what it is, who it's for, what it does and what it won't do.
Agents read this to judge whether a change fits. Update it in the same PR as any change to
user-facing behaviour, user types or scope. Big features get their own spec in docs/specs/.
-->

## What it is

Giving an AI coding agent good context is slow: people type long prompts, juggle loose screenshots
and voice memos, or use cloud apps that upload their screen and voice. Keetra is a macOS app that
records your voice, transcribes it on the Mac, and puts it in one timeline with your screenshots,
files and typed notes, ready to paste into Claude Code or Cursor as Markdown. It also works without
talking.

It is a capture-and-handoff tool, not a meeting note-taker. It is free and open source (MIT).

A one-page website says what it does and links to the download. Choosing the disk image also shows how to
get past macOS's warning the first time. The page has no analytics and loads nothing from other hosts.

## Who it's for

- **Developers, product builders and technical operators on macOS:** they work with AI coding
  agents every day and explain things faster by talking and showing than by typing. Many work on
  private code, or don't want another account or subscription.

## What it does

The v1 scope. Nothing here is built yet unless `ARCHITECTURE.md` lists it.

- Welcome a new person once, in a window with five screens: what they get, the Microphone and Screen
  Recording permissions, both optional, the speech model's download, the record hotkey on an animated
  keyboard that answers the real one, and the hotkeys and the HUD to try once the model is ready. The
  main window opens after it. Every screen can be skipped, and the download's screen opens Keetra to
  record while it runs. Help › Welcome to Keetra opens it again.
- Help with the Screen Recording permission: a panel on System Settings has a tile of Keetra to drag into
  its list, or from macOS 27.3 on says how to add Keetra with +, and a button back to Keetra.
- Show the speech model's status in the list only while it downloads or is prepared, or when that
  failed.
- Start and stop a capture from any app with a global hotkey, or from the HUD: a thin line at the edge
  of the screen that opens into a few buttons under the pointer. It can be dragged to any edge, stays
  there, and turns raspberry while recording.
- Copy the latest capture from any app with a global hotkey, ready to paste, whichever capture is open. It
  copies the text so far before the final transcript is done, and never an older capture in its place.
- Make a capture without recording, for notes, files and screenshots: from the File menu (⌘N) or the list,
  or with a global hotkey that takes a screenshot from any app into a new capture. It has no length and no
  timestamps. One that nothing was put into goes away by itself.
- Answer in the HUD, so a person never has to open Keetra: that the microphone is starting or recording,
  that a star or a screenshot was added and to which capture, what was copied, and why a hotkey did
  nothing. After Stop it follows the final transcript and then offers to copy the capture. Keetra never
  copies by itself.
- Copy a capture before its final transcript is done, or while files are still being added to it. The
  button then says "Copy text so far" or "Copy what's ready", and its tooltip names what is missing. What
  happens to one capture never changes the button of another.
- Say so when the microphone sends only silence for the first 10 seconds of a recording, name it, and
  open Sound settings. The recording goes on. A finished capture without speech says what to check.
- Keep running when the main window is closed, with the hotkeys, the HUD and a recording. The Dock icon
  and the HUD's Show open the window again. ⌘Q, the Dock's Quit and a log out quit Keetra.
- Ask before quitting loses audio that isn't transcribed yet: during a recording, and after it until
  its final pass is done or the capture is deleted. The text so far is kept either way. Installing an
  update asks the same.
- Record the microphone and transcribe it on the Mac with Parakeet, in English only. While recording,
  text appears in short chunks, a little behind the voice. When recording stops, a final pass over the
  whole recording replaces the chunks with a cleaner transcript.
- Record before the speech model has finished downloading: the audio waits in memory, and the
  transcript is filled in once the model is ready. Quitting before that loses the audio.
- Take region screenshots, drop in files, and type or paste notes during or after a recording. A note
  that isn't added yet stays with the capture it was typed in, also after a quit. The panel says that such
  a draft isn't in the Markdown.
- Star a moment to mark it as important.
- See everything in one timeline, in time order, or without a recording in the order it was added.
- Recognise a capture in the list by its first sentence and a line of what follows. Both are only for
  display: they aren't saved as a title, and copies and exports don't have them.
- Rename a capture from its row's menu or the File menu. The name takes the place of the first sentence,
  search finds it, and copies and exports have it as their title. An empty name brings the first sentence
  back.
- Open an earlier capture during a recording, and go back to the recording from its row at the top of
  the list or beside the note field. Notes, files, screenshots and stars still go to the recording, and
  the note field's panel says so.
- Open on the newest capture.
- Show a capture with a damaged file in the list, say what is wrong with it, and change nothing
  in it.
- Delete a capture from its row's menu or the File menu. After a confirmation its whole folder goes to the
  macOS Trash. Nothing in a capture is erased directly, and the capture being recorded can't be deleted.
- Search past captures from the list. A row found by its text shows that text. Opening it scrolls to the
  entry that matches best and marks the words. The capture that was open stays open when the search doesn't
  find it, and says so. While another copy of Keetra holds the search index, typing goes on and Keetra
  tries again a few times before it says what to do.
- Correct transcript text in place. The raw transcript is kept.
- Copy part of a capture: select text in a note, or in transcript text that can't be corrected yet, or
  right-click transcript text.
- Open a screenshot at full size and zoom in. Open an added file, or show it in Finder.
- Copy a capture as Markdown from anywhere in its timeline, export its folder, or show the folder in Finder.
- Reach the main actions from the menu bar: new capture (⌘N), record and stop, find (⌘F), copy as Markdown
  (⇧⌘C), export, rename and move to the Trash (⌘⌫). Keetra Help (⌘?) opens the website in the browser.
- Change settings in a Settings window (Keetra › Settings…, ⌘,): launch Keetra at login, and change,
  clear or put back each global hotkey, and choose whether to check for updates automatically.
- Update itself from GitHub Releases, when the person agrees. Keetra › Check for Updates… checks at once.
- Keep each capture as a plain folder on disk that any tool can read.

## What it won't do

- Summaries, action items or a notes drawer: agents work better with the raw timestamped
  transcript, screenshots and files.
- Accounts, payments, sync or hosted links: captures stay on the Mac.
- A Library or Projects sidebar: the list of captures and search are enough.
- Intel Macs, iOS, Windows or Linux: one audio and speech code path.

## Later

<!-- Product scope already decided for later. A request that matches a line here, or falls
outside the scope above, is filed as an issue labelled `later`; this list doesn't grow from it. -->

Right after v1, in this order:

- Computer audio, recorded beside the microphone and tagged in the timeline.
- Automatic screenshots when the screen changes.
- A local `keetra` CLI and MCP server, so Claude Code and Cursor can read captures directly.

After that:

- Opt-in auto-titling or light cleanup with a local LLM (Ollama). It always keeps the full raw
  transcript.
- A language picker, and Whisper for languages other than English, such as Tagalog.
- Docs site (agent-kit docs skill).

## Hard limits

<!-- Constraints no change may break: budget, hosting, compliance, platforms, data rules. This
section is their one home, and the review reads it: CLAUDE.md, DESIGN.md and specs point here
rather than restate a limit, so a changed limit changes in one place. -->

- **Privacy:** Keetra never uploads captures, has no accounts and sends no telemetry. Its only
  network use is downloading models and checking for updates with Sparkle against GitHub Releases.
  What the user copies or hands to an agent follows that agent's own provider, and product copy
  says so. Never claim that Keetra makes no network requests at all.
- **Raw data:** nothing Keetra does may replace or drop the raw transcript, which is the final
  pass's output. The user's edits are saved beside it. Live chunks are temporary.
- **Audio:** Keetra never writes a recording's audio to disk. It is in memory until the final pass
  has run, and then it is dropped.
- **Storage:** a capture's folder is the source of truth. The search index can be deleted and
  rebuilt from the folders. One exception: while Keetra is open, it keeps the newer notes and text it
  holds over an older `entries.json`. To restore a backup, quit Keetra first.
- **Platform:** Apple Silicon only, macOS 15 or later.
- **Budget:** $0. No paid Apple Developer account, so releases aren't notarized.
- **Distribution:** outside the Mac App Store: a Homebrew cask in `marksamuelku/tap`, a DMG and zip
  on GitHub Releases, and Sparkle updates. Every release is signed with the same self-signed
  certificate, because macOS ties Microphone and Screen Recording permission to the signature.
- **Language:** English only, for the app and for what it transcribes.
