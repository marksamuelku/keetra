# 0001. Swift and SwiftUI, built with XcodeGen, with Parakeet through FluidAudio

- **Date:** 2026-12-20
- **Status:** accepted

## Context

Keetra is a native macOS app (`PRODUCT.md`). It records audio, runs a speech model on the Mac,
takes screenshots, registers global hotkeys and floats a bar above other apps. The hard limits
allow only Apple Silicon and macOS 15 or later, no uploads, and no yearly cost, so releases aren't
notarized. Microphone and Screen Recording permission are tied to the app's code signature, so the
signature must stay the same across releases. The maintainer already ships Slashie, a macOS app
with the same limits, so its build and release path is proven.

## Decision

Swift 6 with SwiftUI, and AppKit where SwiftUI falls short. XcodeGen generates the Xcode project
from `project.yml`, and the project is not committed. `make` wraps install, build, test, fmt
(`swift format`) and lint. Tests use Swift Testing.

Parakeet TDT v3 runs through FluidAudio, a Swift package (Apache-2.0, macOS 14+). It is added by the
first ticket that uses it. Live text comes from the same model, in chunks.

Releases follow Slashie: one stable self-signed certificate, a Homebrew cask, a DMG, and Sparkle
updates from GitHub Releases. There is no deploy target. CI checks every PR on a `macos-26` runner.

Rejected:

- **SwiftPM only**, with a script that assembles the app: lighter builds, but bundling, entitlements
  and Sparkle's signing order would be hand-written.
- **A second, streaming speech model** for word-by-word text: a bigger download and two transcripts
  to reconcile.
- **Apple Speech as a fallback** in v1: pending transcripts already cover a model that isn't ready.

## Consequences

- Building needs full Xcode and XcodeGen.
- FluidAudio lists Parakeet v3 as a batch model, "near-real-time". How far behind the voice chunks
  are, and how accurate, is unverified: an early ticket measures it before the HUD depends on it.
- Local builds are ad-hoc signed, so permissions reset when the signature changes.
- Without notarization, the first launch of a downloaded DMG needs System Settings › Open Anyway.
- Moving to a paid Apple certificate later resets every user's permissions once.
