#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: ./lonerun.sh [--ranks N] [--valgrind] [--skip-mpi-check]

Runs TinySPH locally on this machine.
Defaults:
  - Auto-detect MPI rank count from CPU cores
  - Regular run (no valgrind)

Options:
  --ranks N    Set total MPI ranks (includes render rank 0)
  --valgrind   Run under valgrind memcheck (slow, debugging only)
  --skip-mpi-check  Skip MPI runtime sanity check
  -h, --help   Show this help
EOF
}

cpu_count() {
    if command -v nproc >/dev/null 2>&1; then
        nproc
        return
    fi
    if command -v sysctl >/dev/null 2>&1; then
        sysctl -n hw.ncpu
        return
    fi
    echo 4
}

select_mpi_tools() {
    local mpi_home="${SPH_MPI_HOME:-}"
    if [[ -n "$mpi_home" && -x "$mpi_home/bin/mpicc" && -x "$mpi_home/bin/mpirun" ]]; then
        echo "$mpi_home/bin/mpicc|$mpi_home/bin/mpirun"
        return
    fi

    if [[ -x "$HOME/.local/mpich-4.2.2-fast/bin/mpicc" && -x "$HOME/.local/mpich-4.2.2-fast/bin/mpirun" ]]; then
        echo "$HOME/.local/mpich-4.2.2-fast/bin/mpicc|$HOME/.local/mpich-4.2.2-fast/bin/mpirun"
        return
    fi

    if [[ -n "${MPICC:-}" && -n "${MPIRUN:-}" ]]; then
        echo "${MPICC}|${MPIRUN}"
        return
    fi

    echo "mpicc|mpirun"
}

RANKS=""
USE_VALGRIND=0
SKIP_MPI_CHECK=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --ranks)
            shift
            RANKS="${1:-}"
            ;;
        --valgrind)
            USE_VALGRIND=1
            ;;
        --skip-mpi-check)
            SKIP_MPI_CHECK=1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
    shift
done

if [[ -z "$RANKS" ]]; then
    RANKS="$(cpu_count)"
fi

if ! [[ "$RANKS" =~ ^[0-9]+$ ]] || [[ "$RANKS" -lt 2 ]]; then
    echo "Rank count must be an integer >= 2 (got: $RANKS)" >&2
    exit 2
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

MPI_TOOLS="$(select_mpi_tools)"
MPICC="${MPI_TOOLS%%|*}"
MPIRUN="${MPI_TOOLS##*|}"
MPI_PREFIX="$(cd "$(dirname "$MPICC")/.." && pwd)"

need_rebuild=0
if [[ ! -x ./bin/sph.out ]]; then
    need_rebuild=1
elif [[ "$MPI_PREFIX" != "/usr" ]] && ! ldd ./bin/sph.out 2>/dev/null | grep -q "$MPI_PREFIX/lib/libmpi"; then
    need_rebuild=1
fi

if [[ "$need_rebuild" -eq 1 ]]; then
    make -C src clean
    make -C src -j"$(cpu_count)" CC="$MPICC"
fi

if [[ "$SKIP_MPI_CHECK" -eq 0 ]]; then
    tmp_src="$(mktemp /tmp/sph_mpi_check.XXXXXX.c)"
    tmp_bin="${tmp_src%.c}"
    trap 'rm -f "$tmp_src" "$tmp_bin"' EXIT
    cat >"$tmp_src" <<'EOF'
#include <mpi.h>
#include <stdio.h>
int main(int argc, char **argv) {
    int rank = -1, size = -1;
    MPI_Init(&argc, &argv);
    MPI_Comm_rank(MPI_COMM_WORLD, &rank);
    MPI_Comm_size(MPI_COMM_WORLD, &size);
    printf("%d %d\n", rank, size);
    MPI_Finalize();
    return 0;
}
EOF
    "$MPICC" "$tmp_src" -o "$tmp_bin"
    mpi_probe="$({ "$MPIRUN" -np "$RANKS" "$tmp_bin"; } 2>/dev/null || true)"
    ok_lines="$(printf '%s\n' "$mpi_probe" | awk -v n="$RANKS" '$2==n {count++} END {print count+0}')"
    if [[ "$ok_lines" -ne "$RANKS" ]]; then
        echo "MPI runtime sanity check failed." >&2
        echo "Using MPICC=$MPICC" >&2
        echo "Using MPIRUN=$MPIRUN" >&2
        echo "Expected $RANKS ranks in MPI_COMM_WORLD, got:" >&2
        printf '%s\n' "$mpi_probe" >&2
        cat >&2 <<EOF
Your MPI runtime is launching processes but not forming a shared MPI world.
Recommended fix on Ubuntu:
  sudo apt update
  sudo apt install --reinstall mpich libmpich12 libmpich-dev
Then re-test with:
  mpirun -np 4 $tmp_bin
EOF
        exit 1
    fi
fi

cmd=("$MPIRUN" -np "$RANKS")
if [[ "$USE_VALGRIND" -eq 1 ]]; then
    cmd+=(valgrind --tool=memcheck --track-origins=yes --leak-check=full)
fi
cmd+=(./bin/sph.out)

echo "Running: ${cmd[*]}"
exec "${cmd[@]}"
