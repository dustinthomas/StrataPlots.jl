"""
    ViewerEventKind

Event opcode (`UInt8` enum) sent from the native viewer host back to Julia.
"""
@enum ViewerEventKind::UInt8 begin
    EVT_NONE   = 0x00
    EVT_SLIDER = 0x01
    EVT_TOGGLE = 0x02
    EVT_BUTTON = 0x03
    EVT_LIMITS = 0x04
    EVT_CURSOR = 0x05
    EVT_CLOSE  = 0x06
end

"""
    ViewerEvent

Immutable `isbits` event packet transported over `Strata`'s lock-free `ShmCommand` ring.
"""
struct ViewerEvent
    kind::ViewerEventKind
    param_id::Int32
    seq::UInt64
    revision::UInt64
    v1::Float64
    v2::Float64
end

ViewerEvent(kind::ViewerEventKind, param_id::Int32;
            seq::UInt64 = UInt64(0), revision::UInt64 = UInt64(0),
            v1::Float64 = 0.0, v2::Float64 = 0.0) =
    ViewerEvent(kind, param_id, seq, revision, v1, v2)

"""
    SliderHandle

Persistent handle to an interactive slider control bound to a figure.
"""
mutable struct SliderHandle
    name::Symbol
    label::String
    min_val::Float64
    max_val::Float64
    step::Float64
    val::Float64
    param_id::Int32
    wid::WidgetID
end

"""
    ToggleHandle

Persistent handle to a boolean toggle control bound to a figure.
"""
mutable struct ToggleHandle
    name::Symbol
    label::String
    val::Bool
    param_id::Int32
    wid::WidgetID
end

"""
    ButtonHandle

Persistent handle to a discrete button control bound to a figure.
"""
mutable struct ButtonHandle
    name::Symbol
    label::String
    clicks::Int
    param_id::Int32
    wid::WidgetID
end

"""
    ControlPanel

Concrete typed container for a figure's controls, event filters, and subscriptions.
"""
mutable struct ControlPanel
    sliders::Vector{SliderHandle}
    toggles::Vector{ToggleHandle}
    buttons::Vector{ButtonHandle}
    slider_idx::Dict{Symbol, Int}
    toggle_idx::Dict{Symbol, Int}
    button_idx::Dict{Symbol, Int}
    param_to_name::Dict{Int32, Symbol}
    callbacks::Dict{Symbol, Function}
    next_param_id::Int32
    last_seq::UInt64
    last_revision::UInt64
    rejected_events::UInt64
    coalesced_events::UInt64
    event_buf::Vector{ViewerEvent}
end

const _FIGURE_CONTROLS = WeakKeyDict{FigureHandle, ControlPanel}()

"""
    control_panel(fig::FigureHandle) -> ControlPanel

Return the `ControlPanel` associated with `fig`, creating it on first access.
"""
function control_panel(fig::FigureHandle)::ControlPanel
    existing = get(_FIGURE_CONTROLS, fig, nothing)
    existing !== nothing && return existing
    panel = ControlPanel(
        SliderHandle[], ToggleHandle[], ButtonHandle[],
        Dict{Symbol, Int}(), Dict{Symbol, Int}(), Dict{Symbol, Int}(),
        Dict{Int32, Symbol}(), Dict{Symbol, Function}(),
        Int32(1), UInt64(0), UInt64(0), UInt64(0), UInt64(0),
        ViewerEvent[],
    )
    _FIGURE_CONTROLS[fig] = panel
    return panel
end

function _alloc_param_id!(panel::ControlPanel, name::Symbol)::Int32
    pid = panel.next_param_id
    panel.next_param_id += Int32(1)
    panel.param_to_name[pid] = name
    return pid
end

"""
    slider!(fig::FigureHandle, name::Symbol, min_val::Real, max_val::Real; value = min_val, step = 0.0, label = string(name)) -> SliderHandle

Get or create a named slider control on `fig`.
"""
function slider!(fig::FigureHandle, name::Symbol, min_val::Real, max_val::Real;
                 value::Real = min_val,
                 step::Real = 0.0,
                 label::AbstractString = string(name))::SliderHandle
    lo, hi, st = Float64(min_val), Float64(max_val), Float64(step)
    (isfinite(lo) && isfinite(hi) && hi > lo) || throw(ArgumentError("Slider :$name requires finite max > min"))
    (isfinite(st) && st >= 0.0) || throw(ArgumentError("Slider :$name requires finite step >= 0"))
    clamped = clamp(Float64(value), lo, hi)
    panel = control_panel(fig)
    pos = get(panel.slider_idx, name, 0)
    if pos > 0
        sh = panel.sliders[pos]
        sh.label = String(label)
        sh.min_val = lo
        sh.max_val = hi
        sh.step = st
        sh.val = clamped
        return sh
    end
    pid = _alloc_param_id!(panel, name)
    sh = SliderHandle(name, String(label), lo, hi, st, clamped, pid, widget_id("ctrl_s_$(fig.name)_$(name)"))
    push!(panel.sliders, sh)
    panel.slider_idx[name] = length(panel.sliders)
    return sh
end

"""
    toggle!(fig::FigureHandle, name::Symbol; value = false, label = string(name)) -> ToggleHandle

Get or create a named boolean toggle control on `fig`.
"""
function toggle!(fig::FigureHandle, name::Symbol;
                 value::Bool = false,
                 label::AbstractString = string(name))::ToggleHandle
    panel = control_panel(fig)
    pos = get(panel.toggle_idx, name, 0)
    if pos > 0
        th = panel.toggles[pos]
        th.label = String(label)
        th.val = value
        return th
    end
    pid = _alloc_param_id!(panel, name)
    th = ToggleHandle(name, String(label), value, pid, widget_id("ctrl_t_$(fig.name)_$(name)"))
    push!(panel.toggles, th)
    panel.toggle_idx[name] = length(panel.toggles)
    return th
end

"""
    button!(fig::FigureHandle, name::Symbol; label = string(name)) -> ButtonHandle

Get or create a named discrete button control on `fig`.
"""
function button!(fig::FigureHandle, name::Symbol;
                 label::AbstractString = string(name))::ButtonHandle
    panel = control_panel(fig)
    pos = get(panel.button_idx, name, 0)
    if pos > 0
        bh = panel.buttons[pos]
        bh.label = String(label)
        return bh
    end
    pid = _alloc_param_id!(panel, name)
    bh = ButtonHandle(name, String(label), 0, pid, widget_id("ctrl_b_$(fig.name)_$(name)"))
    push!(panel.buttons, bh)
    panel.button_idx[name] = length(panel.buttons)
    return bh
end

"""
    value(ctrl)

Return the current value of a `SliderHandle`, `ToggleHandle`, or click count of a `ButtonHandle`.
"""
@inline value(s::SliderHandle)::Float64 = s.val
@inline value(t::ToggleHandle)::Bool = t.val
@inline value(b::ButtonHandle)::Int = b.clicks

"""
    on_event!(fig::FigureHandle, name::Symbol, fn::Function) -> Nothing

Register or replace the callback for control/event `name` on `fig`.
"""
function on_event!(fig::FigureHandle, name::Symbol, fn::Function)::Nothing
    panel = control_panel(fig)
    panel.callbacks[name] = fn
    return nothing
end

# ---------------------------------------------------------------------------
# Event transport over Strata's bounded ShmCommand ring
# ---------------------------------------------------------------------------

@inline function _is_coalescible(kind::ViewerEventKind)::Bool
    return kind == EVT_SLIDER || kind == EVT_LIMITS || kind == EVT_CURSOR
end

function _encode_event(ev::ViewerEvent)::Strata.ShmCommand
    return Strata.ShmCommand(
        SHM_CMD_SET_PARAM;
        flags = UInt16(ev.kind),
        param_id = ev.param_id,
        arg_i64 = Int64(ev.revision),
        arg_f64 = ev.v1,
        arg_f64_2 = ev.v2,
        seq = ev.seq,
    )
end

function _decode_event(cmd::Strata.ShmCommand)::ViewerEvent
    raw_kind = cmd.flags
    kind = raw_kind <= UInt16(EVT_CLOSE) ? ViewerEventKind(UInt8(raw_kind)) : EVT_NONE
    rev = cmd.arg_i64 >= 0 ? UInt64(cmd.arg_i64) : UInt64(0)
    return ViewerEvent(kind, cmd.param_id, cmd.seq, rev, cmd.arg_f64, cmd.arg_f64_2)
end

"""
    emit_control_event!(host::ViewerHost, ev::ViewerEvent) -> Bool

Push `ev` from the viewer host onto the bounded shared-memory command ring.
Returns `false` if disconnected or if the ring is full.
"""
function emit_control_event!(host::ViewerHost, ev::ViewerEvent)::Bool
    host.connected || return false
    return shm_send_cmd!(host.shm, _encode_event(ev))
end

function _find_coalesce_slot(out::Vector{ViewerEvent}, ev::ViewerEvent)::Int
    for i in eachindex(out)
        prev = @inbounds out[i]
        if prev.kind == ev.kind && prev.param_id == ev.param_id
            return i
        end
    end
    return 0
end

"""
    drain_control_events!(client::ViewerClient, out::Vector{ViewerEvent}; max_events = 64) -> Int

Drain up to `max_events` commands from `client`, coalescing continuous events
(`EVT_SLIDER`, `EVT_LIMITS`, `EVT_CURSOR`) per `(kind, param_id)` while preserving
ordered discrete actions (`EVT_TOGGLE`, `EVT_BUTTON`, `EVT_CLOSE`).
Returns the number of coalesced continuous events.
"""
function drain_control_events!(client::ViewerClient, out::Vector{ViewerEvent}; max_events::Int = 64)::Int
    empty!(out)
    client.connected || return 0
    coalesced = 0
    for _ in 1:max_events
        ok, cmd = shm_poll_cmd!(client.shm)
        ok || break
        ev = _decode_event(cmd)
        ev.kind == EVT_NONE && continue
        if _is_coalescible(ev.kind)
            slot = _find_coalesce_slot(out, ev)
            if slot > 0
                @inbounds out[slot] = ev
                coalesced += 1
                continue
            end
        end
        push!(out, ev)
    end
    return coalesced
end

function _apply_control_event!(panel::ControlPanel, ev::ViewerEvent)::Bool
    name = get(panel.param_to_name, ev.param_id, nothing)
    if ev.kind == EVT_SLIDER && name !== nothing
        pos = get(panel.slider_idx, name, 0)
        pos == 0 && return false
        sh = panel.sliders[pos]
        sh.val = clamp(ev.v1, sh.min_val, sh.max_val)
        cb = get(panel.callbacks, name, nothing)
        cb !== nothing && cb(sh.val)
        return true
    elseif ev.kind == EVT_TOGGLE && name !== nothing
        pos = get(panel.toggle_idx, name, 0)
        pos == 0 && return false
        th = panel.toggles[pos]
        th.val = ev.v1 != 0.0
        cb = get(panel.callbacks, name, nothing)
        cb !== nothing && cb(th.val)
        return true
    elseif ev.kind == EVT_BUTTON && name !== nothing
        pos = get(panel.button_idx, name, 0)
        pos == 0 && return false
        bh = panel.buttons[pos]
        bh.clicks += 1
        cb = get(panel.callbacks, name, nothing)
        cb !== nothing && cb(bh.clicks)
        return true
    elseif ev.kind == EVT_CLOSE
        cb = get(panel.callbacks, :close, nothing)
        cb !== nothing && cb(ev)
        return true
    end
    return false
end

"""
    poll_events!(fig::FigureHandle, client::ViewerClient; max_events = 64) -> Int

Drain pending viewer events, reject stale/out-of-order events, update control handles,
and invoke registered `on_event!` callbacks. Returns the number of applied events.
"""
function poll_events!(fig::FigureHandle, client::ViewerClient; max_events::Int = 64)::Int
    panel = control_panel(fig)
    panel.coalesced_events += UInt64(drain_control_events!(client, panel.event_buf; max_events = max_events))
    applied = 0
    for ev in panel.event_buf
        is_stale_seq = ev.seq != UInt64(0) && ev.seq <= panel.last_seq
        is_stale_rev = ev.revision != UInt64(0) && ev.revision < panel.last_revision
        if is_stale_seq || is_stale_rev
            panel.rejected_events += UInt64(1)
            continue
        end
        ev.seq > panel.last_seq && (panel.last_seq = ev.seq)
        ev.revision > panel.last_revision && (panel.last_revision = ev.revision)
        _apply_control_event!(panel, ev) && (applied += 1)
    end
    return applied
end

"""
    resync_controls!(fig::FigureHandle, host::ViewerHost) -> Int

Push all current slider and toggle states back over `host` after reconnection.
Returns the number of state events queued.
"""
function resync_controls!(fig::FigureHandle, host::ViewerHost)::Int
    panel = control_panel(fig)
    sent = 0
    for sh in panel.sliders
        ev = ViewerEvent(EVT_SLIDER, sh.param_id; revision = fig.revision, v1 = sh.val)
        emit_control_event!(host, ev) && (sent += 1)
    end
    for th in panel.toggles
        ev = ViewerEvent(EVT_TOGGLE, th.param_id; revision = fig.revision, v1 = th.val ? 1.0 : 0.0)
        emit_control_event!(host, ev) && (sent += 1)
    end
    return sent
end

"""
    render_controls!(list::DrawList, ui::UIContext, panel::ControlPanel; width = 240.0f0, height = 400.0f0) -> Nothing

Render `panel`'s sliders, toggles, and buttons into `list` using Strata widgets (`0 B/frame` steady state).
"""
function render_controls!(list::DrawList, ui::UIContext, panel::ControlPanel;
                          width::Float32 = 240.0f0,
                          height::Float32 = 400.0f0)::Nothing
    reset!(list)
    begin_frame!(ui, Rect(0.0f0, 0.0f0, width, height), 0.016f0)
    begin_vstack!(ui; gap = 8.0f0, padding = Edges(8.0f0), weight = 1.0f0)
    for i in 1:length(panel.sliders)
        @inbounds sh = panel.sliders[i]
        nv = ui_slider!(ui, sh.wid, sh.label, Float32(sh.val), Float32(sh.min_val), Float32(sh.max_val);
                        width = width - 16.0f0, step = Float32(sh.step))
        sh.val = Float64(nv)
    end
    for i in 1:length(panel.toggles)
        @inbounds th = panel.toggles[i]
        th.val = ui_toggle!(ui, th.wid, th.label, th.val)
    end
    for i in 1:length(panel.buttons)
        @inbounds bh = panel.buttons[i]
        if ui_button!(ui, bh.wid, bh.label)
            bh.clicks += 1
        end
    end
    end_container!(ui)
    end_frame!(ui, list)
    return nothing
end
