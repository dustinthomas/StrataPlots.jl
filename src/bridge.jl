"""
    STRATAPLOTS_PROTO_VERSION

Protocol version negotiated in scalar slot 1 of a StrataPlots shared-memory bridge.
"""
const STRATAPLOTS_PROTO_VERSION = UInt32(1)

const _SLOT_PROTO_VER  = 1
const _SLOT_FIG_HASH   = 2
const _SLOT_REVISION   = 3
const _SLOT_PUB_COUNT  = 4
const _SLOT_N_SERIES   = 5
const _SLOT_VALID_LEN  = 6
const _MIN_SCALARS     = 16

"""
    ViewerStats

Immutable `isbits` telemetry snapshot for a viewer bridge endpoint.
"""
struct ViewerStats
    published_frames::UInt64
    acquired_frames::UInt64
    coalesced_frames::UInt64
    dropped_updates::UInt64
    last_revision::UInt64
    presented_revision::UInt64
    is_stale::Bool
end

"""
    ViewerHost

Native viewer-side shared-memory host owning the triple-buffered SHM region.
"""
mutable struct ViewerHost
    shm_name::String
    shm::ShmBridge
    spec::ShmSpec
    rx_xs::Vector{Float64}
    rx_ys::Vector{Vector{Float64}}
    valid_len::Int
    n_series::Int
    last_pub_count::UInt64
    acquired_frames::UInt64
    coalesced_frames::UInt64
    dropped_updates::UInt64
    last_revision::UInt64
    presented_revision::UInt64
    stale_timeout_ms::Float64
    is_stale::Bool
    connected::Bool
end

"""
    ViewerClient

Julia producer-side shared-memory client that publishes versioned plot snapshots without blocking.
"""
mutable struct ViewerClient
    shm_name::String
    shm::ShmBridge
    spec::ShmSpec
    published_frames::UInt64
    dropped_updates::UInt64
    last_revision::UInt64
    presented_ref::Base.RefValue{UInt64}
    connected::Bool
end

"""
    default_viewer_spec(; n_scalars = 16, n_series = 4, series_len = 4096, cmd_cap = 64) -> ShmSpec

Return a default `Strata.ShmSpec` sized for StrataPlots waveform and control exchange.
"""
function default_viewer_spec(; n_scalars::Int = _MIN_SCALARS,
                             n_series::Int = 4,
                             series_len::Int = 4096,
                             cmd_cap::Int = 64)::ShmSpec
    n_scalars >= _MIN_SCALARS || throw(ArgumentError("n_scalars must be >= $_MIN_SCALARS, got $n_scalars"))
    n_series >= 1 || throw(ArgumentError("n_series must be >= 1, got $n_series"))
    series_len >= 2 || throw(ArgumentError("series_len must be >= 2, got $series_len"))
    return ShmSpec(n_scalars = n_scalars, n_series = n_series, series_len = series_len,
                   tex_w = 16, tex_h = 16, cmd_ring_cap = cmd_cap, log_cap_bytes = 4096)
end

function _init_host(name::String, shm::ShmBridge, spec::ShmSpec, stale_timeout_ms::Float64)::ViewerHost
    rx_xs = zeros(Float64, Int(spec.series_len))
    rx_ys = [zeros(Float64, Int(spec.series_len)) for _ in 1:Int(spec.n_series)]
    return ViewerHost(
        name, shm, spec, rx_xs, rx_ys, 0, 0,
        UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0),
        stale_timeout_ms, true, true,
    )
end

function _init_client(name::String, shm::ShmBridge, spec::ShmSpec,
                      presented_ref::Base.RefValue{UInt64} = Ref(UInt64(0)))::ViewerClient
    return ViewerClient(name, shm, spec, UInt64(0), UInt64(0), UInt64(0), presented_ref, true)
end

"""
    create_viewer_host(shm_name::AbstractString; spec = default_viewer_spec(), stale_timeout_ms = 2000.0) -> ViewerHost

Create a POSIX shared-memory viewer host at `shm_name`.
"""
function create_viewer_host(shm_name::AbstractString;
                            spec::ShmSpec = default_viewer_spec(),
                            stale_timeout_ms::Float64 = 2000.0)::ViewerHost
    name = String(shm_name)
    shm = shm_create(name, spec)
    shm_host_heartbeat!(shm)
    return _init_host(name, shm, spec, stale_timeout_ms)
end

"""
    attach_viewer(shm_name::AbstractString) -> ViewerClient

Attach as a Julia producer client to an existing viewer host at `shm_name`.
"""
function attach_viewer(shm_name::AbstractString)::ViewerClient
    name = String(shm_name)
    shm = shm_attach(name)
    return _init_client(name, shm, shm.spec)
end

"""
    create_inmemory_viewer_pair(; spec = default_viewer_spec(), stale_timeout_ms = 2000.0) -> Tuple{ViewerHost, ViewerClient}

Create an in-process `(ViewerHost, ViewerClient)` pair backed by shared heap memory for tests.
"""
function create_inmemory_viewer_pair(; spec::ShmSpec = default_viewer_spec(),
                                     stale_timeout_ms::Float64 = 2000.0)::Tuple{ViewerHost, ViewerClient}
    host_shm, client_shm = shm_create_inmemory(spec)
    shm_host_heartbeat!(host_shm)
    host = _init_host(":inmemory:", host_shm, spec, stale_timeout_ms)
    client = _init_client(":inmemory:", client_shm, spec, Ref(UInt64(0)))
    return (host, client)
end

"""
    disconnect!(bridge) -> Nothing

Close the underlying shared-memory mapping and mark `bridge` disconnected. Safe to call repeatedly.
"""
function disconnect!(h::ViewerHost)::Nothing
    if h.connected
        h.connected = false
        shm_close!(h.shm)
    end
    return nothing
end

function disconnect!(c::ViewerClient)::Nothing
    if c.connected
        c.connected = false
        shm_close!(c.shm)
    end
    return nothing
end

"""
    reconnect!(client::ViewerClient) -> ViewerClient

Close any existing mapping and reattach `client` to `client.shm_name`.
"""
function reconnect!(c::ViewerClient)::ViewerClient
    c.shm_name == ":inmemory:" && throw(ArgumentError("Cannot reconnect an in-memory ViewerClient by name"))
    disconnect!(c)
    shm = shm_attach(c.shm_name)
    c.shm = shm
    c.spec = shm.spec
    c.connected = true
    return c
end

function _validate_publish_axis(c::ViewerClient, ax::AxisHandle)::Int
    nt = length(ax.traces)
    nt > Int(c.spec.n_series) && return -1
    nt == 0 && return 0
    n = length(ax.traces[1].data.xs)
    (n <= 0 || n > Int(c.spec.series_len)) && return -1
    for i in 1:nt
        tr = ax.traces[i]
        (length(tr.data.xs) == n && length(tr.data.ys) == n) || return -1
    end
    return n
end

function _copy_series_to_slot!(shm::ShmBridge, ax::AxisHandle, n::Int)::Nothing
    nt = length(ax.traces)
    nt == 0 && return nothing
    dst_x = shm_writer_xs(shm)
    src_x = ax.traces[1].data.xs
    @inbounds for j in 1:n
        dst_x[j] = src_x[j]
    end
    @inbounds for i in 1:nt
        dst_y = shm_writer_ys(shm, i)
        src_y = ax.traces[i].data.ys
        for j in 1:n
            dst_y[j] = src_y[j]
        end
    end
    return nothing
end

"""
    publish_figure!(client::ViewerClient, fig::FigureHandle; axis_index::Int = 1) -> Bool

Non-blocking publish of axis `axis_index` from `fig` into the shared-memory triple buffer.
Rejects invalid lengths or capacities and increments `dropped_updates`.
"""
function publish_figure!(c::ViewerClient, fig::FigureHandle; axis_index::Int = 1)::Bool
    c.connected || (c.dropped_updates += UInt64(1); return false)
    (1 <= axis_index <= length(fig.axes)) || throw(BoundsError(fig.axes, axis_index))
    @inbounds ax = fig.axes[axis_index]
    n = _validate_publish_axis(c, ax)
    if n < 0
        c.dropped_updates += UInt64(1)
        return false
    end

    c.published_frames += UInt64(1)
    rev = max(ax.revision[], c.last_revision + UInt64(1))
    c.last_revision = rev

    _copy_series_to_slot!(c.shm, ax, n)
    sc = shm_writer_scalars(c.shm)
    @inbounds begin
        sc[_SLOT_PROTO_VER] = Float64(STRATAPLOTS_PROTO_VERSION)
        sc[_SLOT_FIG_HASH]  = Float64(hash(fig.name) & UInt64(0x000f_ffff_ffff_ffff))
        sc[_SLOT_REVISION]  = Float64(rev)
        sc[_SLOT_PUB_COUNT] = Float64(c.published_frames)
        sc[_SLOT_N_SERIES]  = Float64(length(ax.traces))
        sc[_SLOT_VALID_LEN] = Float64(n)
    end
    shm_writer_set_meta!(c.shm, Float64(time_ns()) * 1.0e-9, Int64(rev), Int32(n), Int32(0))
    shm_worker_heartbeat!(c.shm, SHM_STATUS_READY)
    shm_publish!(c.shm)
    return true
end

function _copy_slot_to_host!(h::ViewerHost, n_series::Int, n_len::Int)::Nothing
    n_len <= 0 && return nothing
    src_x = shm_reader_xs(h.shm)
    dst_x = h.rx_xs
    @inbounds for j in 1:n_len
        dst_x[j] = src_x[j]
    end
    @inbounds for i in 1:n_series
        src_y = shm_reader_ys(h.shm, i)
        dst_y = h.rx_ys[i]
        for j in 1:n_len
            dst_y[j] = src_y[j]
        end
    end
    return nothing
end

"""
    acquire_figure_frame!(host::ViewerHost) -> Bool

Lock-free acquire of the latest published frame on `host`. Rejects protocol mismatches,
invalid lengths, and stale revisions, and counts coalesced superseded frames (`0 B` allocation).
"""
function acquire_figure_frame!(h::ViewerHost)::Bool
    h.connected || return false
    shm_host_heartbeat!(h.shm)
    h.is_stale = !shm_worker_alive(h.shm; timeout_ms = h.stale_timeout_ms)
    shm_acquire!(h.shm) || return false

    sc = shm_reader_scalars(h.shm)
    @inbounds begin
        proto = sc[_SLOT_PROTO_VER]
        rev_f = sc[_SLOT_REVISION]
        pub_f = sc[_SLOT_PUB_COUNT]
        nser_f = sc[_SLOT_N_SERIES]
        nlen_f = sc[_SLOT_VALID_LEN]
    end
    if proto != Float64(STRATAPLOTS_PROTO_VERSION) || rev_f <= Float64(h.last_revision)
        h.dropped_updates += UInt64(1)
        return false
    end
    n_series = Int(nser_f)
    n_len = Int(nlen_f)
    if n_series < 0 || n_series > Int(h.spec.n_series) || n_len < 0 || n_len > Int(h.spec.series_len)
        h.dropped_updates += UInt64(1)
        return false
    end

    pub_cnt = UInt64(pub_f)
    if pub_cnt > h.last_pub_count + UInt64(1)
        h.coalesced_frames += pub_cnt - h.last_pub_count - UInt64(1)
    end
    _copy_slot_to_host!(h, n_series, n_len)
    h.last_pub_count = pub_cnt
    h.last_revision = UInt64(rev_f)
    h.n_series = n_series
    h.valid_len = n_len
    h.acquired_frames += UInt64(1)
    h.is_stale = false
    return true
end

"""
    mark_presented!(host::ViewerHost, rev::UInt64 = host.last_revision) -> Nothing

Record that `host` has presented revision `rev`.
"""
@inline function mark_presented!(h::ViewerHost, rev::UInt64 = h.last_revision)::Nothing
    h.presented_revision = rev
    return nothing
end

"""
    acknowledge_presented!(client::ViewerClient, rev::UInt64) -> Nothing

Update the client's observed presented revision.
"""
@inline function acknowledge_presented!(c::ViewerClient, rev::UInt64)::Nothing
    c.presented_ref[] = max(c.presented_ref[], rev)
    return nothing
end

"""
    wait_presented(client::ViewerClient, rev::UInt64; timeout_s::Float64 = 2.0) -> Bool

Wait up to `timeout_s` seconds for `client.presented_ref[] >= rev` without spawning tasks.
"""
function wait_presented(c::ViewerClient, rev::UInt64; timeout_s::Float64 = 2.0)::Bool
    c.presented_ref[] >= rev && return true
    deadline = time_ns() + UInt64(max(0.0, timeout_s) * 1.0e9)
    while time_ns() < deadline
        c.presented_ref[] >= rev && return true
        ccall(:usleep, Cint, (UInt32,), UInt32(500))
    end
    return c.presented_ref[] >= rev
end

"""
    viewer_stats(bridge) -> ViewerStats

Return an `isbits` telemetry snapshot for `host` or `client`.
"""
function viewer_stats(h::ViewerHost)::ViewerStats
    return ViewerStats(
        h.last_pub_count, h.acquired_frames, h.coalesced_frames,
        h.dropped_updates, h.last_revision, h.presented_revision, h.is_stale,
    )
end

function viewer_stats(c::ViewerClient)::ViewerStats
    return ViewerStats(
        c.published_frames, UInt64(0), UInt64(0),
        c.dropped_updates, c.last_revision, c.presented_ref[], !c.connected,
    )
end
