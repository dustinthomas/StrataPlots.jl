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
       mark_presented!, acknowledge_presented!, wait_presented, viewer_stats,
       ViewerEventKind, EVT_NONE, EVT_SLIDER, EVT_TOGGLE, EVT_BUTTON, EVT_LIMITS, EVT_CURSOR, EVT_CLOSE,
       ViewerEvent, SliderHandle, ToggleHandle, ButtonHandle, ControlPanel,
       control_panel, slider!, toggle!, button!, value, on_event!,
       emit_control_event!, drain_control_events!, poll_events!, resync_controls!, render_controls!,
       FigureSnapshot, encode_png_bytes, snapshot, savefig,
       LivePlotHandle, step_live_figure!, run_live_figure!, stop_live_figure!, run_live_revise!,
       FigureAppState, run_figure_app!, run_figure_headless!

include("colors.jl")
include("reference_workload.jl")
include("handles.jl")
include("bridge.jl")
include("controls.jl")
include("snapshot.jl")
include("live.jl")
include("app.jl")

end # module StrataPlots
