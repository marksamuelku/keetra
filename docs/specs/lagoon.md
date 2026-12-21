# Lagoon and Charcoal Lagoon implementation plan

## Handoff for Claude Code

Implement the native Keetra redesign in this checkout. Read [CLAUDE.md](../../CLAUDE.md),
[GLOSSARY.md](../../GLOSSARY.md), [PRODUCT.md](../../PRODUCT.md) and
[DESIGN.md](../../DESIGN.md) first. Compare the app with the references below. Follow the
steps in order, add failing tests before behaviour changes and report what you verified.

The result should follow macOS appearance automatically. Use **Lagoon** in light mode,
**Charcoal Lagoon** in dark mode and **Geist Sans + Geist Mono** in both. Start with the
shared theme so every window changes together. Keep the existing app icon and native controls.
Leave capture storage, recording, speech, search indexing, permissions and exports intact.

## Visual references

| Screen | Lagoon | Charcoal Lagoon |
|---|---|---|
| Saved capture | [Light](../../design/lagoon/light-saved.png) | [Dark](../../design/lagoon/dark-saved.png) |
| During recording | [Light](../../design/lagoon/light-recording.png) | [Dark](../../design/lagoon/dark-recording.png) |
| Idle and recording HUD | [Light](../../design/lagoon/light-hud.png) | [Dark](../../design/lagoon/dark-hud.png) |

The window images show 1200 × 800 pt at 2×. The clipped date is part of the example chart.
The HUD sheets show two separate states. Keep the PNGs outside the app bundle. Use DESIGN.md
for token values and layout rules, including states the samples omit. The earlier green-black
dark canvas, orange controls, palette picker and other font studies are out of scope.

## Implementation order

### 1. Resolve both appearances and bundle the type

- [ ] In `Keetra/Theme.swift`, map each light and dark pair in DESIGN.md to one dynamic colour.
  Keep `primary` mapped to `Color.accent`. Add the note surface and separate dark recording
  and pending roles. The dark canvas is `#1C1C1E`, the sidebar `#141416` and composer `#27272A`.
  Keep teal in the selection, typed note and accents. Use raspberry on the recording shapes.
- [ ] Bundle [Geist Sans and Geist Mono](https://vercel.com/font) with the upstream licence
  under `Keetra/Fonts/`. Record the source version. Register both in `KeetraApp.init` before
  constructing views. Verify the bundled faces by PostScript name and rendered weight on a
  Mac without a user installation. Check Sans 400, 500 and 600 and Mono 400. Remove the
  Fraunces registration, font and its licence once all callers have moved.
- [ ] Replace `headlineMedium` at row call sites with the new title style. Keep a separate
  wordmark style. Update the shared button style so primary, secondary and capsule controls
  can use the correct shapes, including hover, press, disabled and keyboard focus states.
  Check modifier glyphs with a changed hotkey and a cleared hotkey.
- [ ] Remove the forced light appearance from `SpeechModelViews.swift`’s pending card.
  Check progress, retry buttons and failure copy in both modes. Use `project.yml` for any
  resource changes. Update the Theme row in [ARCHITECTURE.md](../../ARCHITECTURE.md)
  when the bundled fonts change.

**Check** Switch appearance with the window and HUD open. No relaunch, missing glyphs,
light-only pending notices or orange recording shapes. Verify contrast against every surface,
including selected rows, prompts, notes and notices.

### 2. Build the list and shared capture heading

- [ ] In `Capture.swift`, derive the heading and preview from readable entries with one pure
  calculation. Use the text the person sees, including saved corrections. Skip blank text,
  files, screenshots and stars. Trim the sentence’s trailing full stop in the heading. A
  single sentence needs no duplicate preview. Limit lines in the view, preserving Unicode.
  Do not generate summaries, persist titles, change the index or read capture files in a view.
- [ ] In `MainView.swift` and `CaptureList.swift`, apply the adaptive sidebar, mark, search
  prompt, row hierarchy, thumbnail, star and model footer. Show the configured Record keys
  when present. Keep selection, Escape, empty results, search failure and damaged rows working.
- [ ] Render the current recording separately above the saved list from `recordingCapture`.
  Keep it visible during search, outside the filtered results. Use the existing nil selection
  to return to it. Highlight it only while viewing it. Avoid a synthetic saved capture or a
  second copy of the entries. Respect the model’s selection across Stop and the final pass.
- [ ] In `CaptureDetail.swift`, use the same heading for saved captures. Keep the recording
  heading stable as chunks arrive. Add the known duration and divider. Retain the adaptive
  header, disabled actions, copy/export feedback and accessibility announcements.

**Check** Cover blank, note-first, multiline, corrected, screenshot-only and damaged examples
in `KeetraTests/CaptureTests.swift`. Verify that a saved capture can be opened mid-recording
and that returning to the live row works. Stop must leave one saved row. Check the same
fixture’s Markdown and search results before and after the UI change.

### 3. Move screenshots into the timeline

- [ ] In `CaptureDetail.swift`, apply the 64 pt time gutter, 636 pt transcript measure, note
  treatment and compact file chip. Keep the same text layout while editing. Preserve the
  current `LineEditor`, failed-save handling, Restore Raw Text and live scroll behaviour.
- [ ] Move `ScreenshotThumbnail` from the gutter into the screenshot entry. Replace its fixed
  56 pt width in `ScreenshotViewer.swift` with the available preview width, capped at 236 pt.
  Keep the small list thumbnail independent. Use native, asynchronous local image loading.
- [ ] Keep `TimelineItem` identity and `ScreenshotViewer.Opening` tied to screenshot position
  within a capture. Retain `MainView`’s focus binding and the viewer’s keyboard handling.
  Preserve placeholders and accessible names when images are missing.

**Check** Test narrow, tall and wide images, long filenames and hour-long timestamps.
Open by keyboard, navigate, zoom and close. Repeat while live chunks arrive and across Stop.
Verify focus returns to the right preview even when filenames repeat. Run the existing
`CaptureDetailTests` and `ScreenshotViewerTests` with the full suite.

### 4. Integrate the composer and HUD

- [ ] In `CapturePane.swift` and `Composer.swift`, keep the draft owned by the pane and
  preserve `additionTarget`. Combine note input and attachment actions into one panel.
  Keep Add note, Return, Escape, multiline drafts, file import progress and drop feedback.
  The empty-field mic starts a new capture. It never appends audio to a saved capture.
- [ ] In `RecordingBar.swift`, reuse recording controls for Stop, levels and elapsed time.
  Put Star, Screenshot, Add files and Text alongside them in the main window. Wire Star
  to the existing model action. Keep Stop available while typing or copying files.
- [ ] In `HUD.swift`, use the same colours and controls in the non-activating horizontal
  panel. Keep its active-display placement, live text truncation, problem notices, screenshot
  hiding and hotkey-aware tooltips. Keep level and timer updates local to the controls.

**Check** Start from the list, mic, hotkey and HUD. While viewing an older capture, add a
note, file, star and screenshot to the recording. Confirm the older capture stays unchanged.
Check that Stop retains an unsent draft and that damaged captures remain read-only.
Update [PRODUCT.md](../../PRODUCT.md) alongside the new live row and display excerpts.
Keep opt-in automatic titling in Later.

### 5. Check every surface and finish

- [ ] Review `WelcomeView.swift`, `SettingsView.swift`, `HotkeySettings.swift`,
  `ProblemNotice.swift` and the AppKit text and drawing in `PermissionHelper.swift`.
  Apply the shared roles to Keetra-owned controls. Keep window sizes, copy, permissions,
  hotkey behaviour and native dialogs intact. Test the helper’s drag state and cutout.
- [ ] Follow the repo’s Swift Testing conventions. Extend existing suites for changed
  behaviour, including selection, draft retention and changes to the final transcript.
  Run `make fmt`, inspect the diff for unrelated formatting, then run `make lint`,
  `make build` and `make test`. Run `git diff --check`.
- [ ] Follow **Native QA** in CLAUDE.md with a separate QA bundle, throwaway home and
  synthetic data. Compare all six references in both appearances. At 681 × 400 pt, check
  that actions wrap, Stop stays visible and long notices remain reachable. Also check
  empty, loading, pending, retry, damaged and failed-edit states.
- [ ] Test keyboard navigation, VoiceOver names, Increase Contrast and Reduce Motion.
  Switch appearance while recording. Confirm waveform, timer, selection and focus survive.
- [ ] Return the changed files, checks and any unverified cases. Include local before/after
  screenshots with sample data and explain any visual differences. Keep this handoff and
  the reference images together when moving the work to another checkout.
