@testset "Bidirectional controls and event queue" begin
    sess = viewer(:ctrl_test)
    fig = figure!(sess, :interactive)
    ax = axis!(fig, :sig)
    xs = collect(range(0.0, 10.0, length = 64))
    tr = lines!(ax, :wave, xs, sin.(xs))

    # Idempotent control creation and validation
    @test_throws ArgumentError slider!(fig, :bad, 10.0, 1.0)
    @test_throws ArgumentError slider!(fig, :bad2, 0.0, 1.0; step = -0.1)
    freq_s = slider!(fig, :freq, 0.5, 10.0; value = 1.0, step = 0.5, label = "Frequency")
    @test slider!(fig, :freq, 0.5, 10.0; value = 2.0, label = "Freq Hz") === freq_s
    @test value(freq_s) == 2.0

    en_t = toggle!(fig, :enabled; value = true, label = "Enabled")
    @test toggle!(fig, :enabled; value = false, label = "Active") === en_t
    @test value(en_t) == false

    rst_b = button!(fig, :reset; label = "Reset")
    @test button!(fig, :reset; label = "Reset Now") === rst_b
    @test value(rst_b) == 0

    # Callback subscription replacement
    hits_a = Ref(0)
    hits_b = Ref(0)
    on_event!(fig, :freq, v -> (hits_a[] += 1))
    on_event!(fig, :freq, v -> begin
        hits_b[] += 1
        update!(tr; y = sin.(v .* xs))
    end)
    on_event!(fig, :enabled, v -> nothing)
    on_event!(fig, :reset, n -> nothing)
    closed_flag = Ref(false)
    on_event!(fig, :close, _ -> (closed_flag[] = true))

    # Rapid slider edits coalesce while discrete actions stay ordered
    spec = default_viewer_spec(n_series = 1, series_len = 64, cmd_cap = 16)
    host, client = create_inmemory_viewer_pair(spec = spec)
    for f in (2.5, 3.0, 3.5, 4.0, 4.5)
        @test emit_control_event!(host, ViewerEvent(EVT_SLIDER, freq_s.param_id; revision = UInt64(2), v1 = f))
    end
    @test emit_control_event!(host, ViewerEvent(EVT_TOGGLE, en_t.param_id; revision = UInt64(2), v1 = 1.0))
    @test emit_control_event!(host, ViewerEvent(EVT_BUTTON, rst_b.param_id; revision = UInt64(2)))
    @test emit_control_event!(host, ViewerEvent(EVT_BUTTON, rst_b.param_id; revision = UInt64(2)))
    @test emit_control_event!(host, ViewerEvent(EVT_CLOSE, Int32(0); revision = UInt64(2)))

    applied = poll_events!(fig, client)
    @test applied == 5 # 1 coalesced slider + 1 toggle + 2 buttons + 1 close
    @test hits_a[] == 0 # replaced subscription must not run
    @test hits_b[] == 1
    @test value(freq_s) == 4.5
    @test value(en_t) == true
    @test value(rst_b) == 2
    @test closed_flag[] == true
    @test isapprox(tr.data.ys[end], sin(4.5 * 10.0); atol = 1e-10)
    @test control_panel(fig).coalesced_events == UInt64(4)

    # Reject stale revision & out-of-order seq events
    prev_val = value(freq_s)
    @test emit_control_event!(host, ViewerEvent(EVT_SLIDER, freq_s.param_id; revision = UInt64(1), v1 = 9.0))
    @test poll_events!(fig, client) == 0
    @test value(freq_s) == prev_val
    @test control_panel(fig).rejected_events >= UInt64(1)

    # Bounded queue limit returns false when full
    while emit_control_event!(host, ViewerEvent(EVT_SLIDER, freq_s.param_id; revision = UInt64(2), v1 = 5.0))
    end
    @test emit_control_event!(host, ViewerEvent(EVT_SLIDER, freq_s.param_id; revision = UInt64(2), v1 = 5.0)) == false
    # Drain queue
    tmp_buf = ViewerEvent[]
    drain_control_events!(client, tmp_buf; max_events = 64)

    # Unknown param_id & invalid event handled cleanly
    @test emit_control_event!(host, ViewerEvent(EVT_SLIDER, Int32(999); revision = UInt64(3), v1 = 1.0))
    @test poll_events!(fig, client) == 0

    # Reconnection resynchronizes slider & toggle state
    @test resync_controls!(fig, host) == 2
    sync_buf = ViewerEvent[]
    drain_control_events!(client, sync_buf)
    @test length(sync_buf) == 2

    # 0 B/frame steady-state control panel rendering
    atlas = empty_sdf_atlas()
    ui = UIContext(atlas, InputState())
    list = DrawList(4096)
    panel = control_panel(fig)
    render_controls!(list, ui, panel)
    render_controls!(list, ui, panel)
    @test (@allocated render_controls!(list, ui, panel)) == 0
    @test length(list) > 5

    # Disconnected emit/drain safe
    disconnect!(host)
    @test emit_control_event!(host, ViewerEvent(EVT_BUTTON, rst_b.param_id)) == false
    disconnect!(client)
    @test drain_control_events!(client, tmp_buf) == 0
    close!(sess)
end
