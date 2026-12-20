# Review checklist

Every PR is reviewed against this list before merge. A failed blocking item is a request for changes on the PR.

## Blocking

- **Scope:** one concern per PR, body contains `Fixes #N` (or `No issue: <reason>`), no unrelated edits.
- **Hot files:** no edits to `Project.toml` `version` or `CHANGELOG.md` unless the PR is explicitly a release PR.
- **Allocations:** prepared steady-state render paths remain `0 B/frame` (`@allocated == 0`). No `Vector` growth or string building in frame loops.
- **Static dispatch:** native hot paths remain concretely typed with no dynamic dispatch (`code_typed`).
- **--trim=safe:** trimmed entrypoints do not load `Revise`, `eval`, `invokelatest`, `Threads.@spawn`, `Task`, or `sleep()`.
- **Validation & atomicity:** mismatched data lengths, invalid inputs, and out-of-range capacities are rejected before mutation or allocation, leaving prior valid state intact.
- **Complexity (CRAP `<= 20`):** every method in `src/` passes `./run.sh crap --strict --threshold=20`.
- **Tests:** tests cover the new behavior or reproduce the fixed bug and pass locally and in CI.

## Non-blocking

- Exported API added, removed, or changed: note it in `Release note:`.
- Docs or docstrings out of date with the change.

## Verdict format

`APPROVE` or `CHANGES REQUESTED`, followed by `file:line` findings, blocking first.
