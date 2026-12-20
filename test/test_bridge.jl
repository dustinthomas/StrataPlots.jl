@testset "Native viewer and SHM bridge" begin
    @test_throws ArgumentError default_viewer_spec(n_scalars = 4)
    @test_throws ArgumentError default_viewer_spec(n_series = 0)
    @test_throws ArgumentError default_viewer_spec(series_len = 1)

    spec = default_viewer_spec(n_series = 2, series_len = 256)
    host, client = create_inmemory_viewer_pair(spec = spec, stale_timeout_ms = 5000.0)
    sess = viewer(:bridge_test)
    fig = figure!(sess, :stream)
    ax = axis!(fig, :sig)
    xs = collect(range(0.0, 10.0, length = 128))
    tr = lines!(ax, :ch1, xs, sin.(xs))

    # Non-blocking publish & acquire round-trip
    @test publish_figure!(client, fig) == true
    @test acquire_figure_frame!(host) == true
    @test host.valid_len == 128
    @test host.n_series == 1
    @test isapprox(host.rx_xs[host.valid_len], 10.0; atol = 1e-12)
    @test isapprox(host.rx_ys[1][host.valid_len], sin(10.0); atol = 1e-12)
    mark_presented!(host)
    acknowledge_presented!(client, viewer_stats(host).presented_revision)
    @test wait_presented(client, client.last_revision; timeout_s = 0.05) == true
    @test wait_presented(client, client.last_revision + UInt64(10); timeout_s = 0.002) == false

    # Coalescing superseded frames when producer runs ahead
    update!(tr; y = sin.(2.0 .* xs))
    @test publish_figure!(client, fig) == true
    update!(tr; y = sin.(3.0 .* xs))
    @test publish_figure!(client, fig) == true
    update!(tr; y = sin.(4.0 .* xs))
    @test publish_figure!(client, fig) == true

    @test acquire_figure_frame!(host) == true
    st = viewer_stats(host)
    @test st.coalesced_frames >= UInt64(2)
    @test isapprox(host.rx_ys[1][host.valid_len], sin(40.0); atol = 1e-10)

    # Zero-allocation steady-state acquire when nothing new arrived
    @test acquire_figure_frame!(host) == false
    @test (@allocated acquire_figure_frame!(host)) == 0
    @test (@allocated publish_figure!(client, fig)) == 0

    # Rejects oversized length and excessive series count
    big_x = collect(range(0.0, 1.0, length = 300))
    update!(tr; x = big_x, y = big_x)
    @test publish_figure!(client, fig) == false
    @test viewer_stats(client).dropped_updates == UInt64(1)

    update!(tr; x = xs, y = sin.(xs))
    lines!(ax, :ch2, xs, cos.(xs))
    lines!(ax, :ch3, xs, xs .* 0.1)
    @test publish_figure!(client, fig) == false
    @test viewer_stats(client).dropped_updates == UInt64(2)
    @test remove!(ax, :ch3) == true
    @test_throws BoundsError publish_figure!(client, fig; axis_index = 9)

    # Rejects protocol mismatch and stale revision on host
    sc = shm_writer_scalars(client.shm)
    sc[1] = 999.0
    shm_publish!(client.shm)
    @test acquire_figure_frame!(host) == false
    @test viewer_stats(host).dropped_updates >= UInt64(1)

    sc = shm_writer_scalars(client.shm)
    sc[1] = Float64(STRATAPLOTS_PROTO_VERSION)
    sc[3] = 0.0
    shm_publish!(client.shm)
    @test acquire_figure_frame!(host) == false
    @test viewer_stats(host).dropped_updates >= UInt64(2)

    # Rejects out-of-range valid_len on host
    sc = shm_writer_scalars(client.shm)
    sc[1] = Float64(STRATAPLOTS_PROTO_VERSION)
    sc[3] = 9999.0
    sc[5] = 1.0
    sc[6] = 99999.0
    shm_publish!(client.shm)
    @test acquire_figure_frame!(host) == false
    @test viewer_stats(host).dropped_updates >= UInt64(3)

    # In-memory reconnect error & clean disconnect
    @test_throws ArgumentError reconnect!(client)
    disconnect!(client)
    disconnect!(client) # idempotent
    @test publish_figure!(client, fig) == false
    disconnect!(host)
    disconnect!(host) # idempotent
    @test acquire_figure_frame!(host) == false

    # POSIX shared-memory create, attach, publish, disconnect, reconnect, close
    if !Sys.iswindows()
        shm_name = "/sp_test_$(getpid())"
        ph = create_viewer_host(shm_name; spec = spec)
        pc = attach_viewer(shm_name)
        @test publish_figure!(pc, fig) == true
        @test acquire_figure_frame!(ph) == true
        @test ph.valid_len == 128
        reconnect!(pc)
        @test publish_figure!(pc, fig) == true
        @test acquire_figure_frame!(ph) == true
        disconnect!(pc)
        disconnect!(ph)
    end
    close!(sess)
end
