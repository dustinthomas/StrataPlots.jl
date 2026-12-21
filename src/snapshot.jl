"""
    FigureSnapshot

Rendered ARGB8888 pixel snapshot of a [`FigureHandle`](@ref) supporting Julia's
multimedia display interface (`MIME"image/png"` and concise terminal `text/plain`).
"""
struct FigureSnapshot
    name::Symbol
    width::Int
    height::Int
    revision::UInt64
    pixels::Vector{UInt32}
end

# ---------------------------------------------------------------------------
# Pure-Julia PNG byte encoder (uncompressed zlib stored blocks, zero deps)
# ---------------------------------------------------------------------------

function _png_crc32(data::Vector{UInt8}, start_i::Int, len::Int)::UInt32
    crc = UInt32(0xffffffff)
    @inbounds for i in start_i:(start_i + len - 1)
        crc ⊻= UInt32(data[i])
        for _ in 1:8
            crc = (crc & UInt32(1)) != UInt32(0) ? ((crc >> 1) ⊻ UInt32(0xedb88320)) : (crc >> 1)
        end
    end
    return ~crc
end

function _png_adler32(data::Vector{UInt8})::UInt32
    s1 = UInt32(1)
    s2 = UInt32(0)
    modv = UInt32(65521)
    @inbounds for b in data
        s1 = (s1 + UInt32(b)) % modv
        s2 = (s2 + s1) % modv
    end
    return (s2 << 16) | s1
end

function _put_be32!(buf::Vector{UInt8}, off::Int, v::UInt32)::Nothing
    @inbounds begin
        buf[off]     = UInt8((v >> 24) & 0xff)
        buf[off + 1] = UInt8((v >> 16) & 0xff)
        buf[off + 2] = UInt8((v >> 8) & 0xff)
        buf[off + 3] = UInt8(v & 0xff)
    end
    return nothing
end

function _push_be32!(out::Vector{UInt8}, v::UInt32)::Nothing
    push!(out, UInt8((v >> 24) & 0xff))
    push!(out, UInt8((v >> 16) & 0xff))
    push!(out, UInt8((v >> 8) & 0xff))
    push!(out, UInt8(v & 0xff))
    return nothing
end

function _push_png_chunk!(out::Vector{UInt8}, tag::NTuple{4, UInt8}, payload::Vector{UInt8})::Nothing
    plen = length(payload)
    _push_be32!(out, UInt32(plen))
    tag_pos = length(out) + 1
    push!(out, tag[1], tag[2], tag[3], tag[4])
    append!(out, payload)
    crc = _png_crc32(out, tag_pos, 4 + plen)
    _push_be32!(out, crc)
    return nothing
end

function _build_rgba_scanlines(pixels::Vector{UInt32}, width::Int, height::Int)::Vector{UInt8}
    stride = 1 + width * 4
    raw = Vector{UInt8}(undef, height * stride)
    @inbounds for y in 0:(height - 1)
        row_off = y * stride
        raw[row_off + 1] = 0x00
        p_off = y * width
        for x in 1:width
            px = pixels[p_off + x]
            o = row_off + 1 + (x - 1) * 4
            raw[o + 1] = UInt8((px >> 16) & 0xff) # R
            raw[o + 2] = UInt8((px >> 8) & 0xff)  # G
            raw[o + 3] = UInt8(px & 0xff)         # B
            raw[o + 4] = UInt8((px >> 24) & 0xff) # A
        end
    end
    return raw
end

function _build_zlib_stored(raw::Vector{UInt8})::Vector{UInt8}
    nraw = length(raw)
    nblocks = max(1, cld(nraw, 65535))
    idat = Vector{UInt8}(undef, 2 + nraw + nblocks * 5 + 4)
    @inbounds idat[1] = 0x78
    @inbounds idat[2] = 0x01
    pos = 3
    src = 1
    while src <= nraw
        blk = min(65535, nraw - src + 1)
        last = (src + blk - 1) >= nraw
        nblk = UInt16(blk) ⊻ 0xffff
        @inbounds begin
            idat[pos]     = last ? 0x01 : 0x00
            idat[pos + 1] = UInt8(blk & 0xff)
            idat[pos + 2] = UInt8((blk >> 8) & 0xff)
            idat[pos + 3] = UInt8(nblk & 0xff)
            idat[pos + 4] = UInt8((nblk >> 8) & 0xff)
        end
        pos += 5
        copyto!(idat, pos, raw, src, blk)
        pos += blk
        src += blk
    end
    _put_be32!(idat, pos, _png_adler32(raw))
    return idat
end

"""
    encode_png_bytes(pixels::Vector{UInt32}, width::Int, height::Int) -> Vector{UInt8}

Encode an ARGB8888 pixel buffer into a valid RGBA PNG byte vector without external dependencies.
"""
function encode_png_bytes(pixels::Vector{UInt32}, width::Int, height::Int)::Vector{UInt8}
    (width > 0 && height > 0) || throw(ArgumentError("PNG dimensions must be positive, got $(width)x$(height)"))
    length(pixels) >= width * height || throw(ArgumentError("Pixel buffer too short for $(width)x$(height)"))

    out = UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
    ihdr = zeros(UInt8, 13)
    _put_be32!(ihdr, 1, UInt32(width))
    _put_be32!(ihdr, 5, UInt32(height))
    @inbounds ihdr[9] = UInt8(8)
    @inbounds ihdr[10] = UInt8(6)
    _push_png_chunk!(out, (UInt8('I'), UInt8('H'), UInt8('D'), UInt8('R')), ihdr)

    raw = _build_rgba_scanlines(pixels, width, height)
    idat = _build_zlib_stored(raw)
    _push_png_chunk!(out, (UInt8('I'), UInt8('D'), UInt8('A'), UInt8('T')), idat)
    _push_png_chunk!(out, (UInt8('I'), UInt8('E'), UInt8('N'), UInt8('D')), UInt8[])
    return out
end

# ---------------------------------------------------------------------------
# Headless snapshot & savefig (PNG / CSV)
# ---------------------------------------------------------------------------

"""
    snapshot(fig::FigureHandle; width = fig.width, height = fig.height, atlas = nothing, bg = rgba(15, 23, 42)) -> FigureSnapshot

Render `fig` headlessly using Strata's pure-Julia CPU rasterizer and return a [`FigureSnapshot`](@ref).
Works with no display, no SDL window, and no OpenGL context.
"""
function snapshot(fig::FigureHandle;
                  width::Int = fig.width,
                  height::Int = fig.height,
                  atlas::Union{Nothing, SDFFontAtlas} = nothing,
                  bg::ColorRGBA = rgba(15, 23, 42))::FigureSnapshot
    width >= 64 || throw(ArgumentError("Snapshot width must be >= 64, got $width"))
    height >= 64 || throw(ArgumentError("Snapshot height must be >= 64, got $height"))
    font_atlas = atlas === nothing ? empty_sdf_atlas() : atlas
    ui = UIContext(font_atlas, InputState())
    list = DrawList(32768)
    fb = Framebuffer(width, height)
    render_figure!(list, ui, fig; width = Float32(width), height = Float32(height))
    clear!(fb, bg)
    execute!(fb, list, font_atlas)
    rev = fig.revision
    for ax in fig.axes
        rev = max(rev, ax.revision[])
    end
    return FigureSnapshot(fig.name, width, height, rev, copy(fb.pixels))
end

function _write_figure_csv(fig::FigureHandle, path::String)::Nothing
    open(path, "w") do io
        println(io, "axis,trace,x,y")
        for ax in fig.axes
            for tr in ax.traces
                xs = tr.data.xs
                ys = tr.data.ys
                for i in eachindex(xs)
                    @inbounds println(io, ax.name, ',', tr.name, ',', xs[i], ',', ys[i])
                end
            end
        end
    end
    return nothing
end

"""
    savefig(fig::FigureHandle, path::AbstractString; width = fig.width, height = fig.height, atlas = nothing) -> String

Save `fig` to `path`. Supports `.png` (headless CPU rasterization) and `.csv` (full source data).
"""
function savefig(fig::FigureHandle, path::AbstractString;
                 width::Int = fig.width,
                 height::Int = fig.height,
                 atlas::Union{Nothing, SDFFontAtlas} = nothing)::String
    p = String(path)
    low = lowercase(p)
    if endswith(low, ".png")
        snap = snapshot(fig; width = width, height = height, atlas = atlas)
        bytes = encode_png_bytes(snap.pixels, snap.width, snap.height)
        write(p, bytes)
        return p
    elseif endswith(low, ".csv")
        _write_figure_csv(fig, p)
        return p
    end
    throw(ArgumentError("Unsupported savefig format for '$p' (expected .png or .csv)"))
end

# ---------------------------------------------------------------------------
# Julia multimedia display interface
# ---------------------------------------------------------------------------

Base.showable(::MIME"image/png", ::FigureSnapshot)::Bool = true

function Base.show(io::IO, ::MIME"image/png", snap::FigureSnapshot)::Nothing
    write(io, encode_png_bytes(snap.pixels, snap.width, snap.height))
    return nothing
end

function Base.show(io::IO, ::MIME"text/plain", snap::FigureSnapshot)::Nothing
    print(io, "FigureSnapshot(:", snap.name, ", ", snap.width, "x", snap.height, ", rev=", snap.revision, ")")
    return nothing
end
