"""
    StrataPlots

Interactive 2D plotting and native deployment built on Strata.jl.
"""
module StrataPlots

using Strata

export resolve_color,
       ReferenceSignalWorkload,
       build_reference_workload,
       update_reference_signal!,
       render_reference_drawlist!,
       rasterize_reference!

include("colors.jl")
include("reference_workload.jl")

end # module StrataPlots
