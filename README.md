# StrataPlots.jl

Interactive 2D plotting and native deployment for Julia, built on [Strata.jl](https://github.com/dustinthomas/Strata.jl).

[![CI](https://github.com/dustinthomas/StrataPlots.jl/actions/workflows/ci.yml/badge.svg)](https://github.com/dustinthomas/StrataPlots.jl/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)

## Goal

Run the same figure definition across four workflows:

1. **Standard Julia REPL** — persistent named handles, non-blocking viewer updates, zoom preserved across edits.
2. **VS Code Julia extension** — cell/file execution with PNG snapshots via Julia's multimedia display interface (`MIME"image/png"`).
3. **Live editing & side-loading** — optional `Revise` extension and lock-free shared-memory viewer attachment (`Strata.ShmBridge`).
4. **Native deployment** — compile the same figure builder with `juliac --experimental --trim=safe` and `JULIA_CPU_TARGET=generic` into a portable Linux bundle.

## Target User Experience

```julia
## 1. Run once in a Julia REPL or VS Code Julia cell
using StrataPlots
session = viewer(:signals)
fig = figure!(session, :response)
ax = axis!(fig, :signal, xlabel="Time (s)", ylabel="Voltage (V)")
x = range(0, 10, length=100_000)
trace = lines!(ax, :measured, x, sin.(x), label="Measured")

## 2. Run repeatedly after zooming in the native window
frequency = 4.0
update!(trace, y=sin.(frequency .* x), color=:teal)
hline!(ax, :limit, 0.9, label="Limit")

## 3. Inspect and share the current view
limits(ax)
savefig(fig, "response.png")
display(snapshot(fig))
```

## Roadmap

See [docs/ROADMAP.md](docs/ROADMAP.md) and the [GitHub Milestones](https://github.com/dustinthomas/StrataPlots.jl/milestones) for the PR-by-PR plan (PR 01–08 Core Loop, PR 09–10 Composable Layers & Large Series, and Waves A–C chart families).

## License

Apache License 2.0 — see [LICENSE](LICENSE).
