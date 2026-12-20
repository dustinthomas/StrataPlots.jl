## Summary

<!-- What does this PR change and why? One concern per PR. -->

Fixes #

Release note: <!-- one-line summary for user-facing changes, or "none" -->

## Verification

- [ ] `./run.sh test`
- [ ] `./run.sh crap` (`CRAP <= 20` across all `src/` methods)
- [ ] `./run.sh bench` (if hot path or performance claim)
- [ ] `./run.sh trim` (if native entrypoint or build script changed)
- [ ] `./run.sh package` (if packaging script or assets changed)

## Invariant Checklist

- [ ] Prepared steady-state render paths remain `0 B/frame` (`@allocated == 0`)
- [ ] Native hot paths remain concretely typed and statically dispatched
- [ ] Invalid inputs/updates fail atomically without corrupting prior valid state
- [ ] Trimmed entrypoints do not pull in `Revise`, `Threads.@spawn`, `Task`, or `sleep()`
- [ ] No unrelated edits, no `CHANGELOG.md` edit, and no `Project.toml` version bump (unless release PR)
