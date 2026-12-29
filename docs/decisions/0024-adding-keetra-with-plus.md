# 0024. From macOS 27.3 on, the person adds Keetra with +

- **Date:** 2026-12-29
- **Status:** accepted
- **Adds to:** `0011-screen-recording-without-asking.md`: how Keetra gets into the Screen Recording list.
  Keetra still never asks macOS itself.

## Context

The permission helper has a tile of Keetra to drag into the list. On macOS 27.3.1 the drop does nothing
(#170). The Privacy & Security extension of System Settings has no code there that receives a drop (read
from its imports and selectors), so this is not specific to one list. TidBITS reports the same for Full
Disk Access since 27.3.

## Decision

From macOS 27.3 on, the helper has no tile. It tells the person to click + under the top list and choose
Keetra. Earlier versions keep the tile.

Rejected:

- Asking macOS with `CGRequestScreenCaptureAccess`, for the reasons in 0011.
- The words for every version. Where the drag works, it saves finding Keetra in a file dialog.

## Consequences

- Keetra can't tell whether a list takes drops, so the version decides. If a later macOS takes them again,
  the check in `PermissionHelper` needs an upper bound.
