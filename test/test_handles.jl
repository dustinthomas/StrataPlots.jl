@testset "Named figure, axis, and line handles" begin
    # 100x rerun stability
    sess = viewer(:handles_test)
    @test viewer(:handles_test) === sess
    fig = figure!(sess, :response; title = "Response", width = 800, height = 400)
    ax = axis!(fig, :signal; xlabel = "Time (s)", ylabel = "Voltage (V)")
    x = range(0, 10, length = 1000)
    tr = lines!(ax, :measured, x, sin.(x); label = "Measured", color = :teal)
    rh = hline!(ax, :limit, 0.9; label = "Limit", color = :amber)

    for k in 1:100
        s2 = viewer(:handles_test)
        f2 = figure!(s2, :response; title = "Response")
        a2 = axis!(f2, :signal; xlabel = "Time (s)", ylabel = "Voltage (V)")
        t2 = lines!(a2, :measured, x, sin.(Float64(k) * 0.01 .* x); label = "Measured", color = :teal)
        r2 = hline!(a2, :limit, 0.9; label = "Limit", color = :amber)
        @test s2 === sess
        @test f2 === fig
        @test a2 === ax
        @test t2 === tr
        @test r2 === rh
    end
    @test length(sess.figures) == 1
    @test length(fig.axes) == 1
    @test length(ax.traces) == 1
    @test length(ax.rules) == 1

    # Atomic update rollback & error names offending layer
    prev_rev = tr.revision
    prev_axis_rev = ax.revision[]
    prev_y1 = tr.data.ys[1]
    err = try
        update!(tr; y = [1.0, 2.0, 3.0])
        nothing
    catch e
        e
    end
    @test err isa DimensionMismatch
    @test occursin("measured", sprint(showerror, err))
    @test tr.revision == prev_rev
    @test ax.revision[] == prev_axis_rev
    @test length(tr.data.ys) == 1000
    @test tr.data.ys[1] == prev_y1

    @test_throws ArgumentError update!(tr; x = Float64[])
    @test_throws ArgumentError update!(rh; value = NaN)
    @test rh.value == 0.9
    update!(rh; value = 0.5, color = :red, label = "NewLimit")
    @test rh.value == 0.5 && rh.color == resolve_color(:red) && rh.label == "NewLimit"

    # Manual zoom survives compatible updates
    set_limits!(ax, 2.0, 4.0, -0.5, 0.5)
    @test ax.mode == VIEW_MANUAL
    @test limits(ax) == AxisLimits(2.0, 4.0, -0.5, 0.5)
    update!(tr; y = sin.(4.0 .* x), color = :blue, label = "Updated")
    @test tr.label == "Updated"
    @test tr.color == resolve_color(:blue)
    @test limits(ax) == AxisLimits(2.0, 4.0, -0.5, 0.5)

    @test_throws ArgumentError set_limits!(ax, 4.0, 2.0, 0.0, 1.0)
    @test_throws ArgumentError set_limits!(ax, 0.0, 1.0, 2.0, 1.0)
    @test_throws ArgumentError set_limits!(ax, NaN, 1.0, 0.0, 1.0)

    # Reset limits returns to fit
    reset_limits!(ax)
    @test ax.mode == VIEW_FIT
    lim = limits(ax)
    @test lim.xmin <= 0.0 && lim.xmax >= 10.0

    # Sanitization of missing & nonfinite samples outside frame loop
    tr_gap = lines!(ax, :gaps, [1.0, 2.0, 3.0, 4.0], [0.0, missing, Inf, 1.0])
    @test isnan(tr_gap.data.ys[2])
    @test isnan(tr_gap.data.ys[3])
    @test tr_gap.data.ys[4] == 1.0

    # Unnamed lines! appends; vline! adds vertical rule
    u1 = lines!(ax, [0.0, 1.0], [0.0, 1.0])
    u2 = lines!(ax, [0.0, 1.0], [1.0, 0.0])
    @test u1 !== u2
    vr = vline!(ax, :cursor, 5.0; color = :purple)
    @test vr.axis == 0x00 && vr.value == 5.0
    vline!(ax, :cursor, 6.0)
    @test vr.value == 6.0

    # 0 B/frame steady-state rendering (single axis & multi-axis)
    atlas = empty_sdf_atlas()
    ui = UIContext(atlas, InputState())
    list = DrawList(32768)
    render_figure!(list, ui, fig; width = 800.0f0, height = 400.0f0)
    render_figure!(list, ui, fig; width = 800.0f0, height = 400.0f0)
    @test (@allocated render_figure!(list, ui, fig; width = 800.0f0, height = 400.0f0)) == 0
    @test length(list) > 20

    # Multi-axis figure
    ax2 = axis!(fig, :aux; xlabel = "t", ylabel = "v")
    lines!(ax2, :s2, [0.0, 1.0, 2.0], [0.0, 1.0, 0.0])
    render_figure!(list, ui, fig; width = 800.0f0, height = 400.0f0)
    render_figure!(list, ui, fig; width = 800.0f0, height = 400.0f0)
    @test (@allocated render_figure!(list, ui, fig; width = 800.0f0, height = 400.0f0)) == 0

    # Concise text representations
    @test occursin("PlotSession", sprint(show, sess))
    @test occursin("FigureHandle", sprint(show, fig))
    @test occursin("AxisHandle", sprint(show, ax))
    @test occursin("TraceHandle", sprint(show, tr))
    @test occursin("RuleHandle", sprint(show, rh))
    @test occursin("x=", sprint(show, vr))

    # Remove, clear, plot one-liner, close
    @test remove!(ax, :gaps) == true
    @test remove!(ax, :gaps) == false
    @test remove!(ax, :cursor) == true
    @test remove!(ax, :cursor) == false
    clear!(ax)
    @test isempty(ax.traces) && isempty(ax.rules)
    @test remove!(fig, :aux) == true
    @test remove!(fig, :aux) == false
    clear!(fig)
    @test isempty(fig.axes)
    @test remove!(sess, :response) == true
    @test remove!(sess, :response) == false

    qf = plot([0.0, 1.0, 2.0], [0.0, 2.0, 1.0]; session = :quick_test, title = "Quick")
    @test length(qf.axes) == 1
    close!(viewer(:quick_test))
    close!(sess)
    @test sess.closed
    @test_throws ArgumentError figure!(sess, :after_close)

    # Reopening after close returns a fresh session
    fresh = viewer(:handles_test)
    @test fresh !== sess && !fresh.closed
    close!(fresh)
end
