---
paths:
  - "**/*_test.*"
  - "**/*.test.*"
  - "**/*.spec.*"
---

# What to Test

Cross-language. Run tests with the commands `CLAUDE.md` lists.

- One case per behavior, not per input. Add an input only when it reaches a new path — a boundary,
  an error case, the bug being fixed — then stop.
- Skip tests that restate the code or exercise the framework: getters, constructors, a mock
  returning its own stub. Coverage percentage is not the goal.
- Fake only what a test can't run locally: third-party APIs, model providers, time. A database or
  cache the project can start locally runs for real. When code ships a contract — a serialization
  format, a public interface — test the contract through its real consumer. The boundary is the
  unit.
