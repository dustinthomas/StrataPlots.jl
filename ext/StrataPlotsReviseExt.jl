# Optional Revise extension. Loaded only when both StrataPlots and Revise are active.
# Never loaded by trimmed native builds.

module StrataPlotsReviseExt

using Revise
using Strata
using StrataPlots

function _revise_before_step!(lh::StrataPlots.LivePlotHandle)::Nothing
    if !isempty(Revise.revision_queue)
        Revise.revise()
    end
    return nothing
end

function StrataPlots.run_live_revise!(fig::FigureHandle, state, transform_fn;
                                      headless_frames::Int = 0,
                                      err_io::IO = stderr)::LivePlotHandle
    return run_live_figure!(
        fig, state, transform_fn;
        headless_frames = headless_frames,
        before_step = _revise_before_step!,
        err_io = err_io,
    )
end

end # module StrataPlotsReviseExt
