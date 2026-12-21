# 0016. Release the way Slashie does, with one name for the disk image

- **Date:** 2026-12-22
- **Status:** accepted

## Context

`0001` chose Slashie's release path: one self-signed certificate, a Homebrew cask, a DMG, and Sparkle
updates from GitHub Releases. Slashie has shipped that way, and its records 0007, 0011, 0012 and 0013
(<https://github.com/marksamuelku/slashie/tree/main/docs/decisions>) hold the measurements behind each
part. Several of these choices can't be undone once a release is out: every shipped copy keeps reading
the same feed, comparing build numbers and expecting the same signature.

## Decision

As in Slashie:

- **Signing:** every release is signed with the same self-signed certificate and the hardened runtime,
  inside out, and checked against a requirement that pins the bundle ID and that certificate. macOS ties
  Microphone and Screen Recording permission to it.
- **Library validation is off** (`com.apple.security.cs.disable-library-validation`). A self-signed
  certificate has no Team ID, and without this entitlement the app crashes at launch on Sparkle's
  framework.
- **Feed:** `appcast.xml` is an asset of each GitHub release, and the app reads the latest one's.
- **Version:** the tag `v1.0.11` gives version and build number `1.0.11`. No other tag releases.
- **Disk image:** dmgbuild makes it from `design/dmg/`, without scripting Finder.
- **Cask:** its install step removes the quarantine attribute, because the app isn't notarized.

Different from Slashie:

- **The disk image is always `Keetra.dmg`**, so
  `https://github.com/marksamuelku/keetra/releases/latest/download/Keetra.dmg` never changes and the
  website can link to it. The zip keeps the version in its name, because the cask and the feed name one
  exact version.
- **Everything a release needs is checked before the build:** the notes, the four secrets, the public
  key and the pinned requirement.
- **A Debug build never starts the updater**, instead of only turning automatic checks off, so no local
  or QA build can offer to replace itself with a release.

Rejected:

- **Holding an update back while recording**, with Sparkle's own delegate: Sparkle quits the app with an
  ordinary quit event, so the question Keetra already asks before a quit covers it. A second mechanism
  could disagree with the first.

## Consequences

- The app loads any code, whoever signed it. That ends only with a paid Apple certificate.
- Losing the certificate resets every person's permissions on the next update. Losing the Sparkle key
  means no update can reach the copies already installed. Both need a backup outside GitHub.
- A person who cancels the quit keeps the update waiting: Sparkle installs it, and opens Keetra again,
  after the next quit.
- A release published without `appcast.xml` stops updates for everyone until the next one, and one
  without `Keetra.dmg` breaks the website's link. The workflow publishes them together.
- There are no pre-releases: the feed offers whatever release is latest.
