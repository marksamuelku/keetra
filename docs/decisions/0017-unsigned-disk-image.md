# 0017. Leave the disk image unsigned

- **Date:** 2026-12-22
- **Status:** accepted

## Context

Keetra isn't notarized (`0001`), so macOS refuses a downloaded copy until the person allows it. The
release workflow, like Slashie's, also signed `Keetra.dmg` with the self-signed certificate.

Tested on 2026-12-22 with v0.1.0, downloaded in Chrome on macOS 27.2.1:

- The released, signed image didn't open: "“Keetra.dmg” Not Opened. Apple could not verify…". Slashie's
  v0.1.3 image did the same.
- The same image without a signature, with the same browser quarantine attribute, opened. macOS then
  refused the app in it, and System Settings › Privacy & Security › Open Anyway allowed it.

This was seen on macOS 27.2.1 only.

## Decision

`Keetra.dmg` carries no signature, and the release fails if it does. The app inside keeps its own
signature, which is the one macOS ties permissions to, and the release still checks it inside the
mounted image.

The image's window says how to allow the app, because that is where a person meets the warning.

Rejected:

- **Notarization**, which would remove both warnings: it needs Apple's paid Developer Program, and the
  budget is $0.

## Consequences

- A person who downloads the image meets one warning instead of two.
- The image itself doesn't show who made it. The app's signature still does.
- Another macOS version may treat unsigned images differently. Test a downloaded one again when the
  warning people report changes.
