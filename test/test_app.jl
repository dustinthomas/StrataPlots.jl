@testset "Native app shell and headless runner" begin
    sess = viewer(:app_test)
    fig = figure!(sess, :app_fig; title = "App Test", width = 320, height = 200)
    ax = axis!(fig, :sig; xlabel = "t", ylabel = "v")
    xs = collect(range(0.0, 10.0, length = 128))
    lines!(ax, :wave, xs, sin.(xs); color = :teal)
    hline!(ax, :lim, 0.9; color = :amber)

    max_alloc, n_frames = run_figure_headless!(fig; frames = 5)
    @test n_frames == Int64(5)
    @test max_alloc == 0

    # Verify custom step callback executes without allocations
    step_cnt = Ref(0)
    max_alloc2, n_frames2 = run_figure_headless!(fig; frames = 3, step_fn = (st, dt) -> (step_cnt[] += 1; nothing))
    @test n_frames2 == Int64(3)
    @test step_cnt[] == 3
    @test max_alloc2 == 0

    # Verify buildinfo writer format
    st = FigureAppState(fig, Int64(0), 0)
    @test st.fig === fig
    @test st.frame_count == Int64(0)
    close!(sess)
end
