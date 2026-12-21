#!/usr/bin/env julia
# Package the trimmed Signals Lab binary + Julia runtime libraries into a portable Linux bundle.
# Usage: julia --startup-file=no --project=. scripts/package_app.jl [--rebuild]

const PKG_ROOT = normpath(joinpath(@__DIR__, ".."))
const BIN_NAME = "strataplots_signals"

const EXCLUDED_HOST_PREFIXES = (
    "libc.", "libm.", "libdl.", "libpthread.", "librt.", "ld-linux",
    "libGL", "libEGL", "libX11", "libwayland", "libSDL2", "libfreetype",
    "libfontconfig", "libdrm", "libvulkan",
)

function is_excluded_host_lib(lib_basename::AbstractString)::Bool
    for pfx in EXCLUDED_HOST_PREFIXES
        startswith(lib_basename, pfx) && return true
    end
    return false
end

function is_julia_runtime_lib(path::AbstractString; julia_prefix::AbstractString = normpath(joinpath(Sys.BINDIR, "..")))::Bool
    isempty(path) && return false
    b = basename(path)
    is_excluded_host_lib(b) && return false
    return startswith(normpath(path), julia_prefix) ||
           startswith(b, "libjulia") || startswith(b, "libLLVM") ||
           startswith(b, "libopenlibm") || startswith(b, "libuv") ||
           startswith(b, "libunwind")
end

function read_buildinfo(path::AbstractString)::Dict{String, String}
    info = Dict{String, String}()
    isfile(path) || return info
    for raw in eachline(path)
        line = strip(raw)
        isempty(line) && continue
        idx = findfirst('=', line)
        idx === nothing && continue
        k = strip(line[1:(idx - 1)])
        v = strip(line[(idx + 1):end])
        info[String(k)] = String(v)
    end
    return info
end

function buildinfo_matches_target(info::Dict{String, String}, expected_target::AbstractString)::Bool
    return get(info, "cpu_target", "") == expected_target && haskey(info, "julia_version")
end

function render_launcher_script(bin_name::AbstractString; is_apple::Bool = false)::String
    lib_env = is_apple ? "DYLD_LIBRARY_PATH" : "LD_LIBRARY_PATH"
    return string(
        "#!/usr/bin/env bash\n",
        "set -euo pipefail\n",
        "DIR=\"\$(cd \"\$(dirname \"\${BASH_SOURCE[0]}\")\" && pwd)\"\n",
        "export ", lib_env, "=\"\$DIR/lib:\$DIR/lib/julia\${", lib_env, ":+:\$", lib_env, "}\"\n",
        "exec \"\$DIR/bin/", bin_name, "\" \"\$@\"\n",
    )
end

function _discover_deps(bin_path::String)::Vector{String}
    deps = String[]
    if Sys.islinux()
        out = read(`ldd $bin_path`, String)
        for line in eachline(IOBuffer(out))
            m = match(r"=>\s+(/\S+)", line)
            m === nothing && continue
            p = String(m.captures[1])
            (isfile(p) && is_julia_runtime_lib(p)) && push!(deps, p)
        end
    end
    return unique(deps)
end

function _stage_runtime_libs!(bin_path::String, lib_dir::String)::Int
    deps = _discover_deps(bin_path)
    julia_lib_root = normpath(joinpath(Sys.BINDIR, "..", "lib"))
    for dep in deps
        ndep = normpath(dep)
        rel = startswith(ndep, julia_lib_root * "/") ? relpath(ndep, julia_lib_root) : basename(ndep)
        dst = joinpath(lib_dir, rel)
        mkpath(dirname(dst))
        cp(dep, dst; force = true, follow_symlinks = true)
        chmod(dst, 0o755)
    end
    julia_priv_lib = joinpath(julia_lib_root, "julia")
    if isdir(julia_priv_lib)
        dst_priv = joinpath(lib_dir, "julia")
        mkpath(dst_priv)
        for f in readdir(julia_priv_lib)
            (startswith(f, "libLLVM") || startswith(f, "libjulia-codegen") || startswith(f, "libclang")) && continue
            (endswith(f, ".so") || contains(f, ".so.") || endswith(f, ".dylib")) || continue
            src_f = joinpath(julia_priv_lib, f)
            isfile(src_f) || continue
            dst_f = joinpath(dst_priv, f)
            isfile(dst_f) || (cp(src_f, dst_f; force = true, follow_symlinks = true); chmod(dst_f, 0o755))
        end
    end
    return length(deps)
end

function _write_bundle_readme(path::String, cpu_target::String, bin_bytes::Int)::Nothing
    bin_mib = round(bin_bytes / (1024 * 1024); digits = 2)
    open(path, "w") do io
        println(io, "StrataPlots Signals Lab — Portable Native Bundle")
        println(io, "================================================")
        println(io)
        println(io, "CPU target:      ", cpu_target)
        println(io, "Executable size: ", bin_mib, " MiB (bin/", BIN_NAME, ")")
        println(io, "Julia version:   ", VERSION)
        println(io)
        println(io, "Run (headless CPU smoke test):")
        println(io, "  ./", BIN_NAME, " --headless --backend=cpu --frames=10")
        println(io)
        println(io, "Host system requirements (excluded from bundle):")
        println(io, "  - glibc compatible with the build runner")
        println(io, "  - libSDL2-2.0.so.0 (windowed mode)")
        println(io, "  - libfreetype.so.6 (font rendering)")
        println(io, "  - OpenGL 3.3 drivers (for GPU backend; CPU mode needs none)")
    end
    return nothing
end

function _smoke_test_archive(tar_path::String, bundle_name::String)::Nothing
    tmp_dir = mktempdir(; prefix = "strataplots_smoke_")
    try
        run(`tar -xzf $tar_path -C $tmp_dir`)
        launcher = joinpath(tmp_dir, bundle_name, BIN_NAME)
        isfile(launcher) || error("Extracted launcher missing: $launcher")
        out = read(`env -i PATH=/usr/bin:/bin HOME=/tmp $launcher --headless --backend=cpu --frames=10`, String)
        print(out)
        occursin("max_frame_alloc_bytes=0", out) || error("Clean-PATH smoke test failed zero-alloc check")
        println("Clean-PATH smoke test PASSED (PATH=/usr/bin:/bin, no julia on PATH)")
    finally
        rm(tmp_dir; recursive = true, force = true)
    end
    return nothing
end

function main(args::Vector{String})
    rebuild = "--rebuild" in args
    cpu_target = get(ENV, "JULIA_CPU_TARGET", "generic")
    bin_path = joinpath(PKG_ROOT, "build", BIN_NAME)
    buildinfo_path = bin_path * ".buildinfo"
    info = read_buildinfo(buildinfo_path)

    if rebuild || !isfile(bin_path) || !buildinfo_matches_target(info, cpu_target)
        println("Building trimmed binary for JULIA_CPU_TARGET=$cpu_target ...")
        env_cmd = addenv(Cmd(`./run.sh trim`; dir = PKG_ROOT), "JULIA_CPU_TARGET" => cpu_target)
        run(env_cmd)
        info = read_buildinfo(buildinfo_path)
    end
    isfile(bin_path) || error("Missing trimmed binary: $bin_path")
    buildinfo_matches_target(info, cpu_target) || error("Build cache target mismatch: expected $cpu_target, got $info")

    os_tag = Sys.islinux() ? "linux" : (Sys.isapple() ? "macos" : "windows")
    bundle_name = "$(BIN_NAME)-$(os_tag)-$(Sys.ARCH)"
    dist_dir = joinpath(PKG_ROOT, "build", "dist")
    stage_dir = joinpath(dist_dir, bundle_name)
    bin_dir = joinpath(stage_dir, "bin")
    lib_dir = joinpath(stage_dir, "lib")
    rm(stage_dir; recursive = true, force = true)
    mkpath(bin_dir)
    mkpath(lib_dir)

    staged_bin = joinpath(bin_dir, BIN_NAME)
    cp(bin_path, staged_bin; force = true)
    chmod(staged_bin, 0o755)
    cp(buildinfo_path, joinpath(stage_dir, "buildinfo.txt"); force = true)
    license_src = joinpath(PKG_ROOT, "LICENSE")
    isfile(license_src) && cp(license_src, joinpath(stage_dir, "LICENSE"); force = true)
    n_libs = _stage_runtime_libs!(bin_path, lib_dir)
    _write_bundle_readme(joinpath(stage_dir, "README.txt"), cpu_target, filesize(bin_path))

    launcher = joinpath(stage_dir, BIN_NAME)
    write(launcher, render_launcher_script(BIN_NAME; is_apple = Sys.isapple()))
    chmod(launcher, 0o755)

    tar_path = joinpath(dist_dir, "$(bundle_name).tar.gz")
    rm(tar_path; force = true)
    run(`tar -czf $tar_path -C $dist_dir $bundle_name`)

    bin_mib = round(filesize(bin_path) / (1024 * 1024); digits = 2)
    tar_mib = round(filesize(tar_path) / (1024 * 1024); digits = 2)
    println("Packaged bundle:  $stage_dir ($n_libs direct runtime libs, exe=$(bin_mib) MiB)")
    println("Packaged archive: $tar_path ($(tar_mib) MiB)")
    _smoke_test_archive(tar_path, bundle_name)
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
