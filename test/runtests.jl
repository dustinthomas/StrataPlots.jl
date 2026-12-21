using Test
using Strata
using StrataPlots
using InteractiveUtils: code_typed

@testset "StrataPlots.jl" begin
    include("test_reference_workload.jl")
    include("test_handles.jl")
    include("test_bridge.jl")
    include("test_controls.jl")
    include("test_snapshot.jl")
    include("test_live.jl")
    include("test_app.jl")
    include("test_packaging.jl")
end
