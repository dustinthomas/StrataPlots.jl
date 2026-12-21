@testset "VS Code snapshots, PNG/CSV export, and multimedia display" begin
    sess = viewer(:snap_test)
    fig = figure!(sess, :demo; title = "Snapshot Demo", width = 320, height = 200)
    ax = axis!(fig, :main; xlabel = "t", ylabel = "v")
    xs = collect(range(0.0, 10.0, length = 100))
    lines!(ax, :sig, xs, sin.(xs); color = :teal)
    hline!(ax, :lim, 0.8; color = :amber)

    @test_throws ArgumentError snapshot(fig; width = 32)
    @test_throws ArgumentError snapshot(fig; height = 32)
    @test_throws ArgumentError encode_png_bytes(UInt32[], 0, 1)
    @test_throws ArgumentError encode_png_bytes(UInt32[0], 10, 10)

    snap = snapshot(fig)
    @test snap.width == 320 && snap.height == 200
    @test any(!=(rgba(15, 23, 42)), snap.pixels)

    # Multimedia MIME"image/png" and concise text/plain
    @test showable(MIME"image/png"(), snap) == true
    raw = repr(MIME"image/png"(), snap)
    @test length(raw) > 100
    @test raw[1:8] == UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]

    plain = sprint(show, MIME"text/plain"(), snap)
    @test occursin("FigureSnapshot(:demo, 320x200", plain)

    # savefig PNG (round-trip decode via Strata.load_png) and CSV
    mktempdir() do d
        png_path = joinpath(d, "out.png")
        csv_path = joinpath(d, "out.csv")
        @test savefig(fig, png_path) == png_path
        @test isfile(png_path)
        decoded = Strata.load_png(png_path)
        @test decoded !== nothing
        @test decoded.width == 320 && decoded.height == 200

        @test savefig(fig, csv_path) == csv_path
        csv_lines = readlines(csv_path)
        @test csv_lines[1] == "axis,trace,x,y"
        @test length(csv_lines) == 101

        @test_throws ArgumentError savefig(fig, joinpath(d, "out.xyz"))
    end

    # Cell example runs headless end-to-end
    cell_mod = Module(:CellsSmoke)
    Base.include(cell_mod, joinpath(@__DIR__, "..", "examples", "signals_lab_cells.jl"))
    close!(viewer(:signals))
    close!(sess)
end
