@testset "Portable packaging helpers" begin
    pkg_mod = Module(:PackagingTest)
    Base.include(pkg_mod, joinpath(@__DIR__, "..", "scripts", "package_app.jl"))

    # Host driver/system library exclusions
    @test pkg_mod.is_excluded_host_lib("libc.so.6") == true
    @test pkg_mod.is_excluded_host_lib("libm.so.6") == true
    @test pkg_mod.is_excluded_host_lib("libSDL2-2.0.so.0") == true
    @test pkg_mod.is_excluded_host_lib("libfreetype.so.6") == true
    @test pkg_mod.is_excluded_host_lib("libGL.so.1") == true
    @test pkg_mod.is_excluded_host_lib("libX11.so.6") == true
    @test pkg_mod.is_excluded_host_lib("libwayland-client.so.0") == true
    @test pkg_mod.is_excluded_host_lib("libjulia.so.1.12") == false
    @test pkg_mod.is_excluded_host_lib("libopenlibm.so") == false

    # Runtime library classification
    @test pkg_mod.is_julia_runtime_lib("/opt/julia/lib/libjulia.so"; julia_prefix = "/opt/julia") == true
    @test pkg_mod.is_julia_runtime_lib("/usr/lib/libc.so.6"; julia_prefix = "/opt/julia") == false
    @test pkg_mod.is_julia_runtime_lib(""; julia_prefix = "/opt/julia") == false

    # Build cache identity includes JULIA_CPU_TARGET
    mktempdir() do d
        bi = joinpath(d, "strataplots_signals.buildinfo")
        write(bi, "binary=strataplots_signals\ncpu_target=generic\njulia_version=1.12.7\n")
        info = pkg_mod.read_buildinfo(bi)
        @test pkg_mod.buildinfo_matches_target(info, "generic") == true
        @test pkg_mod.buildinfo_matches_target(info, "znver3") == false
        @test isempty(pkg_mod.read_buildinfo(joinpath(d, "missing.buildinfo")))
    end

    # Relative LD_LIBRARY_PATH launcher generation
    sh = pkg_mod.render_launcher_script("strataplots_signals")
    @test occursin("LD_LIBRARY_PATH", sh)
    @test occursin("\$DIR/lib:\$DIR/lib/julia", sh)
    @test occursin("exec \"\$DIR/bin/strataplots_signals\"", sh)

    sh_mac = pkg_mod.render_launcher_script("strataplots_signals"; is_apple = true)
    @test occursin("DYLD_LIBRARY_PATH", sh_mac)
end
