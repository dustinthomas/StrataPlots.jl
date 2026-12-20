"""
    ReferenceSignalWorkload

Preallocated concrete render state reproducing Strata's 100K-sample signal plot
with `0 B/frame` steady-state draw-list preparation.
"""
mutable struct ReferenceSignalWorkload
    xs::Vector{Float64}
    ys::Vector{Float64}
    views::Vector{PlotSeriesView}
    cfg::PlotConfig
    state::PlotState
    list::DrawList
    ui::UIContext
    fb::Framebuffer
    atlas::SDFFontAtlas
    wid::WidgetID
    width::Float32
    height::Float32
    frequency::Float64
end

"""
    build_reference_workload(n::Int = 100_000; width::Int = 960, height::Int = 540, frequency::Float64 = 1.0) -> ReferenceSignalWorkload

Allocate and initialize a concrete `ReferenceSignalWorkload` with `n` samples.
"""
function build_reference_workload(n::Int = 100_000;
                                  width::Int = 960,
                                  height::Int = 540,
                                  frequency::Float64 = 1.0)::ReferenceSignalWorkload
    n >= 2 || throw(ArgumentError("Sample count must be >= 2, got $n"))
    width >= 64 || throw(ArgumentError("Width must be >= 64, got $width"))
    height >= 64 || throw(ArgumentError("Height must be >= 64, got $height"))

    xs = Vector{Float64}(undef, n)
    ys = Vector{Float64}(undef, n)
    _fill_reference_signal!(xs, ys, frequency)

    views = PlotSeriesView[
        PlotSeriesView(xs, ys, resolve_color(:teal); label = "Measured", stroke_w = 2.0f0),
    ]
    markers = PlotMarker[
        PlotMarker(0x01, 0.9; color = resolve_color(:amber), label = "Limit"),
    ]
    cfg = PlotConfig(
        title = "Signal Response",
        x_label = "Time (s)",
        y_label = "Voltage (V)",
        markers = markers,
        decimate = true,
    )
    state = PlotState()
    atlas = empty_sdf_atlas()
    input = InputState()
    ui = UIContext(atlas, input)
    list = DrawList(32768)
    fb = Framebuffer(width, height)
    return ReferenceSignalWorkload(
        xs, ys, views, cfg, state, list, ui, fb, atlas,
        widget_id("ref_signal"), Float32(width), Float32(height), frequency,
    )
end

function _fill_reference_signal!(xs::Vector{Float64}, ys::Vector{Float64}, frequency::Float64)::Nothing
    n = length(xs)
    scale = 10.0 / Float64(n - 1)
    @inbounds for i in 1:n
        xv = Float64(i - 1) * scale
        xs[i] = xv
        ys[i] = sin(frequency * xv)
    end
    return nothing
end

"""
    update_reference_signal!(w::ReferenceSignalWorkload, frequency::Float64) -> Nothing

Update the signal samples in-place for `frequency` without reallocating plot buffers.
"""
function update_reference_signal!(w::ReferenceSignalWorkload, frequency::Float64)::Nothing
    isfinite(frequency) || throw(ArgumentError("Frequency must be finite, got $frequency"))
    w.frequency = frequency
    _fill_reference_signal!(w.xs, w.ys, frequency)
    return nothing
end

"""
    render_reference_drawlist!(w::ReferenceSignalWorkload) -> Nothing

Prepare one frame of draw commands into `w.list`. Allocates `0` bytes in steady state.
"""
function render_reference_drawlist!(w::ReferenceSignalWorkload)::Nothing
    reset!(w.list)
    begin_frame!(w.ui, Rect(0.0f0, 0.0f0, w.width, w.height), 0.016f0)
    ui_plot!(w.ui, w.wid, w.state, w.views, w.cfg; width = w.width, height = w.height)
    end_frame!(w.ui, w.list)
    return nothing
end

"""
    rasterize_reference!(w::ReferenceSignalWorkload) -> Nothing

Rasterize the prepared draw list in `w.list` onto `w.fb` using the pure-Julia CPU backend.
"""
function rasterize_reference!(w::ReferenceSignalWorkload)::Nothing
    clear!(w.fb, rgba(15, 23, 42))
    execute!(w.fb, w.list, w.atlas)
    return nothing
end
