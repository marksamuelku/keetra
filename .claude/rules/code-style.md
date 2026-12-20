# Code Style

Most existing code is not the bar. When the code around you and a rule disagree, follow the rule;
a pattern that appears in fifty files is still not precedent. The rules decide what to write, and
the neighbours only pick between options the rules allow (which class utility, which receiver
name).

- Code you write or rewrite meets the rules in full, even inside a function that doesn't.
- When you change the logic of a function, method, or component, bring all of it up to the rules
  in the same change: the unit you edit is yours. If that cleanup would outgrow the change you were
  asked for, make only your change and list the rest instead. Leave code outside the unit alone,
  and list the violations you saw there in your final message (file, line, which rule) so they can
  be fixed separately.
- A pure move or split is the exception: it changes nothing, fixes included (Large Files, below).
- Before finishing, reread your diff against each rule that loaded for the files you touched.

## The Bar

- Every changed line traces to the request, or to bringing the unit you're editing up to these
  rules. Don't touch code outside that unit, rename what you're passing through, or
  design for a requirement nobody stated.
- Match the neighbours' naming and idiom where they follow these rules; where they don't, follow
  the rule.
- Reach for the least new code that works: the standard library before a helper, a platform
  feature before a dependency, an already-installed dependency before a new one. Add a dependency
  only when a few lines can't cover it.
- No fallbacks for cases that can't happen, and no defensive branches for states the type system
  already rules out. Validate at system boundaries, not in the middle. Inside trusted code that
  means no try/catch around calls that can't throw, no nil check or `?.` on a value that can't be
  absent, no default for a parameter every caller passes, and no re-check of what the caller
  already validated.
- Speculative races and unlikely security edge cases don't get code by default. Leave out the lock,
  retry, or extra validation layer and say so in the PR — the concrete failure, how likely it is,
  what the code would cost — so a reviewer can opt in. Standard safe forms (parameterized queries,
  output escaping, constant-time compares) aren't this; always write those.
- Model a state as one discriminated value, not parallel booleans that can contradict each other
  (`status: "idle" | "loading" | "error"`, not `isLoading` + `hasError`; in Go, a named type with
  constants).
- Optimize only when asked or when a measurement points at the code.
- No flexibility nobody asked for — no options objects, plugin hooks, extension points, or
  single-implementation interfaces for hypothetical future callers. One concrete caller is one
  concrete API.
- Inline helpers, wrappers, and constants that have one caller. Don't introduce a local just to
  name an expression used once on the next line. Three similar lines beat a premature abstraction,
  and no adapter layers or re-export shims when the code can change directly.
- Fix type errors at their source. Never `@ts-ignore`, `as any`, `as unknown as T`, `nolint`,
  `#nosec`, or `# type: ignore`; data whose shape you don't know is `unknown`, narrowed with a
  guard. Don't restructure code just to quiet a diagnostic, and don't annotate types the compiler
  already infers. The one exception is a gosec finding the code can't fix, which takes a
  `#nosec` naming the rule and the reason after `--`.
- Prefer editing an existing file to adding one, short of the size limit below. When a change needs
  the same special case at several call sites, the model is missing an abstraction — fix that
  instead of adding the cases.

## Large Files

A reader should be able to guess which file holds something before opening it. Past ~1k lines a
file almost always holds several concerns.

**Don't grow them.** In a file past ~1k lines, a new cohesive unit (a component, a type and its
methods, a group of handlers, a subview) goes in a sibling file, and the big file only calls into
it. Never wrap an existing block so that it re-indents. Small edits to code already in the file
stay where they are.

**Split by concern, and name the file after it.** Good seams are a type and its methods, one
route group's handlers, one stage of a pipeline, one subview with its state. Name the file for
what it holds (`sessions_restart.go`, `TranscriptPane.tsx`). In a package or folder that owns a
single concern, splitting by kind of code (`types.go`, `constants.go`, `helpers.ts`) is also fine
and beats one big file; in a package that spans several concerns, a kind-named file mixes them
all, so split by concern there instead.
Tests follow the source: splitting `foo.go` into `foo_bar.go` moves `foo.go`'s bar tests into
`foo_bar_test.go` in the same change.

**Go: a feature with its own type, state, or consumer is a package.** Build it as a subpackage from
the first commit, not as prefixed files in an existing package. Three or more files sharing a
prefix (`session_collab_*`, `agent*`) are a package that hasn't been cut yet: the next file in that
group goes into the package, and the existing ones follow in a move-only change. A good cut has a
small API. When the subpackage needs something from the parent, it declares a narrow interface
that the parent satisfies; exporting `parent.internalThing` means the cut is in the wrong place.
Splitting files within one package is still the right fix for one oversized file whose concerns
share state.

**TS: one exported component per file.** A component past ~80 lines delegates its subviews and
moves its state into a hook. Module-level state (caches, registries, signals
created at import time) moves with the code that owns it, never into a shared module that two
files then both write.

**A split is its own change.** Move code without changing it: no renames, no reformatting, no
fixes on the way through, so the review only has to confirm nothing changed except location, and
`git log --follow` / `git blame -C -C` still trace each line to its real author. Behavior changes
go in a separate commit or PR. Don't split a file inside an unrelated feature PR; if your change
would be clearer after a split, say so in the PR and make the split a separate ticket.

Generated code, vendored code, and test fixtures are exempt.
