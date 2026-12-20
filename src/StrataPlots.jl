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
       prepare_axis!, render_figure!,
       STRATAPLOTS_PROTO_VERSION,
       ViewerStats, ViewerHost, ViewerClient,
       default_viewer_spec, create_viewer_host, attach_viewer, create_inmemory_viewer_pair,
       disconnect!, reconnect!, publish_figure!, acquire_figure_frame!,
       mark_presented!, acknowledge_presented!, wait_presented, viewer_stats

include("colors.jl")
include("reference_workload.jl")
include("handles.jl")
include("bridge.jl")

end # module StrataPlots
