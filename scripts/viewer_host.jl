#!/usr/bin/env julia
# Minimal standalone native viewer host entry point.
# Usage: julia --startup-file=no --project=. scripts/viewer_host.jl --shm=/strataplots_demo --headless --frames=10

using Strata
using StrataPlots

function _parse_arg(args::Vector{String}, prefix::String, default::String)::String
    for a in args
        startswith(a, prefix) && return String(a[(length(prefix) + 1):end])
    end
    return default
end

function main(args::Vector{String})
    shm_name = _parse_arg(args, "--shm=", "/strataplots_viewer_$(getpid())")
    frames = parse(Int, _parse_arg(args, "--frames=", "10"))
    host = create_viewer_host(shm_name)
    atlas = empty_sdf_atlas()
    ui = UIContext(atlas, InputState())
    list = DrawList(32768)
    fb = Framebuffer(800, 480)
    try
        for _ in 1:frames
            if acquire_figure_frame!(host)
                mark_presented!(host)
            end
            reset!(list)
            begin_frame!(ui, Rect(0.0f0, 0.0f0, 800.0f0, 480.0f0), 0.016f0)
            end_frame!(ui, list)
            clear!(fb, rgba(15, 23, 42))
            execute!(fb, list, atlas)
        end
        st = viewer_stats(host)
        println("viewer_host ok shm=$shm_name acquired=$(st.acquired_frames) coalesced=$(st.coalesced_frames)")
    finally
        disconnect!(host)
    end
end

main(ARGS)
