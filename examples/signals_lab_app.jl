# Reusable Signals Lab native application entrypoint (`juliac --experimental --trim=safe`).
# Usage:
#   ./build/strataplots_signals --headless --backend=cpu --frames=10
#   ./build/strataplots_signals --headless --backend=cpu --frames=10 --shm=/strataplots_live

using Strata
using StrataPlots

@inline _cprint_kv_i(k::String, v::Int64)::Nothing =
    (@ccall printf("%s%lld\n"::Cstring; k::Cstring, Clonglong(v)::Clonglong)::Cint; nothing)
@inline _cputs(s::String)::Nothing =
    (ccall(:puts, Cint, (Cstring,), s); nothing)

function _arg_startswith(s::String, prefix::String)::Bool
    ns = ncodeunits(s)
    np = ncodeunits(prefix)
    ns < np && return false
    @inbounds for i in 1:np
        codeunit(s, i) != codeunit(prefix, i) && return false
    end
    return true
end

function _arg_substr_after(s::String, prefix_len::Int)::String
    n = ncodeunits(s)
    n <= prefix_len && return ""
    buf = Vector{UInt8}(undef, n - prefix_len)
    @inbounds for i in 1:(n - prefix_len)
        buf[i] = codeunit(s, prefix_len + i)
    end
    return String(buf)
end

function _arg_int_after(s::String, prefix_len::Int, default_val::Int)::Int
    n = ncodeunits(s)
    n <= prefix_len && return default_val
    val = 0
    @inbounds for i in (prefix_len + 1):n
        b = codeunit(s, i)
        if b >= UInt8('0') && b <= UInt8('9')
            val = val * 10 + Int(b - UInt8('0'))
        else
            return default_val
        end
    end
    return val
end

"""
    build_signals_figure!(; n = 4096, width = 800, height = 480) -> FigureHandle

Shared Signals Lab figure builder usable from the REPL, VS Code cells, and trimmed native apps.
"""
function build_signals_figure!(; n::Int = 4096, width::Int = 800, height::Int = 480)::FigureHandle
    sess = viewer(:signals_app)
    fig = figure!(sess, :response; title = "Signal Response", width = width, height = height)
    ax = axis!(fig, :signal; xlabel = "Time (s)", ylabel = "Voltage (V)")
    xs = Vector{Float64}(undef, n)
    ys = Vector{Float64}(undef, n)
    scale = 10.0 / Float64(max(n - 1, 1))
    @inbounds for i in 1:n
        xv = Float64(i - 1) * scale
        xs[i] = xv
        ys[i] = sin(xv)
    end
    lines!(ax, :measured, xs, ys; label = "Measured", color = :teal)
    hline!(ax, :limit, 0.9; label = "Limit", color = :amber)
    return fig
end

function _run_worker_headless(fig::FigureHandle, shm_name::String, frames::Int)::Tuple{Int, Int64}
    host = create_viewer_host(shm_name)
    atlas = empty_sdf_atlas()
    ui = UIContext(atlas, InputState())
    list = DrawList(32768)
    fb = Framebuffer(fig.width, fig.height)
    w32 = Float32(fig.width)
    h32 = Float32(fig.height)
    max_alloc = 0
    cnt = Int64(0)
    try
        render_figure!(list, ui, fig; width = w32, height = h32)
        render_figure!(list, ui, fig; width = w32, height = h32)
        for _ in 1:max(frames, 1)
            if acquire_figure_frame!(host)
                mark_presented!(host)
            end
            b = @allocated render_figure!(list, ui, fig; width = w32, height = h32)
            b > max_alloc && (max_alloc = b)
            clear!(fb, rgba(15, 23, 42))
            execute!(fb, list, atlas)
            cnt += Int64(1)
        end
    finally
        disconnect!(host)
    end
    return (max_alloc, cnt)
end

function (@main)(args::Vector{String})::Cint
    headless = false
    frames = 10
    shm_name = ""
    for a in args
        if a == "--headless"
            headless = true
        elseif _arg_startswith(a, "--frames=")
            frames = _arg_int_after(a, 9, 10)
        elseif _arg_startswith(a, "--shm=")
            shm_name = _arg_substr_after(a, 6)
        end
    end

    fig = build_signals_figure!()
    if headless || isempty(shm_name)
        max_alloc, n_frames = isempty(shm_name) ?
            run_figure_headless!(fig; frames = frames) :
            _run_worker_headless(fig, shm_name, frames)
        _cputs("strataplots_signals ok")
        _cprint_kv_i("frames=", n_frames)
        _cprint_kv_i("max_frame_alloc_bytes=", Int64(max_alloc))
        return max_alloc == 0 ? Cint(0) : Cint(1)
    end
    run_figure_app!(fig)
    return Cint(0)
end
