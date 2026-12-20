# Contributing to StrataPlots.jl

Thank you for contributing to StrataPlots.jl — interactive 2D plotting and native deployment built on [Strata.jl](https://github.com/dustinthomas/Strata.jl).

## License

Contributions are licensed under the Apache License 2.0. Section 5 of [LICENSE](LICENSE) (Submission of Contributions) is the inbound rule: a contribution you send for inclusion is under this license, with no extra terms, unless you explicitly state otherwise.

Report security issues privately as described in [SECURITY.md](SECURITY.md). Community standards are in [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## Development setup

`Project.toml` sets `julia = "1.12"` and `Strata = "1.5, 1.6"`. Use Julia 1.12 or newer.

On Ubuntu or Debian, install the native libraries used by Strata's test suite and standalone builds:

```bash
sudo apt-get install -y libsdl2-dev libfreetype6-dev fonts-dejavu-core gcc
```

Instantiate the checkout:

```bash
julia --startup-file=no --project=. -e 'using Pkg; Pkg.instantiate()'
```

## Verification gates

```bash
./run.sh test     # Unit, invariant, allocation, and static-dispatch tests
./run.sh crap     # Enforce per-method CRAP score <= 20 across src/
./run.sh bench    # Reference signal benchmark (build, update, render, rasterize)
./run.sh trim     # Standalone juliac --experimental --trim=safe build + smoke test
./run.sh package  # Portable Linux x86-64 bundle + clean-PATH smoke test
./run.sh docs     # Documentation build (when docs/make.jl is present)
```

## Pull requests

- One concern per pull request. Reference the tracked issue with `Fixes #N` (or `No issue: <reason>` for trivial maintenance).
- Add or update tests for every behavioral change.
- Steady-state prepared render frames stay at `0 B/frame` (`@allocated == 0`).
- Hot render paths use concrete types and static dispatch (no `Any` containers or runtime `invokelatest`).
- Standalone trimmed app paths stay free of `Revise`, `Threads.@spawn`, `Task`, and `sleep()`.
- Do not edit `CHANGELOG.md` or bump `Project.toml` `version` outside release PRs. Add a one-line `Release note:` in the PR description for user-facing changes, and apply the matching `changelog:*` label.
- Follow [REVIEW.md](REVIEW.md) for review criteria.
