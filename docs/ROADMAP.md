# StrataPlots.jl Roadmap

One concern per PR. The first eight PRs deliver the complete interactive development and native deployment loop. Subsequent PRs add composable layers, multi-resolution navigation, and chart families in Waves A, B, and C.

## Core Loop (v0.1.0)

| PR | Deliverable | Acceptance evidence |
| --- | --- | --- |
| 01 | Companion package skeleton and reference workload | Reproduce an existing Strata signal plot. Record build, update, render, and presentation measurements separately. |
| 02 | Named figure, axis and line handles | Rerun setup 100 times with stable counts. Bad updates roll back atomically. Zoom survives valid edits. |
| 03 | Native viewer and Julia attachment | REPL returns immediately. Busy Julia producer leaves viewer interactive. Close and reattach leak no resources. |
| 04 | Bidirectional controls and state | Slider changes reach Julia and update the matching trace. Test rapid edits, stale events, queue limits, and reconnection. |
| 05 | VS Code and multimedia display | Runnable cell-based example. Verify selection/cell/file execution, plot-pane PNG history, headless export, and terminal fallback. |
| 06 | Optional live code editing | Change a transform under `Revise`, recover from a thrown error, close and restart the same session. |
| 07 | Native application entry point | Compile the same figure builder with `--trim=safe`. Run without editor, `Revise`, worker, or Julia executable. Verify optional worker mode separately. |
| 08 | Portable packaging | Extract archive with no `julia` on `PATH`. Verify `JULIA_CPU_TARGET=generic`, fonts, interaction, startup, and CPU rendering. |

## Composable & Large Series (v0.2.0)

| PR | Deliverable | Acceptance evidence |
| --- | --- | --- |
| 09 | Composable layers, transforms and axes | Rebuild Meridian's forecast, filled signal, time ticks, and hover readout without application-specific drawing code. |
| 10 | Large-series navigation | Compare full-view and narrow zoom for 100K, 1M, and 10M samples. Preserve peaks, gaps, order, and accurate inspection. |

## Plot Coverage Waves

- **Wave A — Core chart families:** Curves & observations, uncertainty & comparison, categories & counts, matrices & images, live instrumentation.
- **Wave B — Scientific & statistical:** Statistical exploration, dense & spatial data, scientific fields, signal & control, time/finance/operations, radial & composition.
- **Wave C — Specialist & structured:** Multivariate & specialist views, structured & geographic data (via optional adapters).

Each chart family is ready when it ships with a documented example, numerical fixtures, update tests, appropriate interactions, export, and a native smoke test.
