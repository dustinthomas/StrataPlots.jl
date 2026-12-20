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
       rasterize_reference!,
       ViewMode, VIEW_FIT, VIEW_MANUAL, VIEW_FOLLOW,
       AxisLimits, LayerData, TraceHandle, RuleHandle, AxisHandle, FigureHandle, PlotSession,
       viewer, figure!, axis!, lines!, hline!, vline!, update!, plot,
       limits, set_limits!, reset_limits!, remove!, clear!, close!,
       prepare_axis!, render_figure!

include("colors.jl")
include("reference_workload.jl")
include("handles.jl")

end # module StrataPlots
