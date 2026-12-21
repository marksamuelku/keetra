---
name: Keetra
description: Paper and Moss, a quiet native macOS capture tool
colors:
  primary: "#2F6B4F"
  on-primary: "#FFFFFF"
  primary-container: "#E2EFE7"
  on-primary-container: "#1E4A35"
  surface: "#F6F1E8"
  surface-card: "#FFFDF9"
  surface-sidebar: "#EFE8DB"
  on-surface: "#23201B"
  on-surface-muted: "#6E675C"
  outline: "#E3DACB"
  outline-strong: "#CFC4B2"
  recording: "#D9623B"
  icon-back-paper: "#B9DCC8"
  pending: "#C9912B"
  pending-container: "#FAF1DE"
  on-pending-container: "#78520E"
  dark-primary: "#58A680"
  dark-on-primary: "#12231A"
  dark-primary-container: "#21382C"
  dark-on-primary-container: "#C5E8D5"
  dark-surface: "#1E1C19"
  dark-surface-card: "#26231F"
  dark-surface-sidebar: "#181613"
  dark-on-surface: "#F2EDE4"
  dark-on-surface-muted: "#A8A093"
  dark-outline: "#3A352E"
  dark-outline-strong: "#4E473E"
typography:
  headline-lg:
    fontFamily: "Fraunces"
    fontSize: "22px"
    fontWeight: 600
    lineHeight: "28px"
  headline-md:
    fontFamily: "Fraunces"
    fontSize: "17px"
    fontWeight: 600
    lineHeight: "24px"
  title:
    fontFamily: "SF Pro"
    fontSize: "14px"
    fontWeight: 600
    lineHeight: "20px"
  body:
    fontFamily: "SF Pro"
    fontSize: "14px"
    fontWeight: 400
    lineHeight: "22px"
  body-sm:
    fontFamily: "SF Pro"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: "19px"
  label:
    fontFamily: "SF Pro"
    fontSize: "12px"
    fontWeight: 500
    lineHeight: "16px"
  mono:
    fontFamily: "SF Mono"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: "16px"
rounded:
  sm: "4px"
  md: "8px"
  lg: "12px"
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
    rounded: "{rounded.full}"
    padding: "6px 12px"
  button-record:
    backgroundColor: "{colors.surface-card}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.full}"
    padding: "8px 16px"
  capture-row-selected:
    backgroundColor: "{colors.primary-container}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.md}"
    padding: "10px"
---

<!--
Follows the DESIGN.md format spec:
https://raw.githubusercontent.com/google-labs-code/design.md/main/docs/spec.md
Tokens in the frontmatter are the source of truth; prose explains how to apply them.
Design skills (e.g. impeccable) fill and update this file. Keep the section order.
Last checked: 2026-12-20
-->

## Overview

Warm paper surfaces, moss green for actions, and very little else. Keetra sits beside a code editor
all day, so it stays quiet until something is recording.

The tokens come from seven Stitch concept screens. They set the direction, not the pixels: keep the
palette, the feel of the type, the two panes and the horizontal HUD, and use native SwiftUI
controls and window chrome.

The concept shows features that aren't in v1. Until each one is built, leave out: "Send to agent",
the Auto pill, "System audio" tags, the Agents tab, Ollama and Qwen models, the Apple Speech
fallback and the custom vocabulary field.

## Colors

- Surfaces go from `surface-sidebar` (the list) to `surface` (fields, note cards) to `surface-card`
  (the timeline). Dark appearance uses the `dark-` token of the same name.
- `primary` is for the main action, selection, a ready model, and transcript text that just arrived.
- `recording` is only for recording: the Record dot, the Stop square, the level bars. It is never a
  text colour.
- `pending` marks a model download or a pending transcript. Text on it uses `on-pending-container`.
- `icon-back-paper` is only for the back sheet in the app icon. It is the same in both appearances.
- Colour never carries a state alone: pair it with a word or a shape.
- Text meets 4.5:1 contrast on its background in both appearances.

## Typography

- Fraunces, bundled with the app, is for the wordmark, capture titles and screen headings only.
- SF Pro is for everything else. SF Mono is for times, hotkeys, file names and model status.
- Times and timers use tabular digits, so they don't shift while counting.

## Layout

- Two panes: a 280 pt capture list and the timeline. No third sidebar and no drawer.
- The list has search at the top, captures grouped by day, then model status and Record at the
  bottom.
- Each timeline entry has a 64 pt gutter with its time on the left and its content on the right. A
  screenshot's thumbnail sits in the gutter, under its time.
- The composer stays at the bottom: Screenshot, Add files and Text, above one field with a
  microphone button. While recording, the field becomes the recording bar.
- The default window is 1200 by 800 pt.

## Elevation & Depth

Flat inside windows: separate areas with `outline` borders and surface colours. Only the HUD and
sheets cast a shadow. The HUD is opaque, with no glass blur.

## Shapes

`full` for buttons and the HUD, `lg` for panels, `md` for rows, fields and cards, `sm` for
thumbnails. Icons are SF Symbols at regular weight.

## Icon and mark

Both show "Paper stack": a voice note with three level bars, on top of another paper.

- **App icon:** the full-colour moss tile. Use it where the app stands for itself outside its own
  interface: Finder, the Dock, the app switcher, the README, a release page. Don't recolour it or
  redraw it inside the interface.
- **Keetra mark:** the one-colour drawing, `KeetraMark` in the asset catalog. Use it inside the app,
  such as in the idle HUD. It is a template image, so it takes the foreground colour: `on-surface`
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

- **HUD, idle:** the Keetra mark, a record button with its hotkey unless it is cleared, and a
  screenshot button.
- **HUD, recording:** Stop, level bars and timer on the left; one line of the latest transcript text
  in the middle; star and screenshot on the right. It is a horizontal capsule at the bottom centre
  of the active display, never vertical.
- **Capture row:** title, time, and one line of text, with a small thumbnail when there is a
  screenshot. Selected rows get a `primary-container` fill and no coloured left border.
- **Damaged capture:** its row says "Damaged" with a warning triangle in place of the length. Opened,
  a bordered `lg` card on `surface` above the timeline says which file can't be read and what to do,
  with "Show in Finder". There is no composer, and the transcript text can't be edited.
- **Search failure:** under the search field, a warning triangle, "Search isn't working" and what to do.
  The list then isn't filtered. The message goes away once a search works.
- **Pending banner:** above the timeline, "Will transcribe once Parakeet finishes downloading", with
  the download's progress. While macOS prepares the downloaded model: "Will transcribe once Parakeet
  is ready".
- **Typed note:** a bordered card on `surface` with a "Typed note" label.
- **Transcript text:** click it to edit in place. Hover shows a `surface` fill, and editing shows the
  system focus ring.
- **Screenshot viewer:** clicking a thumbnail opens the screenshot over the window, fitted to it, with
  zoom. Escape closes it and returns focus to the thumbnail.
- **File:** a chip with an icon, the file name in mono, and its size.
- **Permission helper:** shown when Keetra sends the person to System Settings for Screen Recording,
  whose list takes a dropped app. The Microphone list takes none, so it has no helper.
  - A borderless panel, 352 pt wide, on `surface-card`, with a 1 pt `outline` border and `lg`
    corners. It sits 24 pt right of the System Settings window, vertically centred. With no room on
    the right it goes left, else it centres over that window's lower edge. It is always on screen,
    above the HUD.
  - It follows that window and hides while System Settings isn't in front.
  - It holds a tile on `surface`: the app icon at 40 pt, Keetra's name in `title`, a grip symbol, and
    a dashed `on-surface-muted` border with `md` corners. The person drags it into the list. The tile
    dims while dragging.
  - Behind it, black at 40% covers the screen except a rounded cutout over System Settings. The cover
    lets clicks and the drop through.
  - Copy, in `title` and `body-sm`: "Drag Keetra into Settings" over "Drop it on the upper list."
    While dragging: "Now drop it here" over "Then confirm with Touch ID or your password."
  - The tile's tooltip and accessibility label: "Drag Keetra into System Settings".
  - An icon-only Close button (tooltip "Close").
  - It closes on the grant (bringing Keetra back to the front), on Close, with the main window, or
    after 5 minutes.
- **Settings:** the `Settings` scene, 560 pt wide, with a grouped `Form` on `surface-card`. The form
  draws its own rows, a shade off that colour. A row has a name, at most one line under it, and its
  control at the trailing end. A problem gets its own row below, with a warning triangle and the
  button that helps. Each group of settings is a toolbar tab: General and Hotkeys.
- **Welcome window:** 720 × 540 pt on `surface-card`, not resizable, with a hidden title bar. It opens
  over the main window.
  - The header has the window's title in `title`, one 7 pt dot per screen, the current one in
    `on-surface` and the others in `outline-strong`, and a borderless "Skip" at the trailing end.
  - The footer is 64 pt high, with Back in `button-record`, except on the first screen, and one
    `button-primary` per screen: "Get Started", "Continue", "Done". ↩ presses it.
  - A screen has a `headline-lg` title and one line under it. Rows sit in a 520 pt wide `lg` box on
    `surface` with an `outline` border. A row has a name and at most one short line.
  - Welcome: the Keetra mark at 90 pt in `primary`, and the model status, except while the
    model is unloaded.
  - Permissions: a row each for Microphone and Screen Recording, with "Granted" and a check mark, or a
    button. Three `body-sm` lines under them say what stays on the Mac and what doesn't.
  - Try It: a row per hotkey with its keys in mono, and a circle that becomes a filled check mark once
    the hotkey has done something. A hotkey that is cleared or used elsewhere is left out. The model
    status is under them, as on Welcome.
- **Hotkey recorder:** a `button-record` capsule at the trailing end of the hotkey's row, with the keys
  in mono, or "Record hotkey" when there are none. A click turns it into "Type hotkey…" with a
  `primary` outline until the next keys, Escape or a click elsewhere. To its left, "Clear hotkey" and,
  once the keys differ from the default, "Put back" are icon buttons with tooltips. Refused keys give
  the reason in the row below, and the old hotkey stays.
- **Default hotkeys:** record ⌃⌥T, region screenshot ⌃⌥S, star ⌃⌥B.

## Do's and Don'ts

A product hard limit stays in `PRODUCT.md`'s Hard limits: point at it rather than restate it here.

- **Do** use native controls, menus, focus rings and keyboard navigation. **Don't** copy the
  concept's web controls.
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
