# Disk image

The window `Keetra.dmg` opens: the app on the left, an Applications alias on the right, an arrow
between them, and a line on what to do when macOS blocks the app. The release workflow builds it with
dmgbuild and leaves it unsigned (`docs/decisions/0017-unsigned-disk-image.md`).

| File | Use |
|---|---|
| `background.svg` | Source, 660 × 400, in `DESIGN.md`'s light `surface`, `primary` and `on-surface-muted`. The line is `body-sm`. |
| `background.png`, `background@2x.png` | Exports at 1x and 2x. dmgbuild joins them into one TIFF. |
| `dmg.json` | The dmgbuild spec: volume name and icon, window, icon size and positions. |

- The icons sit on the arrow's line: moving one means moving the arrow too.
- Keep everything in the top 300 pt: Finder's tab, path and status bars, when a person has them on, hide
  what is below that until they scroll.
- The window's height is the background's plus 32 for the title bar. Its position counts from the
  bottom-left corner of the screen; a larger `y` pushes the top off a short screen.
- Leave the app's entry without `hide_extension`: it sets Finder info on the bundle, and the copy a
  person drags out then fails `codesign --verify --strict`, which the release checks.

After changing the SVG, export both sizes from the repository's root:

```sh
swift scripts/export-dmg-background.swift
```
