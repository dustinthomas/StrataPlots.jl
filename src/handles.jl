"""
    ViewMode

Axis limit behavior mode: `VIEW_FIT`, `VIEW_MANUAL`, or `VIEW_FOLLOW`.
"""
@enum ViewMode::UInt8 begin
    VIEW_FIT    = 0x00
    VIEW_MANUAL = 0x01
    VIEW_FOLLOW = 0x02
end

"""
    AxisLimits(xmin, xmax, ymin, ymax)

Immutable `isbits` 2D axis viewport range.
"""
struct AxisLimits
    xmin::Float64
    xmax::Float64
    ymin::Float64
    ymax::Float64
end

"""
    LayerData

Concrete owned `Float64` coordinate buffers for a plotted trace.
"""
mutable struct LayerData
    xs::Vector{Float64}
    ys::Vector{Float64}
end

"""
    TraceHandle

Persistent handle to a line trace owned by an [`AxisHandle`](@ref).
"""
mutable struct TraceHandle
    name::Symbol
    data::LayerData
    color::ColorRGBA
    label::String
    stroke_w::Float32
    revision::UInt64
    parent_dirty::Base.RefValue{Bool}
    parent_rev::Base.RefValue{UInt64}
end

"""
    RuleHandle

Persistent handle to a horizontal (`axis == 0x01`) or vertical (`axis == 0x00`) reference line.
"""
mutable struct RuleHandle
    name::Symbol
    axis::UInt8
    value::Float64
    color::ColorRGBA
    label::String
    revision::UInt64
    parent_dirty::Base.RefValue{Bool}
    parent_rev::Base.RefValue{UInt64}
end

"""
    AxisHandle

Persistent handle to an axis and its concrete prepared Strata plot render state.
"""
mutable struct AxisHandle
    name::Symbol
    title::String
    xlabel::String
    ylabel::String
    mode::ViewMode
    traces::Vector{TraceHandle}
    trace_index::Dict{Symbol, Int}
    rules::Vector{RuleHandle}
    rule_index::Dict{Symbol, Int}
    views::Vector{PlotSeriesView}
    markers::Vector{PlotMarker}
    cfg::PlotConfig
    state::PlotState
    wid::WidgetID
    dirty::Base.RefValue{Bool}
    revision::Base.RefValue{UInt64}
    next_auto_id::Int
end

"""
    FigureHandle

Persistent handle to a figure containing one or more named [`AxisHandle`](@ref)s.
"""
mutable struct FigureHandle
    name::Symbol
    title::String
    width::Int
    height::Int
    axes::Vector{AxisHandle}
    axis_index::Dict{Symbol, Int}
    revision::UInt64
end

"""
    PlotSession

Named registry container for persistent [`FigureHandle`](@ref)s.
"""
mutable struct PlotSession
    name::Symbol
    figures::Vector{FigureHandle}
    fig_index::Dict{Symbol, Int}
    closed::Bool
end

const _SESSION_REGISTRY = Dict{Symbol, PlotSession}()

# ---------------------------------------------------------------------------
# Input sanitization & validation (always outside frame loop)
# ---------------------------------------------------------------------------

function _sanitize_scalar(v)::Float64
    v === missing && return NaN
    fv = Float64(v)
    return isfinite(fv) ? fv : NaN
end

function _sanitize_vector(vals, layer_name::Symbol, axis_label::String)::Vector{Float64}
    n = length(vals)
    n >= 1 || throw(ArgumentError("Layer :$layer_name received empty $axis_label data"))
    out = Vector{Float64}(undef, n)
    i = 1
    for v in vals
        @inbounds out[i] = _sanitize_scalar(v)
        i += 1
    end
    return out
end

function _validate_xy_lengths(layer_name::Symbol, nx::Int, ny::Int)::Nothing
    nx == ny && return nothing
    throw(DimensionMismatch("Layer :$layer_name x/y length mismatch: length(x)=$nx, length(y)=$ny"))
end

function _validate_rule_value(layer_name::Symbol, v::Real)::Float64
    fv = Float64(v)
    isfinite(fv) || throw(ArgumentError("Layer :$layer_name requires a finite rule value, got $v"))
    return fv
end

function _mark_axis_dirty!(dirty::Base.RefValue{Bool}, rev::Base.RefValue{UInt64})::Nothing
    dirty[] = true
    rev[] += UInt64(1)
    return nothing
end

function _rebuild_index!(idx::Dict{Symbol, Int}, items)::Nothing
    empty!(idx)
    for i in eachindex(items)
        idx[items[i].name] = i
    end
    return nothing
end

# ---------------------------------------------------------------------------
# Session / Figure / Axis / Layer construction (idempotent by name)
# ---------------------------------------------------------------------------

"""
    viewer(name::Symbol = :default) -> PlotSession

Return an existing named `PlotSession` or create a new one.
"""
function viewer(name::Symbol = :default)::PlotSession
    existing = get(_SESSION_REGISTRY, name, nothing)
    if existing !== nothing && !existing.closed
        return existing
    end
    sess = PlotSession(name, FigureHandle[], Dict{Symbol, Int}(), false)
    _SESSION_REGISTRY[name] = sess
    return sess
end

"""
    figure!(session::PlotSession, name::Symbol; title = "", width = 960, height = 600) -> FigureHandle

Get or create a named figure within `session`. Rerunning reuses the existing handle.
"""
function figure!(session::PlotSession, name::Symbol;
                 title::AbstractString = "",
                 width::Int = 960,
                 height::Int = 600)::FigureHandle
    session.closed && throw(ArgumentError("Session :$(session.name) is closed"))
    width >= 64 || throw(ArgumentError("Figure width must be >= 64, got $width"))
    height >= 64 || throw(ArgumentError("Figure height must be >= 64, got $height"))
    pos = get(session.fig_index, name, 0)
    if pos > 0
        fig = session.figures[pos]
        isempty(title) || (fig.title = String(title))
        fig.width = width
        fig.height = height
        return fig
    end
    fig = FigureHandle(name, String(title), width, height, AxisHandle[], Dict{Symbol, Int}(), UInt64(0))
    push!(session.figures, fig)
    session.fig_index[name] = length(session.figures)
    return fig
end

function _make_axis_config(ax::AxisHandle)::PlotConfig
    return PlotConfig(
        title = ax.title,
        x_label = ax.xlabel,
        y_label = ax.ylabel,
        markers = ax.markers,
        decimate = true,
    )
end

"""
    axis!(fig::FigureHandle, name::Symbol; xlabel = "", ylabel = "", title = "", mode = VIEW_FIT) -> AxisHandle

Get or create a named axis within `fig`. Preserves existing zoom and traces when reused.
"""
function axis!(fig::FigureHandle, name::Symbol;
               xlabel::AbstractString = "",
               ylabel::AbstractString = "",
               title::AbstractString = "",
               mode::ViewMode = VIEW_FIT)::AxisHandle
    pos = get(fig.axis_index, name, 0)
    if pos > 0
        ax = fig.axes[pos]
        ax.xlabel = String(xlabel)
        ax.ylabel = String(ylabel)
        ax.title = String(title)
        ax.mode = mode
        ax.dirty[] = true
        return ax
    end
    ax = AxisHandle(
        name, String(title), String(xlabel), String(ylabel), mode,
        TraceHandle[], Dict{Symbol, Int}(),
        RuleHandle[], Dict{Symbol, Int}(),
        PlotSeriesView[], PlotMarker[],
        PlotConfig(title = String(title), x_label = String(xlabel), y_label = String(ylabel)),
        PlotState(),
        widget_id("$(fig.name)_$(name)"),
        Ref(true), Ref(UInt64(0)), 1,
    )
    push!(fig.axes, ax)
    fig.axis_index[name] = length(fig.axes)
    fig.revision += UInt64(1)
    return ax
end

function _next_auto_name!(ax::AxisHandle, prefix::String)::Symbol
    sym = Symbol(prefix, ax.next_auto_id)
    ax.next_auto_id += 1
    return sym
end

"""
    lines!(ax::AxisHandle, name::Symbol, x, y; label = "", color = :teal, stroke_w = 2.0f0) -> TraceHandle
    lines!(ax::AxisHandle, x, y; label = "", color = :teal, stroke_w = 2.0f0) -> TraceHandle

Add or update a line trace on `ax`. Named calls reuse the existing handle; unnamed calls append.
"""
function lines!(ax::AxisHandle, name::Symbol, x, y;
                label::AbstractString = "",
                color = :teal,
                stroke_w::Real = 2.0f0)::TraceHandle
    _validate_xy_lengths(name, length(x), length(y))
    xs = _sanitize_vector(x, name, "x")
    ys = _sanitize_vector(y, name, "y")
    col = resolve_color(color)
    sw = Float32(stroke_w)
    lbl = isempty(label) ? String(name) : String(label)

    pos = get(ax.trace_index, name, 0)
    if pos > 0
        tr = ax.traces[pos]
        tr.data = LayerData(xs, ys)
        tr.color = col
        tr.label = lbl
        tr.stroke_w = sw
        tr.revision += UInt64(1)
        _mark_axis_dirty!(ax.dirty, ax.revision)
        return tr
    end
    tr = TraceHandle(name, LayerData(xs, ys), col, lbl, sw, UInt64(1), ax.dirty, ax.revision)
    push!(ax.traces, tr)
    ax.trace_index[name] = length(ax.traces)
    _mark_axis_dirty!(ax.dirty, ax.revision)
    return tr
end

function lines!(ax::AxisHandle, x, y;
                label::AbstractString = "",
                color = :teal,
                stroke_w::Real = 2.0f0)::TraceHandle
    return lines!(ax, _next_auto_name!(ax, "_line_"), x, y; label = label, color = color, stroke_w = stroke_w)
end

function _rule!(ax::AxisHandle, name::Symbol, axis_code::UInt8, val::Real;
                label::AbstractString = "",
                color = :amber)::RuleHandle
    fv = _validate_rule_value(name, val)
    col = resolve_color(color)
    lbl = isempty(label) ? String(name) : String(label)

    pos = get(ax.rule_index, name, 0)
    if pos > 0
        rh = ax.rules[pos]
        rh.axis = axis_code
        rh.value = fv
        rh.color = col
        rh.label = lbl
        rh.revision += UInt64(1)
        _mark_axis_dirty!(ax.dirty, ax.revision)
        return rh
    end
    rh = RuleHandle(name, axis_code, fv, col, lbl, UInt64(1), ax.dirty, ax.revision)
    push!(ax.rules, rh)
    ax.rule_index[name] = length(ax.rules)
    _mark_axis_dirty!(ax.dirty, ax.revision)
    return rh
end

"""
    hline!(ax::AxisHandle, name::Symbol, y::Real; label = "", color = :amber) -> RuleHandle

Add or update a named horizontal reference line at `y`.
"""
function hline!(ax::AxisHandle, name::Symbol, y::Real;
                label::AbstractString = "",
                color = :amber)::RuleHandle
    return _rule!(ax, name, 0x01, y; label = label, color = color)
end

"""
    vline!(ax::AxisHandle, name::Symbol, x::Real; label = "", color = :amber) -> RuleHandle

Add or update a named vertical reference line at `x`.
"""
function vline!(ax::AxisHandle, name::Symbol, x::Real;
                label::AbstractString = "",
                color = :amber)::RuleHandle
    return _rule!(ax, name, 0x00, x; label = label, color = color)
end

# ---------------------------------------------------------------------------
# Atomic updates (validate completely before mutating)
# ---------------------------------------------------------------------------

"""
    update!(trace::TraceHandle; x = nothing, y = nothing, color = nothing, label = nothing) -> TraceHandle

Atomically update `trace`. Invalid inputs throw naming `trace.name` and leave previous data,
revision, and view state intact.
"""
function update!(trace::TraceHandle;
                 x = nothing,
                 y = nothing,
                 color = nothing,
                 label = nothing)::TraceHandle
    new_xs = x === nothing ? trace.data.xs : _sanitize_vector(x, trace.name, "x")
    new_ys = y === nothing ? trace.data.ys : _sanitize_vector(y, trace.name, "y")
    _validate_xy_lengths(trace.name, length(new_xs), length(new_ys))
    new_col = color === nothing ? trace.color : resolve_color(color)
    new_lbl = label === nothing ? trace.label : String(label)

    trace.data.xs = new_xs
    trace.data.ys = new_ys
    trace.color = new_col
    trace.label = new_lbl
    trace.revision += UInt64(1)
    _mark_axis_dirty!(trace.parent_dirty, trace.parent_rev)
    return trace
end

"""
    update!(rule::RuleHandle; value = nothing, color = nothing, label = nothing) -> RuleHandle

Atomically update a reference line rule.
"""
function update!(rule::RuleHandle;
                 value = nothing,
                 color = nothing,
                 label = nothing)::RuleHandle
    new_val = value === nothing ? rule.value : _validate_rule_value(rule.name, value)
    new_col = color === nothing ? rule.color : resolve_color(color)
    new_lbl = label === nothing ? rule.label : String(label)

    rule.value = new_val
    rule.color = new_col
    rule.label = new_lbl
    rule.revision += UInt64(1)
    _mark_axis_dirty!(rule.parent_dirty, rule.parent_rev)
    return rule
end

"""
    plot(x, y; session = :default, figure = :quick, axis = :main, title = "", xlabel = "", ylabel = "", label = "", color = :teal) -> FigureHandle

Convenience one-liner creating or updating a single-trace figure handle.
"""
function plot(x, y;
              session::Symbol = :default,
              figure::Symbol = :quick,
              axis::Symbol = :main,
              title::AbstractString = "",
              xlabel::AbstractString = "",
              ylabel::AbstractString = "",
              label::AbstractString = "",
              color = :teal)::FigureHandle
    sess = viewer(session)
    fig = figure!(sess, figure; title = title)
    ax = axis!(fig, axis; xlabel = xlabel, ylabel = ylabel, title = title)
    lines!(ax, :series, x, y; label = label, color = color)
    return fig
end

# ---------------------------------------------------------------------------
# Limits, removal, clearing, closing
# ---------------------------------------------------------------------------

"""
    limits(ax::AxisHandle) -> AxisLimits

Return the current axis limits (manual zoom range if zoomed, else fitted data bounds).
"""
function limits(ax::AxisHandle)::AxisLimits
    prepare_axis!(ax)
    if ax.state.is_zoomed
        d = ax.state.zoom_domain
        return AxisLimits(d.x_min, d.x_max, d.y_min, d.y_max)
    end
    d = compute_plot_bounds(ax.views, ax.cfg)
    return AxisLimits(d.x_min, d.x_max, d.y_min, d.y_max)
end

"""
    set_limits!(ax::AxisHandle, xmin, xmax, ymin, ymax) -> AxisHandle

Set explicit manual limits on `ax` and switch its mode to `VIEW_MANUAL`.
"""
function set_limits!(ax::AxisHandle, xmin::Real, xmax::Real, ymin::Real, ymax::Real)::AxisHandle
    x0, x1, y0, y1 = Float64(xmin), Float64(xmax), Float64(ymin), Float64(ymax)
    (isfinite(x0) && isfinite(x1) && isfinite(y0) && isfinite(y1)) ||
        throw(ArgumentError("Axis :$(ax.name) limits must be finite"))
    x1 > x0 || throw(ArgumentError("Axis :$(ax.name) requires xmax > xmin"))
    y1 > y0 || throw(ArgumentError("Axis :$(ax.name) requires ymax > ymin"))
    ax.mode = VIEW_MANUAL
    ax.state.is_zoomed = true
    ax.state.zoom_domain = PlotDomain(x0, x1, y0, y1)
    return ax
end

"""
    reset_limits!(ax::AxisHandle) -> AxisHandle

Clear manual zoom and return `ax` to `VIEW_FIT`.
"""
function reset_limits!(ax::AxisHandle)::AxisHandle
    ax.mode = VIEW_FIT
    reset_plot_zoom!(ax.state)
    return ax
end

"""
    remove!(parent, name::Symbol) -> Bool

Remove a named layer, axis, or figure from `parent`. Returns `true` if removed.
"""
function remove!(ax::AxisHandle, name::Symbol)::Bool
    tpos = get(ax.trace_index, name, 0)
    if tpos > 0
        deleteat!(ax.traces, tpos)
        _rebuild_index!(ax.trace_index, ax.traces)
        _mark_axis_dirty!(ax.dirty, ax.revision)
        return true
    end
    rpos = get(ax.rule_index, name, 0)
    if rpos > 0
        deleteat!(ax.rules, rpos)
        _rebuild_index!(ax.rule_index, ax.rules)
        _mark_axis_dirty!(ax.dirty, ax.revision)
        return true
    end
    return false
end

function remove!(fig::FigureHandle, name::Symbol)::Bool
    pos = get(fig.axis_index, name, 0)
    pos == 0 && return false
    deleteat!(fig.axes, pos)
    _rebuild_index!(fig.axis_index, fig.axes)
    fig.revision += UInt64(1)
    return true
end

function remove!(session::PlotSession, name::Symbol)::Bool
    pos = get(session.fig_index, name, 0)
    pos == 0 && return false
    deleteat!(session.figures, pos)
    _rebuild_index!(session.fig_index, session.figures)
    return true
end

"""
    clear!(ax::AxisHandle) -> AxisHandle
    clear!(fig::FigureHandle) -> FigureHandle

Remove all layers from an axis or all axes from a figure.
"""
function Strata.clear!(ax::AxisHandle)::AxisHandle
    empty!(ax.traces)
    empty!(ax.trace_index)
    empty!(ax.rules)
    empty!(ax.rule_index)
    _mark_axis_dirty!(ax.dirty, ax.revision)
    return ax
end

function Strata.clear!(fig::FigureHandle)::FigureHandle
    empty!(fig.axes)
    empty!(fig.axis_index)
    fig.revision += UInt64(1)
    return fig
end

"""
    close!(session::PlotSession) -> Nothing

Close `session` and remove it from the active session registry.
"""
function close!(session::PlotSession)::Nothing
    session.closed = true
    empty!(session.figures)
    empty!(session.fig_index)
    if get(_SESSION_REGISTRY, session.name, nothing) === session
        delete!(_SESSION_REGISTRY, session.name)
    end
    return nothing
end

# ---------------------------------------------------------------------------
# Concrete prepared render state & 0 B/frame steady-state rendering
# ---------------------------------------------------------------------------

"""
    prepare_axis!(ax::AxisHandle) -> Nothing

Synchronize prepared `PlotSeriesView`, `PlotMarker`, and `PlotConfig` only when dirty.
Allocates `0` bytes when clean.
"""
function prepare_axis!(ax::AxisHandle)::Nothing
    ax.dirty[] || return nothing
    empty!(ax.views)
    for tr in ax.traces
        push!(ax.views, PlotSeriesView(tr.data.xs, tr.data.ys, tr.color;
                                       label = tr.label, stroke_w = tr.stroke_w))
    end
    empty!(ax.markers)
    for rh in ax.rules
        push!(ax.markers, PlotMarker(rh.axis, rh.value; color = rh.color, label = rh.label))
    end
    ax.cfg = _make_axis_config(ax)
    ax.dirty[] = false
    return nothing
end

"""
    render_figure!(list::DrawList, ui::UIContext, fig::FigureHandle; width, height) -> Nothing

Render `fig` into `list`. Allocates `0` bytes per frame once prepared state is clean.
"""
function render_figure!(list::DrawList, ui::UIContext, fig::FigureHandle;
                        width::Float32 = Float32(fig.width),
                        height::Float32 = Float32(fig.height))::Nothing
    reset!(list)
    begin_frame!(ui, Rect(0.0f0, 0.0f0, width, height), 0.016f0)
    n = length(fig.axes)
    if n == 1
        @inbounds ax = fig.axes[1]
        prepare_axis!(ax)
        ui_plot!(ui, ax.wid, ax.state, ax.views, ax.cfg; width = width, height = height)
    elseif n > 1
        gap = 8.0f0
        ax_h = (height - gap * Float32(n - 1)) / Float32(n)
        begin_vstack!(ui; gap = gap, padding = Edges(0.0f0), weight = 1.0f0)
        for i in 1:n
            @inbounds ax = fig.axes[i]
            prepare_axis!(ax)
            ui_plot!(ui, ax.wid, ax.state, ax.views, ax.cfg; width = width, height = ax_h, weight = 1.0f0)
        end
        end_container!(ui)
    end
    end_frame!(ui, list)
    return nothing
end

# ---------------------------------------------------------------------------
# Concise text representations
# ---------------------------------------------------------------------------

Base.show(io::IO, s::PlotSession) =
    print(io, "PlotSession(:", s.name, ", figures=", length(s.figures), s.closed ? ", closed" : "", ")")

Base.show(io::IO, f::FigureHandle) =
    print(io, "FigureHandle(:", f.name, ", axes=", length(f.axes), ", rev=", f.revision, ")")

Base.show(io::IO, a::AxisHandle) =
    print(io, "AxisHandle(:", a.name, ", traces=", length(a.traces), ", rules=", length(a.rules), ", mode=", a.mode, ")")

Base.show(io::IO, t::TraceHandle) =
    print(io, "TraceHandle(:", t.name, ", n=", length(t.data.xs), ", rev=", t.revision, ")")

Base.show(io::IO, r::RuleHandle) =
    print(io, "RuleHandle(:", r.name, ", ", r.axis == 0x01 ? "y=" : "x=", r.value, ", rev=", r.revision, ")")
