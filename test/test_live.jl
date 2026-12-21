@testset "Optional live editing and error isolation" begin
    # Verify core package loads cleanly without Revise
    revise_id = Base.PkgId(Base.UUID("295af30f-e4ad-537b-8983-00126c2a3abe"), "Revise")
    @test !haskey(Base.loaded_modules, revise_id)
    @test_throws MethodError run_live_revise!(
        figure!(viewer(:live_no_rev), :f), nothing, (f, s) -> nothing,
    )
    close!(viewer(:live_no_rev))

    sess = viewer(:live_test)
    fig = figure!(sess, :live_fig; width = 320, height = 200)
    ax = axis!(fig, :sig)
    xs = collect(range(0.0, 10.0, length = 64))
    tr = lines!(ax, :wave, xs, sin.(xs))
    set_limits!(ax, 1.0, 4.0, -1.5, 1.5)

    state = Ref(1.0)
    should_throw = Ref(false)
    err_buf = IOBuffer()

    live_fn = (f, s) -> begin
        should_throw[] && error("boom in transform")
        t = f.axes[1].traces[1]
        update!(t; y = sin.(s[] .* t.data.xs))
    end

    lh = run_live_figure!(fig, state, live_fn; headless_frames = 1, err_io = err_buf)
    @test lh.frame_count == 1
    @test lh.error_count == 0
    @test limits(ax) == AxisLimits(1.0, 4.0, -1.5, 1.5)

    # Update state and step -> trace updates, manual zoom preserved
    state[] = 3.0
    @test step_live_figure!(lh; err_io = err_buf) == true
    @test lh.frame_count == 2
    @test isapprox(tr.data.ys[end], sin(30.0); atol = 1e-10)
    @test limits(ax) == AxisLimits(1.0, 4.0, -1.5, 1.5)
    saved_y = copy(tr.data.ys)
    saved_rev = tr.revision

    # Repeated identical error logs only once and leaves prior valid figure intact
    should_throw[] = true
    @test step_live_figure!(lh; err_io = err_buf) == false
    @test step_live_figure!(lh; err_io = err_buf) == false
    @test lh.error_count == 2
    @test lh.logged_errors == 1
    @test tr.revision == saved_rev
    @test tr.data.ys == saved_y
    @test limits(ax) == AxisLimits(1.0, 4.0, -1.5, 1.5)
    @test occursin("boom in transform", String(take!(err_buf)))

    # Fixing the error resumes updates and clears deduplication memory
    should_throw[] = false
    state[] = 5.0
    @test step_live_figure!(lh; err_io = err_buf) == true
    @test lh.frame_count == 3
    @test isapprox(tr.data.ys[end], sin(50.0); atol = 1e-10)

    # Same error after recovery is logged again
    should_throw[] = true
    @test step_live_figure!(lh; err_io = err_buf) == false
    @test lh.logged_errors == 2

    # Stop and restart in same session
    stop_live_figure!(lh)
    @test step_live_figure!(lh; err_io = err_buf) == false
    should_throw[] = false
    lh2 = run_live_figure!(fig, state, live_fn; headless_frames = 1, err_io = err_buf)
    @test lh2.frame_count == 1
    stop_live_figure!(lh2)
    close!(sess)
end
