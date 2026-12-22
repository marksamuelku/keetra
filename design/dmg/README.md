# Disk image

The window `Keetra.dmg` opens: the app on the left, an Applications alias on the right and an arrow
between them. The release workflow builds it with dmgbuild.

| File | Use |
|---|---|
| `background.svg` | Source, 660 × 400, in `DESIGN.md`'s light `surface` and `primary`. |
| `background.png`, `background@2x.png` | Exports at 1x and 2x. dmgbuild joins them into one TIFF. |
| `dmg.json` | The dmgbuild spec: volume name and icon, window, icon size and positions. |

- The icons sit on the arrow's line: moving one means moving the arrow too.
- The window's height is the background's plus 32 for the title bar. Its position counts from the
  bottom-left corner of the screen; a larger `y` pushes the top off a short screen.
- Leave the app's entry without `hide_extension`: it sets Finder info on the bundle, and the copy a
  person drags out then fails `codesign --verify --strict`, which the release checks.

After changing the SVG, export both sizes from this folder:

```sh
sips -s format png -z 400 660 background.svg --out background.png
sips -s format png -z 800 1320 background.svg --out background@2x.png
```
