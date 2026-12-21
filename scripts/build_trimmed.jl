#!/usr/bin/env julia
# Build the standalone trimmed Signals Lab binary using Julia 1.12's `juliac --experimental --trim=safe`.
# Sets JULIA_CPU_TARGET=generic and [Strata] lib_source="system" for portable zero-JLL builds.
#
# Usage: julia --startup-file=no --project=. scripts/build_trimmed.jl

const ROOT = normpath(joinpath(@__DIR__, ".."))
const BUILD_DIR = joinpath(ROOT, "build")
const OUT_NAME = "strataplots_signals"
const ENTRY = joinpath(ROOT, "examples", "signals_lab_app.jl")

function _cpu_target()::String
    return get(ENV, "JULIA_CPU_TARGET", "generic")
end

function _write_buildinfo(path::String, bin_path::String, cpu_target::String)::Nothing
    sz = filesize(bin_path)
    open(path, "w") do io
        println(io, "binary=", basename(bin_path))
        println(io, "binary_bytes=", sz)
        println(io, "julia_version=", VERSION)
        println(io, "cpu_target=", cpu_target)
        println(io, "os=", Sys.KERNEL)
        println(io, "arch=", Sys.ARCH)
    end
    return nothing
end

function main()
    juliac = joinpath(Sys.BINDIR, "..", "share", "julia", "juliac", "juliac.jl")
    isfile(juliac) || error("juliac.jl not found at $juliac (requires Julia 1.12+)")

    cpu_target = _cpu_target()
    mkpath(BUILD_DIR)
    exe_name = Sys.iswindows() ? OUT_NAME * ".exe" : OUT_NAME
    out_bin = joinpath(BUILD_DIR, exe_name)
    buildinfo = out_bin * ".buildinfo"

    println("Building trimmed binary: $out_bin")
    println("  JULIA_CPU_TARGET = $cpu_target")
    println("  Julia            = $(VERSION)")

    t0 = time()
    trim_proj = mktempdir(; prefix = "strataplots_trim_")
    try
        write(joinpath(trim_proj, "Project.toml"), """
        [deps]
        Strata = "7a3e8b12-4c91-4d5a-9b21-1f8e4a6d3c01"
        StrataPlots = "d2ea36ff-200d-4214-94ff-c8706760f445"
        """)
        write(joinpath(trim_proj, "LocalPreferences.toml"), """
        [Strata]
        lib_source = "system"
        """)
        dev_cmd = addenv(
            `$(Base.julia_cmd()) --startup-file=no --project=$trim_proj -e 'using Pkg; Pkg.develop(PackageSpec(path=ARGS[1]); io=devnull); Pkg.instantiate(; io=devnull)' $ROOT`,
            "TMPDIR" => trim_proj, "TMP" => trim_proj, "TEMP" => trim_proj,
            "JULIA_CPU_TARGET" => cpu_target,
        )
        run(dev_cmd)

        cc_wrap = joinpath(trim_proj, "cc_with_libm.sh")
        if Sys.islinux()
            base_cc = get(ENV, "JULIA_CC", "gcc")
            write(cc_wrap, "#!/usr/bin/env bash\nexec $base_cc \"\$@\" -lm\n")
            chmod(cc_wrap, 0o755)
        end

        compile_env = Pair{String, String}[
            "TMPDIR" => trim_proj, "TMP" => trim_proj, "TEMP" => trim_proj,
            "JULIA_CPU_TARGET" => cpu_target,
        ]
        Sys.islinux() && push!(compile_env, "JULIA_CC" => cc_wrap)

        compile_cmd = addenv(
            `$(Base.julia_cmd()) --project=$trim_proj $juliac --output-exe $out_bin --experimental --trim=safe --verbose $ENTRY`,
            compile_env...,
        )
        run(compile_cmd)
    finally
        rm(trim_proj; recursive = true, force = true)
    end

    isfile(out_bin) || error("Expected trimmed binary not found: $out_bin")
    _write_buildinfo(buildinfo, out_bin, cpu_target)
    dt = round(time() - t0; digits = 2)
    sz_mb = round(filesize(out_bin) / (1024 * 1024); digits = 2)
    println("Built $out_bin ($(sz_mb) MiB) in $(dt)s")

    # Headless smoke test (no editor, no Revise, no Julia executable needed)
    out = read(`$out_bin --headless --backend=cpu --frames=10`, String)
    print(out)
    occursin("max_frame_alloc_bytes=0", out) || error("Trimmed binary failed zero-alloc smoke test")
    println("Trimmed smoke test PASSED (max_frame_alloc_bytes=0)")
end

main()
