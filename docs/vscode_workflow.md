# VS Code and Multimedia Display Workflow

StrataPlots.jl integrates with the standard [Julia VS Code extension](https://www.julia-vscode.org/docs/stable/userguide/runningcode/) without requiring a custom VS Code extension.

## Running the cell example

Open [examples/signals_lab_cells.jl](../examples/signals_lab_cells.jl) in VS Code:

1. Run **Julia: Start REPL**.
2. Execute cells sequentially with **Julia: Execute Code Cell in REPL** (`Alt+Enter` / `Shift+Enter`), a selection with **Julia: Execute Code in REPL**, or the whole script with **Julia: Execute File in REPL**.
3. Named handles (`viewer(:signals)`, `figure!`, `axis!`, `lines!`) are reused across repeated cell executions in the same persistent REPL session.

## Multimedia snapshots (`MIME"image/png"`)

`snapshot(fig)` renders headlessly via Strata's pure-Julia CPU rasterizer and implements Julia's standard multimedia display interface:

- `showable(MIME"image/png"(), snap) == true`
- `show(io, MIME"image/png"(), snap)` writes valid RGBA PNG bytes directly to the VS Code plot pane (supporting plot history and export).
- In terminals or when the VS Code plot pane is disabled, `show(io, MIME"text/plain"(), snap)` prints a concise summary (`FigureSnapshot(:response, 800x400, rev=...)`).
- For remote or headless sessions without a display server, call `savefig(fig, "response.png")` or `savefig(fig, "response.csv")` directly.
