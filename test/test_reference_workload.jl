@testset "Color resolution" begin
    @test resolve_color(:teal) == rgba(20, 184, 166)
    @test resolve_color(:orange) == rgba(251, 146, 60)
    @test resolve_color(:blue) == rgba(56, 189, 248)
    @test resolve_color(:red) == rgba(248, 113, 113)
    @test resolve_color(:green) == rgba(52, 211, 153)
    @test resolve_color(:amber) == rgba(245, 158, 11)
    @test resolve_color(:purple) == rgba(167, 139, 250)
    @test resolve_color(:gray) == rgba(148, 163, 184)
    @test resolve_color(:white) == rgba(248, 250, 252)
    @test resolve_color(:black) == rgba(15, 23, 42)
    raw = rgba(10, 20, 30)
    @test resolve_color(raw) == raw
    @test_throws ArgumentError resolve_color(:nonexistent_color)
end

@testset "Reference signal workload (0 B/frame & static dispatch)" begin
    @test_throws ArgumentError build_reference_workload(1)
    @test_throws ArgumentError build_reference_workload(10; width = 32)
    @test_throws ArgumentError build_reference_workload(10; height = 32)

    w = build_reference_workload(10_000; width = 800, height = 400, frequency = 1.0)
    @test length(w.xs) == 10_000
    @test length(w.ys) == 10_000
    @test w.frequency == 1.0

    @test_throws ArgumentError update_reference_signal!(w, NaN)
    @test_throws ArgumentError update_reference_signal!(w, Inf)
    @test w.frequency == 1.0

    update_reference_signal!(w, 4.0)
    @test w.frequency == 4.0
    @test isapprox(w.ys[1], 0.0; atol = 1e-12)
    @test isapprox(w.ys[end], sin(40.0); atol = 1e-10)
    @test (@allocated update_reference_signal!(w, 4.0)) == 0

    # Warmup and verify 0 B/frame steady-state draw-list preparation
    render_reference_drawlist!(w)
    render_reference_drawlist!(w)
    @test (@allocated render_reference_drawlist!(w)) == 0
    @test length(w.list) > 50
    @test length(w.list) <= 2 * 800 + 256

    # Verify rasterization emits non-background pixels
    rasterize_reference!(w)
    bg = rgba(15, 23, 42)
    @test any(!=(bg), w.fb.pixels)

    # Verify peak preservation under decimation
    w_peak = build_reference_workload(100_000; width = 800, height = 400, frequency = 1.0)
    w_peak.ys[25_000] = 500.0
    w_peak.ys[75_000] = -250.0
    render_reference_drawlist!(w_peak)
    render_reference_drawlist!(w_peak)
    @test (@allocated render_reference_drawlist!(w_peak)) == 0
    dom = compute_plot_bounds(w_peak.views, w_peak.cfg)
    @test dom.y_max >= 500.0
    @test dom.y_min <= -250.0

    # Verify static dispatch via code_typed
    typed = code_typed(render_reference_drawlist!, (ReferenceSignalWorkload,))
    @test length(typed) == 1
    ci, ret_type = typed[1]
    @test ret_type === Nothing
    for stmt in ci.code
        if stmt isa Expr && stmt.head === :call
            @test !(stmt.args[1] === Core.apply_type)
        end
    end
    @test !any(t -> t === Any, ci.slottypes)
end
