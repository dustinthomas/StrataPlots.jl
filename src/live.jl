"""
    LivePlotHandle

Handle managing live transform execution with error isolation and deduplicated error logging.
Never referenced by trimmed native application entry points.
"""
mutable struct LivePlotHandle{S, F}
    fig::FigureHandle
    state::S
    transform_fn::F
    running::Bool
    frame_count::Int
    error_count::Int
    last_error_key::String
    logged_errors::Int
    before_step::Function
end

_noop_before_step(::LivePlotHandle)::Nothing = nothing

function _record_live_error!(lh::LivePlotHandle, err, err_io::IO)::Nothing
    msg = sprint(showerror, err)
    lh.error_count += 1
    if msg != lh.last_error_key
        lh.last_error_key = msg
        lh.logged_errors += 1
        println(err_io, "StrataPlots live step error: ", msg)
        flush(err_io)
    end
    return nothing
end

"""
    step_live_figure!(lh::LivePlotHandle; err_io::IO = stderr) -> Bool

Run one live transform step in the latest method world (`Base.invokelatest`).
On error, logs once per distinct error message and preserves the previous valid figure
data, revision, and manual zoom intact. Returns `true` on success.
"""
function step_live_figure!(lh::LivePlotHandle; err_io::IO = stderr)::Bool
    lh.running || return false
    try
        lh.before_step(lh)
        Base.invokelatest(lh.transform_fn, lh.fig, lh.state)
        lh.last_error_key = ""
        lh.frame_count += 1
        return true
    catch err
        _record_live_error!(lh, err, err_io)
        return false
    end
end

"""
    run_live_figure!(fig::FigureHandle, state, transform_fn; headless_frames = 0, before_step = _noop_before_step, err_io = stderr) -> LivePlotHandle

Start a live plot session wrapping `fig`, `state`, and `transform_fn(fig, state)`.
When `headless_frames > 0`, steps synchronously `headless_frames` times.
"""
function run_live_figure!(fig::FigureHandle, state, transform_fn;
                          headless_frames::Int = 0,
                          before_step::Function = _noop_before_step,
                          err_io::IO = stderr)::LivePlotHandle
    lh = LivePlotHandle(fig, state, transform_fn, true, 0, 0, "", 0, before_step)
    for _ in 1:headless_frames
        step_live_figure!(lh; err_io = err_io)
    end
    return lh
end

"""
    stop_live_figure!(lh::LivePlotHandle) -> Nothing

Stop `lh` cleanly so the same figure or session can be restarted later.
"""
function stop_live_figure!(lh::LivePlotHandle)::Nothing
    lh.running = false
    return nothing
end

"""
    run_live_revise!(fig::FigureHandle, state, transform_fn; kwargs...)

Start a `Revise`-backed live plot session. Requires `using Revise` so
`StrataPlotsReviseExt` is loaded.
"""
function run_live_revise! end
