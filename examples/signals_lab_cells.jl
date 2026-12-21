# %% Setup session, figure, axis, and initial signal
using StrataPlots

session = viewer(:signals)
fig = figure!(session, :response; title = "Signal Response", width = 800, height = 400)
ax = axis!(fig, :signal; xlabel = "Time (s)", ylabel = "Voltage (V)")
x = range(0, 10, length = 10_000)
trace = lines!(ax, :measured, x, sin.(x); label = "Measured", color = :teal)

# %% Update frequency while preserving manual zoom
set_limits!(ax, 1.0, 5.0, -1.2, 1.2)
frequency = 4.0
update!(trace; y = sin.(frequency .* x), color = :blue)
hline!(ax, :limit, 0.9; label = "Limit", color = :amber)

# %% Inspect limits and display headless PNG snapshot
println("Limits: ", limits(ax))
snap = snapshot(fig)
println("Snapshot: ", sprint(show, MIME"text/plain"(), snap))
display(snap)
