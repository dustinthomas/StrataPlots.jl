# Zero-dependency CRAP score analyzer for StrataPlots.jl.
#
#   CRAP(m) = CC^2 * (1 - cov)^3 + CC
#
# Collects per-line execution counts via Julia 1.12's LCOV tracefile flag in a
# temporary directory and computes exact per-method Cyclomatic Complexity (CC)
# from Julia's built-in AST parser.
#
# Usage:
#   julia --startup-file=no --project=. scripts/crap_score.jl [options] [src/file.jl ...]
#
# Options:
#   --threshold=<float>   CRAP hotspot threshold (default: 20.0)
#   --top=<int>           Max methods to print (default: 30)
#   --all                 Print all methods
#   --strict              Exit non-zero if any method exceeds threshold
#   --report-only         Always exit 0 even if threshold is exceeded
#   --lcov=<path>         Use an existing LCOV tracefile instead of running tests (repeatable)

const ROOT = normpath(joinpath(@__DIR__, ".."))

struct MethodCRAP
    file::String
    line::Int
    end_line::Int
    name::String
    cc::Int
    inst_lines::Int
    hit_lines::Int
    cov::Float64
    crap::Float64
end

function unwrap_func_expr(ex)
    cur = ex
    while cur isa Expr
        if cur.head === :function
            return cur
        elseif cur.head === :(=) && length(cur.args) >= 2 && is_func_sig(cur.args[1])
            return cur
        elseif cur.head === :macrocall
            found = nothing
            for a in reverse(cur.args)
                if !(a isa LineNumberNode)
                    found = a
                    break
                end
            end
            found === nothing && return nothing
            cur = found
        else
            return nothing
        end
    end
    return nothing
end

function is_func_sig(lhs)::Bool
    lhs isa Expr || return false
    lhs.head === :call && return true
    lhs.head === :(::) && length(lhs.args) >= 1 && return is_func_sig(lhs.args[1])
    lhs.head === :where && length(lhs.args) >= 1 && return is_func_sig(lhs.args[1])
    return false
end

function sig_name(sig)::String
    cur = sig
    while cur isa Expr
        if cur.head === :call && !isempty(cur.args)
            return string(cur.args[1])
        elseif cur.head === :(::) || cur.head === :where
            cur = cur.args[1]
        elseif cur.head === :tuple
            return "(anonymous)"
        else
            return string(cur)
        end
    end
    return string(cur)
end

function first_line_in_expr(ex, fallback::Int)::Int
    if ex isa LineNumberNode
        return ex.line
    elseif ex isa Expr
        for a in ex.args
            if a isa LineNumberNode
                return a.line
            end
        end
        for a in ex.args
            ln = first_line_in_expr(a, -1)
            ln > 0 && return ln
        end
    end
    return fallback
end

function count_decision_points(ex)::Int
    ex isa Expr || return 0
    dp = 0
    h = ex.head
    if h === :if || h === :elseif || h === :&& || h === :|| || h === :for || h === :while
        dp += 1
    elseif h === :try
        if length(ex.args) >= 3 && ex.args[3] !== false
            dp += 1
        end
    end
    for a in ex.args
        dp += count_decision_points(a)
    end
    return dp
end

function extract_methods(abs_path::String, rel_path::String)
    src = read(abs_path, String)
    total_lines = count(==('\n'), src) + (endswith(src, '\n') ? 0 : 1)
    ex = Meta.parseall(src; filename = abs_path)

    items = Tuple{Int, Any}[]
    cur_line = 1
    if ex isa Expr && ex.head === :toplevel
        for arg in ex.args
            if arg isa LineNumberNode
                cur_line = arg.line
            else
                push!(items, (cur_line, arg))
            end
        end
    end

    methods = NamedTuple{(:file, :line, :end_line, :name, :cc), Tuple{String, Int, Int, String, Int}}[]
    for idx in 1:length(items)
        start_ln, stmt = items[idx]
        end_ln = idx < length(items) ? max(start_ln, items[idx + 1][1] - 1) : total_lines
        fn = unwrap_func_expr(stmt)
        fn === nothing && continue
        length(fn.args) >= 2 || continue

        sig = fn.args[1]
        body = fn.args[2]
        name = sig_name(sig)
        def_ln = first_line_in_expr(body, start_ln)
        if fn.head === :function && stmt isa Expr && stmt.head === :macrocall && stmt.args[1] == GlobalRef(Core, Symbol("@doc"))
            def_ln = max(start_ln, def_ln - 1)
        elseif stmt isa Expr && stmt.head !== :macrocall
            def_ln = start_ln
        elseif stmt isa Expr && stmt.head === :macrocall && stmt.args[1] != GlobalRef(Core, Symbol("@doc"))
            def_ln = start_ln
        end
        cc = 1 + count_decision_points(body)
        push!(methods, (file = rel_path, line = def_ln, end_line = end_ln, name = name, cc = cc))
    end
    return methods
end

@inline function _norm_cov_key(p::AbstractString)::String
    np = abspath(normpath(String(p)))
    return Sys.iswindows() ? lowercase(np) : np
end

function parse_lcov!(cov::Dict{String, Dict{Int, Int}}, lcov_path::AbstractString)::Dict{String, Dict{Int, Int}}
    isfile(lcov_path) || error("LCOV file not found: $lcov_path")
    cur_file = ""
    for raw_line in eachline(lcov_path)
        line = strip(raw_line)
        if startswith(line, "SF:")
            p = strip(line[4:end])
            norm_p = _norm_cov_key(isabspath(p) ? p : joinpath(ROOT, p))
            cur_file = norm_p
            if !haskey(cov, cur_file)
                cov[cur_file] = Dict{Int, Int}()
            end
        elseif startswith(line, "DA:") && !isempty(cur_file)
            parts = split(line[4:end], ',')
            if length(parts) >= 2
                ln = tryparse(Int, parts[1])
                hits = tryparse(Int, parts[2])
                if ln !== nothing && hits !== nothing
                    cov[cur_file][ln] = get(cov[cur_file], ln, 0) + hits
                end
            end
        elseif line == "end_of_record"
            cur_file = ""
        end
    end
    return cov
end

function parse_lcov(lcov_paths::AbstractVector{<:AbstractString})::Dict{String, Dict{Int, Int}}
    cov = Dict{String, Dict{Int, Int}}()
    for p in lcov_paths
        parse_lcov!(cov, p)
    end
    return cov
end

function collect_coverage_lcov(tmp_lcov::String)::Int
    julia_exe = first(Base.julia_cmd().exec)
    eval_expr = "using Pkg; Pkg.test(; coverage=false, julia_args=[\"--pkgimages=no\", \"--code-coverage=\" * $(repr(tmp_lcov))])"
    cmd = Cmd(`$julia_exe --startup-file=no --project=$ROOT -e $eval_expr`; dir = ROOT)
    out = IOBuffer()
    proc = run(pipeline(cmd; stdout = out, stderr = out); wait = false)
    wait(proc)
    if !success(proc)
        rc = proc.exitcode != 0 ? proc.exitcode : (proc.termsignal != 0 ? 128 + proc.termsignal : 1)
        println(stderr, "Coverage test run failed (exit=$rc):")
        println(stderr, String(take!(out)))
        return rc
    end
    return 0
end

function compute_crap(cc::Int, cov::Float64)::Float64
    u = clamp(1.0 - cov, 0.0, 1.0)
    return Float64(cc)^2 * (u^3) + Float64(cc)
end

function _collect_crap_results(targets::Vector{String}, lcov::Dict{String, Dict{Int, Int}})::Vector{MethodCRAP}
    out = MethodCRAP[]
    for rel in targets
        abs_p = abspath(normpath(isabspath(rel) ? rel : joinpath(ROOT, rel)))
        isfile(abs_p) || error("Source file not found: $abs_p")
        rel_norm = relpath(abs_p, ROOT)
        da = get(lcov, _norm_cov_key(abs_p), Dict{Int, Int}())
        for m in extract_methods(abs_p, rel_norm)
            inst = 0
            hits = 0
            for (ln, cnt) in da
                if ln >= m.line && ln <= m.end_line
                    inst += 1
                    cnt > 0 && (hits += 1)
                end
            end
            cov = inst > 0 ? (hits / inst) : 0.0
            push!(out, MethodCRAP(m.file, m.line, m.end_line, m.name, m.cc, inst, hits, cov, compute_crap(m.cc, cov)))
        end
    end
    return out
end

function pad_right(s::String, w::Int)::String
    n = length(s)
    return n >= w ? s : s * repeat(" ", w - n)
end

function pad_left(s::String, w::Int)::String
    n = length(s)
    return n >= w ? s : repeat(" ", w - n) * s
end

function _discover_src_files(src_dir::String)::Vector{String}
    files = String[]
    for (dir, _, names) in walkdir(src_dir)
        for f in sort(names)
            endswith(f, ".jl") || continue
            f == "StrataPlots.jl" && continue
            push!(files, relpath(joinpath(dir, f), ROOT))
        end
    end
    sort!(files)
    return files
end

function main()
    threshold = 20.0
    top_n = 30
    show_all = false
    strict = false
    report_only = false
    lcov_paths = String[]
    targets = String[]

    for a in ARGS
        if startswith(a, "--threshold=")
            v = tryparse(Float64, split(a, '='; limit = 2)[2])
            v !== nothing && (threshold = v)
        elseif startswith(a, "--top=")
            v = tryparse(Int, split(a, '='; limit = 2)[2])
            v !== nothing && (top_n = v)
        elseif a == "--all"
            show_all = true
        elseif a == "--strict"
            strict = true
        elseif a == "--report-only"
            report_only = true
        elseif startswith(a, "--lcov=")
            p = String(split(a, '='; limit = 2)[2])
            isempty(p) && error("Empty --lcov= path")
            push!(lcov_paths, p)
        elseif a == "--help" || a == "-h"
            println("Usage: julia --startup-file=no --project=. scripts/crap_score.jl [--threshold=20] [--top=30] [--all] [--strict|--report-only] [--lcov=file.info ...] [src/file.jl ...]")
            return
        elseif !startswith(a, "-")
            push!(targets, a)
        else
            error("Unknown option: $a")
        end
    end

    if report_only
        strict = false
    end

    if isempty(targets)
        append!(targets, _discover_src_files(joinpath(ROOT, "src")))
    end

    results = MethodCRAP[]
    if isempty(lcov_paths)
        tmp_dir = mktempdir(; prefix = "strataplots_crap_")
        try
            cov_path = joinpath(tmp_dir, "coverage.lcov.info")
            println("Collecting line coverage (pkgimages=no) via Pkg.test()...")
            rc = collect_coverage_lcov(cov_path)
            rc != 0 && exit(rc)
            lcov = parse_lcov([cov_path])
            append!(results, _collect_crap_results(targets, lcov))
        finally
            rm(tmp_dir; recursive = true, force = true)
        end
    else
        lcov = parse_lcov(lcov_paths)
        append!(results, _collect_crap_results(targets, lcov))
    end

    sort!(results; by = r -> (-r.crap, -r.cc, r.file, r.line))

    limit = show_all ? length(results) : min(top_n, length(results))
    println("\n=== StrataPlots CRAP Score Report (threshold=$(round(threshold; digits=1)), methods=$(length(results))) ===")
    println(
        pad_right("Location", 34), " | ",
        pad_right("Method", 28), " | ",
        pad_left("CC", 4), " | ",
        pad_left("Cov%", 6), " | ",
        pad_left("CRAP", 7), " | Status"
    )
    println(repeat("-", 98))
    for i in 1:limit
        r = results[i]
        loc = "$(r.file):$(r.line)"
        cov_str = "$(round(r.cov * 100.0; digits=1))%"
        crap_str = "$(round(r.crap; digits=1))"
        status = r.crap > threshold ? "HOTSPOT" : "ok"
        println(
            pad_right(loc, 34), " | ",
            pad_right(r.name, 28), " | ",
            pad_left(string(r.cc), 4), " | ",
            pad_left(cov_str, 6), " | ",
            pad_left(crap_str, 7), " | ", status
        )
    end

    max_crap = isempty(results) ? 0.0 : maximum(r.crap for r in results)
    avg_cov = isempty(results) ? 100.0 : sum(r.cov for r in results) / length(results) * 100.0
    violations = filter(r -> r.crap > threshold, results)
    println("\nSummary: methods=$(length(results)), avg_method_cov=$(round(avg_cov; digits=1))%, max_CRAP=$(round(max_crap; digits=1)), hotspots(>$(round(threshold; digits=1)))=$(length(violations))")

    if strict && !isempty(violations)
        println(stderr, "\nERROR: $(length(violations)) method(s) exceeded CRAP threshold $(threshold).")
        exit(1)
    end
    return nothing
end

main()
