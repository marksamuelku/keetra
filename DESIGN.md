---
name: Keetra
description: Lagoon in light appearance and Charcoal Lagoon in dark appearance
colors:
  primary: "#00685F"
  on-primary: "#FFFFFF"
  primary-container: "#CFE9E3"
  on-primary-container: "#00685F"
  surface: "#F3F8F7"
  surface-card: "#FCFEFD"
  surface-sidebar: "#ECF4F2"
  surface-note: "#E6F5F1"
  on-surface: "#162B2A"
  on-surface-muted: "#485F5E"
  outline: "#D3E2DF"
  outline-strong: "#708884"
  recording: "#C12159"
  icon-back-paper: "#B9DCC8"
  pending: "#5259AE"
  pending-container: "#EEF0FF"
  on-pending-container: "#353D85"
  dark-primary: "#68DCC6"
  dark-on-primary: "#141416"
  dark-primary-container: "#1E4442"
  dark-on-primary-container: "#68DCC6"
  dark-surface: "#27272A"
  dark-surface-card: "#1C1C1E"
  dark-surface-sidebar: "#141416"
  dark-surface-note: "#203433"
  dark-on-surface: "#F4F4F5"
  dark-on-surface-muted: "#B8B8BF"
  dark-outline: "#363639"
  dark-outline-strong: "#77777F"
  dark-recording: "#FF749F"
  dark-pending: "#B7B4FF"
  dark-pending-container: "#2B2944"
  dark-on-pending-container: "#E0DFFF"
typography:
  headline-lg:
    fontFamily: "Geist Sans"
    fontSize: "25px"
    fontWeight: 600
    lineHeight: "32px"
  wordmark:
    fontFamily: "Geist Sans"
    fontSize: "22px"
    fontWeight: 600
    lineHeight: "28px"
  title:
    fontFamily: "Geist Sans"
    fontSize: "14px"
    fontWeight: 600
    lineHeight: "20px"
  body:
    fontFamily: "Geist Sans"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: "22px"
  body-sm:
    fontFamily: "Geist Sans"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: "19px"
  action:
    fontFamily: "Geist Sans"
    fontSize: "13px"
    fontWeight: 500
    lineHeight: "18px"
  label:
    fontFamily: "Geist Sans"
    fontSize: "12px"
    fontWeight: 500
    lineHeight: "16px"
  mono:
    fontFamily: "Geist Mono"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: "16px"
rounded:
  sm: "4px"
  md: "8px"
  control: "10px"
  lg: "14px"
  full: "9999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "16px"
  lg: "24px"
  xl: "32px"
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.control}"
    padding: "8px 14px"
  button-record:
    backgroundColor: "{colors.surface-card}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.control}"
    padding: "10px 15px"
  capture-row-selected:
    backgroundColor: "{colors.primary-container}"
    textColor: "{colors.on-primary-container}"
    rounded: "{rounded.control}"
    padding: "10px 11px"
---

<!--
Follows the DESIGN.md format spec at
https://raw.githubusercontent.com/google-labs-code/design.md/main/docs/spec.md
Keep the section order. The frontmatter defines target tokens. Size numbers map to macOS points.
-->

## Overview

Keetra follows the Mac’s appearance. Lagoon uses a pale mint list and a near-white timeline.
Charcoal Lagoon uses neutral dark greys. Teal draws attention to the selected capture and the
next action. Raspberry shows where to start or stop a recording and how loud it is.

The [implementation plan](docs/specs/lagoon.md) links the six reference images. Use the tokens
above for exact colours and type. The mockups use sample captures. Keep native window chrome,
menus, focus rings and system dialogs. Keep the app icon and the scope in [PRODUCT.md](PRODUCT.md).
There is no palette picker.

## Colors

Use sRGB and resolve each role with its `dark-` counterpart when the appearance changes.
The app icon keeps its existing colours. System controls and people’s screenshots retain theirs.

| Role | Where it goes |
|---|---|
| `surface-sidebar` | Capture list and its footer |
| `surface-card` | Timeline canvas, search field, sidebar Record button and opaque HUD |
| `surface` | Composer, file chips, the hover fill of transcript text, inset controls and auxiliary panels |
| `surface-note` | Typed notes |
| `on-surface`, `on-surface-muted` | Main text, then metadata, previews and prompts |
| `primary`, `on-primary` | Filled primary action and its label. Also use primary for the mark, stars, “Ready” and “Granted” in the Welcome window, the line under words that a search found, and the newest live chunk |
| `primary-container`, `on-primary-container` | Selected row background and heading, and the background of words that a search found. Keep secondary text muted |
| `outline`, `outline-strong` | Hairline separators and stronger control boundaries |
| `recording` | Record dot, live indicator, Stop square and input levels only |
| `pending`, `pending-container`, `on-pending-container` | Indigo progress, notice background and notice text |
| `icon-back-paper` | Back sheet of the app icon in both appearances |

Keep orange and amber out of Keetra’s controls, including download and retry states. Use shape,
text or an accessible state alongside colour. Check 4.5:1 contrast for text and 3:1 for essential
graphics against their actual backgrounds. Keep the macOS keyboard focus indicator.

## Typography

- Bundle Geist Sans and Geist Mono locally. Use `headline-lg` for the capture heading and screen
  headings, `wordmark` for Keetra, `title` for row headings and Record or Stop.
- Use `body` for transcript text, its editor and typed notes. Match the editor’s measure and line
  spacing to the displayed text. The line height includes the font’s own metrics.
- Use `body-sm` for previews, supporting copy and the HUD excerpt, `action` for toolbar and primary
  actions, and `label` for day groups and metadata.
- Use `mono` for timestamps, durations, filenames and the model's progress. The timer can use 13 pt.
  Use tabular digits for clocks and timers. Keep the system font for SF Symbols and system
  monospaced glyphs for key combinations such as ⌃⌥T.

## Layout

- Default window 1200 × 800 pt. The capture list takes 312 pt, followed by a 1 pt divider and the
  timeline. Keep the existing minimum usable size of 681 × 400 pt by letting the list shrink to
  280 pt before the detail pane reaches its 400 pt minimum.
- The list starts with the 18 pt Keetra mark and wordmark, with the “New capture” icon button at the
  trailing end of their row, then “Search captures”. Group captures by day. Keep Record at the foot,
  and hide it while recording. The speech model's status shows above it only while the model
  downloads, while macOS prepares a downloaded model, and after a failed download, with “Try again”.
  With neither, the foot and its divider go away.
- In the detail pane, inset the header and composer by about 34 pt. A saved capture shows its
  heading above the date, time and known duration. Export folder is secondary. Copy as Markdown
  is the filled primary action. Stack actions below the heading when needed. A live capture
  shows “Recording” and its start time in place of the saved heading and actions.
- When a saved capture scrolls so far that the window's top edge, or the lower edge of a notice
  above the timeline, cuts its header, one compact row takes the header's place at the top of the
  timeline: the heading on one line in `title`, and the copy button. So the name and one whole copy
  button are in view at every scroll position. What is left of the full header is then hidden, also
  from VoiceOver and the Tab key, and leaves its space empty, so the text doesn't move. The row is
  49 pt high on `surface-card`, with a hairline under it, and lies over the timeline. Export folder
  stays in the full header and the File menu. What a search scrolls to stops 12 pt below the row. A
  live recording never shows the row.
- Separate the heading from the entries with a hairline. At default size, inset entries 52 pt,
  leave 16 pt between them and reserve 64 pt on the left for timestamps. Cap transcript lines
  at 636 pt. Let hour-long timestamps fit. Reduce insets to 16 pt in a narrow pane. A capture without a
  recording has no timestamps, and no room for them.
- Pin the composer below the scrolling timeline. Keep Stop reachable at minimum size. Wrap
  attachment actions onto another line before hiding labels. Let notices and long text wrap.

## Elevation & Depth

Flat inside windows. Use borders and surface colours for separation. Only the HUD and sheets
cast a shadow. The HUD is opaque and has no glass blur.

## Shapes

Use `sm` for list thumbnails, `md` for fields, inline screenshots and file chips, `control` for
buttons, rows and typed notes, and `lg` for the composer and panels. Reserve `full` for the HUD,
its inset buttons, the recording bar’s Stop button and the hotkey recorder.
Use SF Symbols at regular or medium weight.

## Icon and mark

Both show "Paper stack": a voice note with three level bars, on top of another paper.

- **App icon:** the full-colour moss tile. Use it where the app stands for itself outside its own
  interface: Finder, the Dock, the app switcher, the README, a release page. Don't recolour it or
  redraw it inside the interface.
- **Keetra mark:** the one-colour drawing, `KeetraMark` in the asset catalog. Use it inside the app,
  such as beside the wordmark. It is a template image, so it takes the foreground colour: `on-surface`
  by default, `primary` for emphasis, never `recording`. Draw it at 18 pt or a multiple, so its
  edges stay sharp.
- In the 16 pt slot (16 and 32 px) and the 32 pt slot at 1x (32 px), the app icon uses simplified
  drawings with upright sheets. Every other slot uses the full drawing.
- macOS resamples a tile that doesn't fit its slot, which blurs the bars. The tile is 14 pt wide in
  the 16 pt slot, 26 pt in the 32 pt slot (1x and 2x), 104 pt in the 128 pt slot, and 824/1024 of
  the 256 and 512 pt slots. `app-icon-128.svg` draws the 128 pt slot and the 32 pt slot at 2x;
  `app-icon-32.svg` draws the 32 pt slot only at 1x, so change the two together. The sources are in
  `design/icon/`; `make icon` exports every size again.

## Components

- **HUD, at rest:** a line 56 pt long and 5 pt thick at an edge of the screen, with no buttons, text or
  icon. Idle, it is `surface-card` with an `outline-strong` border. While recording, it is filled with
  `recording` and its opacity pulses slowly. Reduce Motion stops the pulse. The pointer has at least
  19 pt across the line to land on.
- **HUD, open:** hovering or clicking the line opens a small capsule in its place, about 38 pt thick.
  It closes when the pointer leaves, unless a message is beside it. Idle, it holds Record and
  Screenshot. While recording, it holds Stop, levels, the timer, a divider, Star and Screenshot. The
  buttons are icons with tooltips, which name the configured hotkey while it works. The latest transcript text shows in a small panel beside the capsule,
  on the side away from the screen's edge, and only while the capsule is open. In the vertical capsule
  the timer is 11 pt, and the seconds of an hour-long time go on a second line.
- **HUD, position:** the person drags the line or the capsule. On release it moves to the nearest edge
  of that display. It is vertical at the left and right edges, and horizontal at the top and bottom.
  It keeps its edge and its place along it on every display and after a relaunch. It starts at the
  bottom centre. Keep the HUD and its messages out of screenshots.
- **HUD, messages:** each opens the capsule and shows beside it in a capsule of its own: a symbol, one
  line in `title`, then its buttons. VoiceOver announces each one, and none takes the focus.
  - What happened, for 2 seconds, without buttons: "Recording", "Starred", "Screenshot added". Without a
    recording, a screenshot names its capture: "Screenshot added to “Checkout bug”", with at most 40
    characters of the heading. A hotkey that can't act says why, such as "Start recording to star a
    moment".
  - Copy latest capture names the capture too: "Copied “Checkout bug”". While something is missing it says
    "Copied the text so far" or "Copied what's ready", as the copy button would. Its symbol is the check
    mark that the copy button's “Copied” has. When it can't copy, it beeps and says why, such as "Stop the
    recording to copy it".
  - A message about what happened takes the place of the one after Stop, which then comes back.
  - The microphone starting: a spinner and "Starting the microphone…".
  - After Stop: a spinner and the pending banner's text, with the copy button once there is text. Then a
    check mark and "Your transcript is ready", with the copy button. Without speech, an info symbol
    and "Keetra heard no words in this recording". After a failure, a warning triangle, and "Show"
    opens the capture. It closes on the X, when a recording starts, or 10 seconds after the transcript
    is done, counted from when the pointer leaves it.
  - A problem: a warning triangle, an `outline-strong` border, and "Show", until it is dismissed.
- **Silent microphone:** "No sound from “MacBook Pro Microphone”" with "Open Sound Settings" as its
  `button-primary`, in the window and on the HUD. It goes away once sound arrives.
- **Hotkeys taken:** the notice has "Open Hotkey Settings" as its `button-primary`. The Record button and
  the tooltips leave out a hotkey that doesn't work.
- **Hover and press:** a button, capture row, file chip or screenshot answers the pointer. Its fill moves
  towards the colour of its text, by 8% under the pointer and by 15% while pressed. That makes
  `button-primary` lighter in light appearance and darker in dark. Any stronger, muted text on a pressed
  row has less than 4.5:1. The change fades in 0.12 s, a press shows at once, and nothing moves or scales.
  A button that is off doesn't react. On a screenshot, the tint is `outline-strong` with a 2 pt border in
  the same colour, which shows on light and on dark pictures.
- **Capture row:** a one-line heading, one line of preview when available, then start time,
  duration and a star if any entry is starred. Without a recording there is only the start time, and
  “Unknown length” is for a recording that was cut off. Show the first screenshot at up to 44 pt wide on
  the right. Prefer about 79 pt per full row. Use a filled selection without a coloured left edge.
  The hover fill has the selection's shape, and never shows on two rows or on the selected one. The
  pointer is a hand, except while the row's name is being edited. Day groups don't react.
  During a search, the preview is the text that matches, from a little before the words.
  While Move to Trash waits for a copy or an export, a spinner and “Goes to Trash after the copy” take
  the place of the time and duration.
- **Copy button:** the same in the header, the compact row, the Edit menu and the HUD's message. It says
  what a copy holds now, for its own capture only:
  - “Copy what's ready” while files are being added, also when the final transcript isn't done.
  - “Copy text so far” when only the final transcript isn't done.
  - “Copy as Markdown” when nothing is missing.

  Its tooltip and accessibility hint name what is missing: the files still being added, the final
  transcript, or both. With nothing missing they say “Files and screenshots are pasted as paths on this
  Mac.” It reads “Copied” for 2 seconds, with a check mark in place of its symbol, only when the
  clipboard took the text, and stops at once when a copy would now hold something else. It keeps its
  width meanwhile, as Export folder does, so the heading beside it doesn't wrap anew and the timeline
  stays still.
- **Capture heading:** the name the person gave the capture. Without one, use the first sentence of the
  first nonblank transcript entry or typed note in timeline order, and fall back to “Untitled capture”
  when there is no text. Use the remaining text for the preview, then the next nonblank text entry if
  needed. With a name, the preview starts at the first text. Collapse whitespace for display. The row
  and detail share this. Only a name the person typed is saved, searched, copied and exported.
- **Capture menu:** right-clicking a row shows “Rename…”, “Show in Finder” and “Move to Trash…”. Rename
  edits the heading in the row: Return or a click elsewhere saves, Escape cancels, and an empty name
  brings back the automatic heading. Move to Trash asks first, names the capture and says that its screenshots and
  files go with it. Return and Escape cancel. The live row has only “Show in Finder”.
- **New capture:** the list's icon button is a plus, with “New capture (⌘N)” as its tooltip. The new capture
  opens with the cursor in the note field, and “Type a note, add files or take a screenshot.” in place of
  the timeline until something is added. It is off while a recording starts, runs or is saved. With no
  captures at all, the pane has a “New capture” button in `button-record`, under a line that also offers
  Record.
- **Menu bar:** File has “New Capture” (⌘N), Record or Stop, “Export Folder…”, “Rename…” and “Move to
  Trash…” (⌘⌫). Edit has “Copy as Markdown” (⇧⌘C), which changes its name with the button, and “Find”
  (⌘F), which goes to the search field. They act on the open capture. Each is off when it can't act. All
  but New Capture, Record and Stop are off while another window is in front, the main window is closed or
  the screenshot viewer is open. New Capture also opens the main window, so besides a recording only the
  screenshot viewer and a file panel turn it off. In a text field, ⌘⌫ deletes text. “Keetra Help” (⌘?)
  opens the website.
- **Words found by a search:** `primary-container` behind them and a line in `primary` under them, in
  transcript text, typed notes and file names. A file name that was found shows in full. The timeline
  scrolls to the first entry with all the words, or else to the first with the most of those that the
  name doesn't have. When only the name has them all, nothing scrolls and the row keeps its usual
  preview. A capture that the search doesn't find stays open where it is, with its draft, and says
  “Outside search results” in `label`, muted: 4 pt under the full header's buttons, where it takes no
  room from the heading and the text doesn't move, and beside the compact row's heading. In a narrow
  pane's compact row it goes under the heading.
- **Live row:** show “Recording”, a dot and elapsed time above the saved captures. Choosing it
  returns to the live timeline. A saved capture can still be viewed while recording. Additions
  continue to go to the recording. Replace the live row with the saved result when available.
- **Composer, idle:** put “Type or paste a note” above Screenshot and Add files inside one panel.
  Add note is at the trailing end, and off while the draft is blank. The draft belongs to its capture:
  another capture shows its own, and a draft is still there after the window closes and after a quit.
  While the open capture's draft isn't blank, “Draft · Add note to include it in Markdown” shows beside
  Add note, or above the buttons when it doesn't fit. Keetra never adds a draft by itself.
- **Composer, recording:** Stop, levels and elapsed time lead. Star, Screenshot, Add files and
  Text follow. Text opens the note field above the controls. Keep the draft through Stop.
- **Composer, another capture open while recording:** a line at the top says “Adding to the live
  recording”, with a “Return to recording” button. The note field's prompt is then “Note for the live
  recording”, and VoiceOver hears “for the live recording” with the field, Star, Screenshot and Add files.
  The line goes away once the recording itself is open. Stop stays in view at the minimum window size,
  also with an eight-line draft.
- **Damaged capture:** its row says "Damaged" with a warning triangle in place of the length. Opened,
  a bordered `lg` card on `surface` above the timeline says which file can't be read and what to do,
  with "Show in Finder". There is no composer, and the transcript text can't be edited.
- **Capture without speech:** in place of the transcript, "Keetra heard no words in this recording" and
  what to check in Sound settings. When a quit came before the transcript was made, it says that.
- **Closed correction:** when a capture turns out to be damaged or gone, its open correction closes and
  the notice "Your correction wasn't saved" says where it was. Its `button-primary`, "Copy Your Text",
  copies what the person typed and then reads "Copied". On the HUD this notice has only "Show" and no
  X, because dismissing it deletes the text.
- **Search trouble:** under the search field. The message goes away once a search works.
  - While Keetra tries a busy index again: a spinner and "Search is busy. Trying again…". The list keeps
    the last result.
  - After the last try: a warning triangle, "Search is busy" and "Another copy of Keetra may be using it.
    Quit that copy, then search again." The list then isn't filtered.
  - Any other failure: a warning triangle, "Search isn't working" and "Check that your disk has free
    space, then search again." The list then isn't filtered.
- **Search, between a key and its result:** the list keeps the last result, so it never flashes empty or
  unfiltered.
- **Pending banner:** above the timeline, "Will transcribe once Parakeet finishes downloading", with
  the download's progress. While macOS prepares the downloaded model: "Will transcribe once Parakeet
  is ready".
- **Typed note:** a `surface-note` panel with a teal pencil symbol and “Typed note” above the
  text. Use 12 pt vertical and 15 pt horizontal padding. The text can be selected.
- **Transcript text:** click it to edit in place. Hover shows a `surface` fill, and editing shows the
  system focus ring. Right-clicking it shows “Copy”, and “Restore Raw Text” once it is corrected. Text that
  can't be corrected can be selected instead.
- **Screenshot:** put the preview in the content column beside “Screenshot” and the filename.
  Fit the image proportionally at up to 236 pt wide. Stack the caption below at narrow widths.
  Only the time goes in the gutter. When the file is missing or damaged, the tile has a warning triangle
  and “This screenshot can't be shown”. The list's thumbnail has room only for the triangle, with the
  words as its tooltip and accessibility label.
- **Screenshot viewer:** click, Space or Return opens the focused preview. Preserve zoom, pan,
  navigation, unreadable images and Escape returning focus to the preview.
- **File:** a chip with an icon, the file name in mono, and its size. A double-click, Space or Return
  opens the file, and right-clicking shows “Show in Finder”. Both beep when the file is gone.
- **Export folder:** while it runs, a spinner and “Exporting…”, and the button is off. Then “Exported”,
  with the check mark that “Copied” has.
- **Model status:** “Downloading Parakeet 42% of 464 MB”, then “Preparing Parakeet… This takes about 20
  seconds.”, wherever the model's progress shows.
- **Permission helper:** shown when Keetra sends the person to System Settings for Screen Recording,
  where Keetra has to be added to a list. Apps can't be added to the Microphone list by hand, so it has
  no helper.
  - A borderless panel on `surface-card`, with a 1 pt `outline-strong` border and `lg` corners. It lies on
    the System Settings window, right of its sidebar and 8 pt from its trailing and lower edges. It is
    110 pt high and up to 530 pt wide, and narrower where the window has less room beside the sidebar. It
    is always on screen, above the HUD.
  - It follows that window and hides while System Settings isn't in front.
  - First row: an arrow in `primary` that points up at the list, then "Drag Keetra into the top list" in
    `body-sm`, muted, with only the name in `on-surface`. The page has a second list, for system audio
    only, so the words are never "the list above". The arrow moves up and down by 4 pt until a drag
    starts. Reduce Motion keeps it still.
  - Second row: a wide tile on `surface`, 44 pt high: the app icon at 32 pt, Keetra's name in `title`, a
    grip symbol, and a dashed `on-surface-muted` border with `md` corners. The person drags it into the
    list.
  - While dragging, the tile dims and the line says "Now drop it on the top list, then confirm with Touch
    ID or your password." Both go back after the drag.
  - The tile's tooltip and accessibility label: "Drag Keetra into System Settings".
  - A round back button on `surface` at the leading end, with the tooltip "Back to Keetra". It closes the
    panel and brings Keetra to the front, and opens the main window when no window is open.
  - From macOS 27.3 on, the list takes no dropped app. The panel is then 68 pt high and has no tile and no
    drag state. Its one row has the same arrow, and the line "Click + under the top list, then choose
    Keetra in your Applications folder".
  - It also closes on the grant, which brings Keetra back the same way, or after 5 minutes.
- **Settings:** the `Settings` scene, 560 pt wide, with a grouped `Form` on `surface-card`. The form
  draws its own rows, a shade off that colour. A row has a name, at most one line under it, and its
  control at the trailing end. A problem gets its own row below, with a warning triangle and the
  button that helps. Each group of settings is a toolbar tab: General and Hotkeys.
- **Welcome window:** 720 × 540 pt on `surface-card`, not resizable, with a hidden title bar. On a first
  launch it is the only window, and Done, Skip or closing it opens the main one. From Help it opens
  over the main window.
  - The header has the window's title in `title`, one 7 pt dot per screen, the current one in
    `on-surface` and the others in `outline-strong`, and a borderless "Skip" at the trailing end.
  - The footer is 64 pt high, with Back in `button-record`, except on the first screen, and one
    `button-primary` per screen: "Get Started", then "Continue" on three, then "Done". ↩ presses it. Get Parakeet
    also has "Open Keetra while downloading" between them, in `button-record`, until the model is ready.
    It closes the window as Skip does. After a failure it reads "Open Keetra".
  - A screen has a `headline-lg` title and one line under it. Rows sit in a 520 pt wide `lg` box on
    `surface` with an `outline` border. A row has a name and at most one short line.
  - Welcome: the Keetra mark at 90 pt in `primary`, and a small example of a finished capture in an
    `outline` box: a line of transcript, a drawn screenshot and a typed note, styled like the timeline.
  - Permissions: a row each for Microphone and Screen Recording, with "Granted" and a check mark, or a
    button. One `body-sm` line under them: "Your audio stays on this Mac and is never saved."
  - Get Parakeet: "Parakeet turns your voice into text, on this Mac. English only." Under it, the
    download's progress, then macOS preparing the model, then a row with "Ready" and a check mark. A
    failure says what to do and has "Try again". Continue is off until the model is ready. A model already
    on disk is ready once Keetra has loaded it for the first time. Under the box, in `body-sm`, until the
    model is ready: "You can record now. Keep Keetra open until your transcript is ready." After a failure:
    "You can still record. Keep Keetra open: recordings wait until Parakeet has downloaded."
  - Record hotkey, between Get Parakeet and Try It: a drawn Mac keyboard on a gradient from
    `primary-container` to `surface-note`, 254 pt high and from edge to edge under the header. The keyboard
    is `surface-sidebar` with `surface-card` keys, named by the current keyboard layout.
    - The keys of the record hotkey go down in a loop: the modifiers one by one, then the key, a short
      hold, all up, a pause. A key that is down sinks 2 pt and is filled with `primary`. A key that the
      drawing doesn't have, such as F13, leaves only the modifiers. With Reduce Motion there is no loop, and
      the keys are shown down. The loop also stops while the window is out of view.
    - Pressing the real hotkey puts the keys down once and ends the loop, and starts or stops a recording
      as anywhere.
    - Title and line: "Press ⌃⌥T to start recording", with the keys in `primary`, over "You can change this
      later in Settings." During a recording, however it started: "Recording. Press ⌃⌥T to stop". After it:
      "That's it. Your recording is saved." over "You can change the hotkey later in Settings."
      When Stop couldn't save it, the first title comes back.
    - With the hotkey cleared or used elsewhere, the keyboard stays still. The title is "Your record hotkey
      is off or taken", over "Choose another to start recording from any app." and "Open Hotkey Settings"
      in `button-record`.
    - Continue always works. VoiceOver skips the drawing.
  - Try It: one task as its title, "Record, stop, then copy as Markdown", and under it "Try it from any
    app. Screenshots and stars are optional." A row per hotkey has its keys in mono, and a circle that
    becomes a filled check mark once the hotkey has done something. The record row also gets it when a
    recording starts from the HUD or the menu. A hotkey that is cleared or used elsewhere is left out,
    and so is Screenshot in a new capture. A row is 40 pt high, or they don't all fit.
    The last row points at the HUD's line, with a small drawing of it, and says to record there when
    the record hotkey is left out. A box under the rows shows the latest words of the recording, and
    then of its final transcript. Under it, in `body-sm`: "What you paste into an agent goes to that
    agent's provider."
  - Before Get Parakeet, the HUD's Record is off until the model is ready, and its tooltip says so.
- **Quit question:** a 400 pt wide panel on `surface-card`, with or without a main window, and over
  full-screen apps too: the question in `title`, what is lost in `body-sm`, then the quit button and "Cancel", which is the primary one. Return and Escape cancel.
  When the last transcript finishes, the question closes by itself and Keetra stays open.
- **Hotkey recorder:** a capsule with the `button-record` colours at the trailing end of the row.
  It shows the keys in system mono, or "Record hotkey" when there are none. A click turns it
  into "Type hotkey…" with a
  `primary` outline until the next keys, Escape or a click elsewhere. To its left, "Clear hotkey" and,
  once the keys differ from the default, "Put back" are icon buttons with tooltips. Refused keys give
  the reason in the row below, and the old hotkey stays.
- **Default hotkeys:** record ⌃⌥T, copy latest capture ⌃⌥C, region screenshot ⌃⌥S, screenshot in a new
  capture ⌃⌥N, star ⌃⌥B. On another keyboard layout they are the same keys, with the characters that layout
  has there. A new default starts cleared when the person gave its keys to another Keetra hotkey.

## Do's and Don'ts

A product hard limit stays in `PRODUCT.md`'s Hard limits: point at it rather than restate it here.

- **Do** use native controls, menus, focus rings and keyboard navigation.
- **Don't** add decorative status pills such as "On-device". A status is shown only when it changes
  what the user can do.
- **Do** keep one row of controls above a list. **Don't** build walls of chips, counts or filters.
- **Do** name what a button does ("Copy as Markdown"). Icon-only buttons only where space demands,
  with a tooltip and an accessibility label.
- **Do** lead onboarding copy with what the user gets. **Don't** narrate what the product does.
  Errors say plainly what happened and what to do next.
- **Do** design every state: hover, focus, loading, empty, error, success.
- **Do** respect Reduce Motion, Increase Contrast and VoiceOver.
- **Do** write copy in plain, short sentences with no jargon.
