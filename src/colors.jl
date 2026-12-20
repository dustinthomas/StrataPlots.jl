"""
    resolve_color(c) -> ColorRGBA

Resolve a named color symbol or an existing `Strata.ColorRGBA` into a packed ARGB8888 `ColorRGBA`.
"""
@inline resolve_color(c::ColorRGBA)::ColorRGBA = c

function resolve_color(sym::Symbol)::ColorRGBA
    sym === :teal   && return rgba(20, 184, 166)
    sym === :orange && return rgba(251, 146, 60)
    sym === :blue   && return rgba(56, 189, 248)
    sym === :red    && return rgba(248, 113, 113)
    sym === :green  && return rgba(52, 211, 153)
    sym === :amber  && return rgba(245, 158, 11)
    sym === :purple && return rgba(167, 139, 250)
    sym === :gray   && return rgba(148, 163, 184)
    sym === :white  && return rgba(248, 250, 252)
    sym === :black  && return rgba(15, 23, 42)
    throw(ArgumentError("Unknown color symbol: :$sym"))
end
