#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JULIA_BIN="${JULIA:-julia}"

cmd="${1:-test}"
if [ $# -gt 0 ]; then
    shift
fi

case "$cmd" in
    test)
        exec "$JULIA_BIN" --startup-file=no --project="$ROOT" -e 'using Pkg; Pkg.test()'
        ;;
    crap)
        exec "$JULIA_BIN" --startup-file=no --project="$ROOT" "$ROOT/scripts/crap_score.jl" --strict --threshold=20 "$@"
        ;;
    bench)
        exec "$JULIA_BIN" --startup-file=no --project="$ROOT" "$ROOT/benchmarks/reference_signal.jl" "$@"
        ;;
    trim)
        if [ -f "$ROOT/scripts/build_trimmed.jl" ]; then
            exec "$JULIA_BIN" --startup-file=no --project="$ROOT" "$ROOT/scripts/build_trimmed.jl" "$@"
        else
            echo "No scripts/build_trimmed.jl yet (arrives in PR 07)." >&2
            exit 1
        fi
        ;;
    package)
        if [ -f "$ROOT/scripts/package_app.jl" ]; then
            exec "$JULIA_BIN" --startup-file=no --project="$ROOT" "$ROOT/scripts/package_app.jl" "$@"
        else
            echo "No scripts/package_app.jl yet (arrives in PR 08)." >&2
            exit 1
        fi
        ;;
    docs)
        if [ -f "$ROOT/docs/make.jl" ]; then
            exec "$JULIA_BIN" --startup-file=no --project="$ROOT/docs" "$ROOT/docs/make.jl" "$@"
        else
            echo "No docs/make.jl yet." >&2
            exit 1
        fi
        ;;
    *)
        echo "Usage: ./run.sh {test|crap|bench|trim|package|docs} [args...]" >&2
        exit 2
        ;;
esac
