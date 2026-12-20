#!/usr/bin/env julia
using StrataPlots

function _median_ns(f::Function, iters::Int)::Float64
    samples = Vector{Float64}(undef, iters)
    for i in 1:iters
        t0 = time_ns()
        f()
        samples[i] = Float64(time_ns() - t0)
    end
    sort!(samples)
    return samples[cld(iters, 2)]
end

function main()
    n = isempty(ARGS) ? 100_000 : parse(Int, ARGS[1])

    t0 = time_ns()
    w = build_reference_workload(n)
    build_ms = (time_ns() - t0) / 1.0e6

    # Warmup
    update_reference_signal!(w, 2.0)
    render_reference_drawlist!(w)
    render_reference_drawlist!(w)
    rasterize_reference!(w)

    upd_alloc = @allocated update_reference_signal!(w, 4.0)
    ren_alloc = @allocated render_reference_drawlist!(w)
    ras_alloc = @allocated rasterize_reference!(w)

    upd_ms = _median_ns(() -> update_reference_signal!(w, 4.0), 15) / 1.0e6
    ren_ms = _median_ns(() -> render_reference_drawlist!(w), 30) / 1.0e6
    ras_ms = _median_ns(() -> rasterize_reference!(w), 10) / 1.0e6

    println("=== StrataPlots Reference Signal Benchmark (n=$n) ===")
    println("  build:     $(round(build_ms; digits=3)) ms")
    println("  update:    $(round(upd_ms; digits=3)) ms  ($(upd_alloc) B)")
    println("  drawlist:  $(round(ren_ms; digits=3)) ms  ($(ren_alloc) B)  cmds=$(length(w.list))")
    println("  rasterize: $(round(ras_ms; digits=3)) ms  ($(ras_alloc) B)")
end

main()
