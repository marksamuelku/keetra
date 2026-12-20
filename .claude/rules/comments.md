# Comments & Doc Strings

A comment earns its place only when it carries a why the code can't: a hidden constraint, an
ordering requirement, a workaround for a bug fixed elsewhere. Before finishing, delete every
comment you added whose removal wouldn't confuse the next maintainer.

- Don't match the surrounding comment density. A file thick with comments records how an agent
  generated it, not what belongs.
- Write for a reader new to this codebase who knows what the product does: supply the local
  context they lack, not an explanation of the product or the language.
- Don't add or expand docstrings, comments, or types on code outside the unit you're editing, so
  the review shows the change and not a documentation pass.
- Mark a deliberate shortcut with its ceiling and upgrade path, one line above the code, so simple
  reads as intent: `// global lock; per-account locks if throughput matters`,
  `// O(n²) scan, fine under ~1k rows`. Only for a real ceiling.

## Inline Comments

Inside a function body, a comment goes on the line above the code, never trailing, and stops after
the why. No sentence describing what the next line does.

```go
// Wrong: restates the code
// Loop over the items and call svc.Process on each.

// Right: the why
// Process pre-orders state so a partial failure replays cleanly.
```

## Exported-API Docs

Go godoc and TS JSDoc keep only what the signature can't say: contract, semantics, edge cases,
ownership, concurrency, security or usage warnings. Drop sentences that restate the name or
paraphrase parameters (`// GetUser gets a user by id.`); keep the ones a caller needs
(`// Returns the user even if soft-deleted; callers gate visibility themselves.`).

Length follows the contract. A trivial getter gets one line or none; a state machine, ownership
contract, or transactional invariant earns paragraphs. A growing doc gets more specific (an edge
case, an example, the comparison to the adjacent option), not more verbose.

## What to Cut

- "Responsible for" and "serves as": say what it is or does.
- Cross-references that only point elsewhere: `Mirrors X`, `Follows pattern Y`, `Reuses Z`,
  `Used by Q`, `Called from R`. They rot when the other side moves; "added for the X flow" belongs
  in the PR. A cross-reference stays only if it says what breaks when the two sides drift.
- Pasted code in prose. Name the concept (`the boundary row`, `the search table`), not the
  expression, operator, table, or route (`created_at >= X`, `cp.foo`, `/path/route`).
- Marketing words: `leverage`, `utilize`, `facilitate`, `crucial`, `robust`, `seamless`,
  `comprehensive`.
- Step narration (`// Step 1:`), emphasis (`IMPORTANT!`, `NOTE:`, uppercase), and emoji. Acronyms
  and real section titles inside a long doc comment are fine.

## Keep and Add

- A comment that preserves an invisible past constraint is load-bearing; keep it, and write one
  when you find a similar invariant: `// Insert order matters: the chat row must exist before its
  chat_members row (FK).` That is not a cross-reference: it records a constraint the
  type system erased.
- A top-of-file comment, if any, says why the module exists and what abstraction it owns, not what
  the file contains.
- At an extension point contributors repeat (a route scope, a tool, a domain), leave a short
  numbered guide next to the thing being extended.
