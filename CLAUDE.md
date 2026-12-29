# CLAUDE.md

Keetra: a local, offline macOS app that captures voice, screenshots, files and notes in one timeline and hands it to AI coding agents as Markdown. The product is described in `PRODUCT.md`.

## Kit config

The one place kit skills and agents read project facts from. Change a fact here, not in a skill.

- **Tracker:** GitHub Issues, `marksamuelku/keetra`
- **Unit of work:** one issue per PR
- **Ticket id:** `#<issue>`, the GitHub issue number
- **Issue title prefix:** `KEE` (issue titles start `KEE-<n>`)
- **Commit title:** `<type>: <summary> (#<issue>)`; PR titles use the same format
- **Branch:** `issue-<n>-<slug>`, `<n>` the issue number, cut from the main branch
- **Main branch:** `main`
- **Owners:** maintainer @marksamuelku; reviewers none
- **Review runs:** locally with `/agent-kit:review`
- **Commands:**
  - install: `make install`
  - test: `make test`
  - lint: `make lint`
  - fmt: `make fmt`
  - build: `make build`
- **Checks before push:** fmt, lint, build, test
- **Dev port:** `4720` (4100-4999), reserved: worktree setup needs a main port. The app has no dev
  server, so there is no dev command and nothing listens on it.
  <!-- Worktrees live in .worktrees/. Each one's port is saved in <git-dir>/dev-port and
  registered in ~/.config/agent-kit/ports. -->
- **Browser tool for `/qa`:** playwright (the server name in `.mcp.json`). It applies only to a
  future website: the app is native, so `/qa` follows **Native QA** below.
  <!-- Or claude-in-chrome: the Claude in Chrome browser extension provides it, with no
  .mcp.json entry. Then allow "mcp__claude-in-chrome__*" in .claude/settings.json, or an
  unattended /qa stalls on permission prompts. -->
- **Parallel QA:** yes
  <!-- yes: /qa on several tickets starts a side session per ticket, each with its own browser.
  no: one ticket at a time. No when the stack holds a fixed port besides the dev port (a
  database, an API, Docker services), or the browser tool is claude-in-chrome. Needs
  "--isolated" in the browser server's .mcp.json args, so each session gets a fresh, logged-out
  profile: without it a second Playwright browser fails with "Browser is already in use" (tested).
  Chrome DevTools MCP documents the same flag; not tested here. -->
- **Native QA:** `/agent-kit:qa` runs with these replacements, because the app has no dev server
  and no browser surface. Everything else in the skill (rounds, fixes, verdict, PR body) holds.
  - In the worktree, run `make build QA=<n>`, `<n>` the issue number, before every launch: it gives
    the build its own bundle ID, `dev.marksamuelku.Keetra.debug.<n>`. Check `CFBundleIdentifier` in
    the built app's `Contents/Info.plist` before launching. Never launch the release bundle ID.
  - Launch it with a throwaway home (`mktemp -d`), behind the person's own apps:
    `open -n -g --env CFFIXED_USER_HOME=<tmp> .build/DerivedData/Build/Products/Debug/Keetra.app`.
    Never read or write the real home's captures.
  - User defaults follow the bundle ID, not the throwaway home. Run
    `defaults delete dev.marksamuelku.Keetra.debug.<n>` before and after each round.
  - The person is using the computer. Never activate the test app, move the pointer or post events
    to the whole session. Drive only the QA process, through Accessibility bound to its PID
    (`AXUIElementCreateApplication`, `CGEvent.postToPid`), never `osascript` or System Events.
    A round that drives the app uses the `QA=granted` build: the person allowed Herdr Core to control
    that bundle ID alone, and the grant holds across rebuilds and worktrees (tested on macOS 27.3.1).
    Check it with `AXIsProcessTrustedWithOptions` and `kAXTrustedCheckOptionTargetBundleIdentifier`;
    plain `AXIsProcessTrusted` doesn't say which app. If it is missing, add the prompt option and ask
    the person to click "Choose Apps" and pick the QA build, never "Override System Protections".
    Steps that need the app in front wait for one batch at the end of the round; then put the
    person's previous app back in front.
  - Press Quit by its Accessibility identifier, `terminate:`, in the app menu. A search for "Quit
    Keetra" finds the Apple menu's "Force Quit Keetra" first, which kills the app (seen on #118).
  - Screenshots use `screencapture -x -o -l<window number>`. In place of the browser console, read
    `log show --last 5m --predicate 'processIdentifier == <pid>'`. Phone width doesn't apply.
  - Testers may use the microphone, Screen Recording and any other macOS permission the ticket needs
    (the person's standing permission, 2026-12-20). For those paths run `make build QA=granted`: its
    fixed bundle ID, `dev.marksamuelku.Keetra.debug.granted`, and its signature keep a permission
    across rebuilds and worktrees. Only one QA round uses it at a time: when a process with that ID
    already runs, wait for it. Test the refused path with the `QA=<n>` build.
  - The first time a permission is needed, macOS asks the person, and only they can click Allow. Tell
    them which dialog is open, go on with the other checks, and come back to it. Still no answer at
    the end of the round: list it under "not checked". Never click that dialog, reset permissions
    with `tccutil`, or edit the permission database.
  - Record only what a check needs, a few seconds at a time, and stop right after. Prefer speech from
    a sample file. Delete the throwaway home when the round ends. This repository is public: never
    upload or quote the person's voice, its transcript, or a screenshot that shows anything but the
    QA app or a test image.
  - Launch only an app that `make build QA=<n>` or `make build QA=granted` produced, never a copied,
    re-signed or edited one: macOS refuses its mismatched signatures and puts an alert on the
    person's screen (seen on #2's QA). After a crash at launch, read the newest report in
    `~/Library/Logs/DiagnosticReports` before launching again. Test input that can crash the app
    with a unit test first.
  - Quit only the QA app's PID, and check it is above 0 first: `NSRunningApplication` returns -1 for
    an app that has exited, and `kill(-1)` kills every process the person owns.
- **Copy into worktrees:** none (gitignored files a new worktree needs)
- **Runner:** herdr
  <!-- To switch, edit this line, then commit and push it to the main branch before the next
  /dispatch. Nothing else changes. Sessions started under the old runner keep running there,
  and worktrees cut earlier keep the old value until their branch takes main in. See
  "Switching runner" in the kit's runners/<runner>.md. -->

## Agent skills

Read by `to-tickets` and other skills that publish to the tracker. This section is the setup
`to-tickets` asks for: where it says to run `/setup-matt-pocock-skills`, read this section instead.

### Issue tracker

Issues live in GitHub Issues for `marksamuelku/keetra`. Use the `gh` CLI (2.94+) for all operations.

- Create: `gh issue create --title "..." --body-file <file>`. With an **Issue title prefix** in
  Kit config, rename it right after: `gh issue edit <n> --title "<prefix>-<n> <title>"`, `<n>`
  from the URL the create printed. Branch slugs, commit and PR titles leave the prefix out.
- Read: `gh issue view <n> --json number,title,body,labels,comments`
- Sub-issue: `gh issue create --parent <parent> ...`, or
  `gh issue edit <parent> --add-sub-issue <child>`
- Blocking: `gh issue create --blocked-by <n>,<n> ...`, or
  `gh issue edit <child> --add-blocked-by <blocker>`. A ticket can start when every blocker is
  closed.
- Labels: `gh issue edit <n> --add-label "..."` / `--remove-label "..."`
- Close: comment the reason with `gh issue comment`, then `gh issue close <n>`.

File issues only into `marksamuelku/keetra`. When a skill says "publish to the issue tracker", create a
GitHub issue. When it says "fetch the relevant ticket", read it as above.

A file a ticket points to (a mock, a spec, a sample) must be committed: on the main branch, or in
a PR the ticket is blocked by. A ticket's worktree is cut from the main branch, so it never sees
an untracked file from another checkout.

A ticket that changes what a person sees or does quotes, word for word, the `DESIGN.md` or spec
lines it covers, in a `## Design` section: a paraphrase drifts from the design (seen on a pilot).

### Triage labels

`ready-for-agent`: fully specified, an agent can build it without asking. New tickets get it
unless the request says otherwise.

`later`: listed under `PRODUCT.md`'s `## Later`, or outside its scope; parked instead of dropped.
It takes the place of `ready-for-agent`; a person promotes the issue by swapping `later` for
`ready-for-agent`.

`needs-human`: needs a person in the loop (a login, an account, a decision, assets). It takes the
place of `ready-for-agent`. An agent starts it only when a person names it by number
(`/agent-kit:dispatch <n>`, `/agent-kit:start-ticket <n>`); the agent asks its questions in its
session and waits for the answers there.

Besides one of those, every ticket gets exactly ONE type label: something that exists but behaves
wrongly, or misses what it should already do, is `bug`, whether or not it ever worked; a
capability that doesn't exist yet, or a change to one that works as intended, is `enhancement`.

### Domain docs

Single-context. Before exploring, read `GLOSSARY.md` and the records in `docs/decisions/` that
touch the area. Use the glossary's terms. If your output contradicts a decision record, say so
and name it; don't override it silently.

## Docs

Docs change in the same PR as the code that makes them wrong.

- `PRODUCT.md`: a user-facing behaviour, a user type or a scope line changes.
- `docs/specs/<feature>.md`: written before a big feature is split into tickets; updated when its
  end state or scope changes during the build.
- `ARCHITECTURE.md`: a module, service, data store, external dependency or data flow is added,
  removed or moved.
- `GLOSSARY.md`: a new domain term appears, or an existing term changes meaning.
- `docs/decisions/NNNN-<slug>.md`: a choice that is hard to reverse or that a reader would
  question (stack, data model, auth, a dependency, a rejected obvious option). Number it next in
  sequence. Never edit an accepted record; write a new one that supersedes it.
- `DESIGN.md`: a token, a component or a layout rule changes.
- `.claude/rules/`: a review finding repeats. Add it as a one-line rule to the file that covers
  those paths.

A PR that adds or changes `DESIGN.md` or a spec also checks the open tickets it covers
(`gh issue list --state open`). Each one it touches gets a comment, naming this PR, that quotes
the lines that now apply, word for word; ticket agents read comments. One whose own text
disagrees with those lines also swaps `ready-for-agent` for `needs-human`, so a person settles
which wins before it is built.

## Architecture

<!-- Only what `ls` and the manifests won't tell an agent: dead code that still looks like a
pattern, the package that owns a concern, a tool the README names that no longer exists.
The full picture is in ARCHITECTURE.md. -->

- `Keetra.xcodeproj` is generated from `project.yml` by XcodeGen and gitignored. Change targets,
  settings and dependencies in `project.yml`, never in Xcode. `Keetra/Keetra.entitlements` is
  generated from it too.
- The app is not sandboxed.
- Plain local builds and CI builds are ad-hoc signed, so Microphone and Screen Recording permission
  can reset after a rebuild. `make build QA=granted` keeps them (**Native QA**).
- Swift idioms: the `write-swift` skill, when available.

## Commands

The commands are in Kit config. Before committing, run its Checks before push, fmt first.

- `make lint` is also the format check: it fails on unformatted code, so CI has no fmt step.
- CI builds with Xcode 26.6. A newer local Xcode can format differently; when they disagree, CI's
  version wins.
- `make run` builds and opens the app. It is not a dev server: nothing reads `PORT`.

## Workflow

- Before multi-file or behaviour-changing work, state the goal as something checkable ("this
  failing test passes", "this page loads in under 1 s"), not "make it work".
- When changing behaviour, write the failing test first, then the fix.
- Confirm a bug's root cause with evidence (a repro, a log line, a traced code path) before
  changing code. After two failed attempts, stop and report what you found.
- Don't claim what you haven't checked. "I haven't verified X" beats a confident wrong answer.
- When there are two viable approaches, name each with the tradeoff that decides it and recommend
  one.
- After editing, check what you touched with the commands in Kit config. A failure in code you
  didn't touch is pre-existing: name it, don't fold it into your change.
- Other agents and people may edit the same tree. A file that changed under you keeps that
  change; re-apply only your own edit.
- Don't start or stop dev services unless asked: a second instance fails on the port or fights
  the running one.
- No attribution lines in commits or PRs: no `Co-Authored-By`, no "Generated with".
- Asking the person: context first, in a normal message (what you found, the quotes, the rule
  involved), then a short one-line question whose options carry the choices. No long context
  inside the question itself.

## Code

The house rules live in `.claude/rules/` and load when you open a file they cover:
`code-style.md` for the general bar, `comments.md`, `testing.md`, and any stack set. When the code
around you and a rule disagree, follow the rule. Before finishing, reread your diff against each
rule that loaded.

Review lenses: any new network request (`PRODUCT.md`'s Privacy limit names the only two allowed);
capture text, audio or file paths written to the system log; main-thread work while recording.

## Tests

Tests follow a behaviour change. Don't add them for code you didn't touch, and don't start a new
suite where the area has none; match the framework and density already there. Tests for
`Keetra/Foo.swift` go in `KeetraTests/FooTests.swift`, never in a file named for a topic.
