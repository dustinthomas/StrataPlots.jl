"""
    FigureAppState

Concrete trim-safe application state wrapping a [`FigureHandle`](@ref).
"""
mutable struct FigureAppState
    fig::FigureHandle
    frame_count::Int64
    max_alloc_bytes::Int
end

_noop_app_step!(::FigureAppState, ::Float32)::Nothing = nothing

function _app_render_cb!(list::DrawList, state::FigureAppState, ui::UIContext,
                         w::Float32, h::Float32, metrics::AppMetrics)::Nothing
    render_figure!(list, ui, state.fig; width = w, height = h)
    return nothing
end

function _app_step_cb!(state::FigureAppState, ::InputState, dt::Float32,
                       ::Float32, ::Float32)::Nothing
    state.frame_count += Int64(1)
    return nothing
end

"""
    run_figure_app!(fig::FigureHandle; config = AppConfig(...), metrics = AppMetrics()) -> Nothing

Run `fig` inside Strata's native application shell (`Strata.run_app!`).
Trim-safe: zero `Revise`, zero `Task`, zero `sleep()`.
"""
function run_figure_app!(fig::FigureHandle;
                         config::AppConfig = AppConfig(
                             title = isempty(fig.title) ? "StrataPlots" : fig.title,
                             width = fig.width,
                             height = fig.height,
                         ),
                         metrics::AppMetrics = AppMetrics())::Nothing
    state = FigureAppState(fig, Int64(0), 0)
    run_app!(state, _app_render_cb!; config = config, step_fn = _app_step_cb!, metrics = metrics)
    return nothing
end

"""
    run_figure_headless!(fig::FigureHandle; width = fig.width, height = fig.height, frames = 10, step_fn = _noop_app_step!) -> Tuple{Int, Int64}

Execute `frames` headless CPU frames of `fig` after warmup and return
`(max_steady_alloc_bytes, frame_count)`. Trim-safe and requires no display server.
"""
function run_figure_headless!(fig::FigureHandle;
                              width::Int = fig.width,
                              height::Int = fig.height,
                              frames::Int = 10,
                              step_fn::F = _noop_app_step!)::Tuple{Int, Int64} where {F}
    w32 = Float32(width)
    h32 = Float32(height)
    atlas = empty_sdf_atlas()
    ui = UIContext(atlas, InputState())
    list = DrawList(32768)
    fb = Framebuffer(width, height)
    state = FigureAppState(fig, Int64(0), 0)

    # Warmup frames prepare concrete plot state outside steady measurement
    render_figure!(list, ui, state.fig; width = w32, height = h32)
    render_figure!(list, ui, state.fig; width = w32, height = h32)
    clear!(fb, rgba(15, 23, 42))
    execute!(fb, list, atlas)

    max_alloc = 0
    n_frames = max(frames, 1)
    for _ in 1:n_frames
        step_fn(state, 0.016f0)
        b = @allocated render_figure!(list, ui, state.fig; width = w32, height = h32)
        b > max_alloc && (max_alloc = b)
        clear!(fb, rgba(15, 23, 42))
        execute!(fb, list, atlas)
        state.frame_count += Int64(1)
    end
    state.max_alloc_bytes = max_alloc
    return (max_alloc, state.frame_count)
end
