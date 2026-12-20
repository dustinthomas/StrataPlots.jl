# StrataPlots.jl (`AGENTS.md`)

Companion interactive 2D plotting and native deployment package built above [Strata.jl](https://github.com/dustinthomas/Strata.jl) (`julia = "1.12"`, `Strata = "1.5, 1.6"`).

## Read first

- [CONTRIBUTING.md](CONTRIBUTING.md)
- [REVIEW.md](REVIEW.md)
- [docs/ROADMAP.md](docs/ROADMAP.md)

## Hard invariants

1. **Concrete typed render state.** Separate user-facing figure descriptions from prepared, typed render state. Allocate and validate shapes outside the frame loop.
2. **`0 B/frame` steady-state prepared rendering.** `render_reference_drawlist!` and `render_figure!` allocate `0` bytes per steady-state frame (`@allocated == 0`).
3. **Static dispatch in native hot paths.** Verify with `code_typed` in tests.
4. **Atomic updates & preserved view state.** Invalid `update!` calls report the offending layer name and leave the previous valid data, revision, and manual zoom intact.
5. **Minimal runtime dependencies & `--trim=safe`.** Only `Strata` in `[deps]`. `Revise` is an optional weakdep (`ext/StrataPlotsReviseExt.jl`) and never loaded in trimmed builds. No `Threads.@spawn`, `Task`, or `sleep()` in trimmed `@main` entrypoints.
6. **Portable packaging.** Standalone Linux bundles set `JULIA_CPU_TARGET=generic`, include target metadata in build cache identity, and smoke-test with no `julia` on `PATH`.
7. **CRAP complexity gate (`<= 20`).** Every method in `src/` keeps `CRAP(m) = CC^2 * (1 - cov)^3 + CC <= 20.0`, enforced by `./run.sh crap` and CI.

## Gates

- Run `./run.sh test` and `./run.sh crap` on every change.
- Run `./run.sh bench` when changing hot paths or claiming performance changes.
- Run `./run.sh trim` when changing app entrypoints or trimmed build scripts.
- Run `./run.sh package` when changing packaging scripts or runtime assets.

## PR rules

One concern per PR. Include `Fixes #N` (or `No issue: <reason>`) and a one-line `Release note:` in the PR body. Do not bump `Project.toml` `version` or edit `CHANGELOG.md` outside release PRs.
