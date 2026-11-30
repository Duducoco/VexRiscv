#!/usr/bin/env bash
set -euo pipefail

tools=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
root=$(dirname -- "$tools")
index=$root/../openc910/smart_run/vcs_coverage/index.py
metrics=line+branch+cond+tgl+fsm
default_build=$tools/install/vcs-coverage/genfull
export PYTHONDONTWRITEBYTECODE=1

usage() {
    printf 'Usage: bash %s build [BUILD_DIR]\n' "$0" >&2
    printf '       bash %s {run|report} [BUILD_DIR] CASE [--asm FILE.S] [--out-dir DIR] [--keep-vdb]\n' "$0" >&2
    printf '       bash %s {run|report} [BUILD_DIR] PROGRAM [--out-dir DIR] [--keep-vdb]\n' "$0" >&2
    printf 'GenFull options: --mmu, report --instance PATH\nBuilt-in cases: smoke, mmu\n' >&2
    exit 2
}

[[ $# -ge 1 ]] || usage
mode=$1; shift
build=${COVERAGE_BUILD_DIR:-$default_build}
case "$mode" in
    build)
        [[ $# -le 1 ]] || usage
        build=${1:-$build}
        ;;
    run|report)
        if [[ $# -ge 2 && $2 != --* ]]; then
            build=$1
            shift
        fi
        ;;
    *) usage ;;
esac
build=$(realpath -m -- "$build")
vdb=$build/coverage.vdb
points=$build/points.xz

if [[ $mode != build ]]; then
    [[ $# -ge 1 ]] || usage
    program=
    test_case=
    case "$1" in
        *.s|*.S|*.elf|*.mem) program=$1 ;;
        *) [[ $1 =~ ^[A-Za-z0-9_]+$ ]] || usage; test_case=$1 ;;
    esac
    shift
    output=
    instance=genfull_compare_tb.dut
    keep_vdb=false
    args=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --asm)
                [[ -n $test_case && -z $program && $# -ge 2 ]] || usage
                case "$2" in *.s|*.S) program=$2 ;; *) usage ;; esac
                shift
                ;;
            --out-dir)
                [[ $# -ge 2 && -n $2 && $2 != --* ]] || usage
                output=$2
                shift
                ;;
            --keep-vdb) keep_vdb=true ;;
            --instance) [[ $mode == report && $# -ge 2 && -n $2 ]] || usage; instance=$2; shift ;;
            --mmu) args=(+mmu) ;;
            *) usage ;;
        esac
        shift
    done
    if [[ -z $program ]]; then
        case "$test_case" in
            smoke) program=$tools/genfull_smoke.s ;;
            mmu) program=$tools/genfull_mmu.s; args=(+mmu) ;;
            *) echo "Unknown built-in case: $test_case. Supply --asm FILE.S." >&2; exit 2 ;;
        esac
    fi
    program_ext=${program##*.}
    program=$(realpath -e -- "$program")
    [[ -f $program && -r $program ]] || usage
    if [[ -n $test_case && -z $output ]]; then
        output=$build/runs/$test_case
    fi
    if [[ -n $output ]]; then
        output_parent=$(realpath -m -- "$(dirname -- "$output")")
        output=$output_parent/$(basename -- "$output")
        if [[ -e $output || -L $output ]]; then
            printf 'Run output already exists: %s\n' "$output" >&2
            exit 1
        fi
    fi
fi

[[ -r $index ]] || { echo "Missing shared VCS index tool: $index" >&2; exit 1; }
mkdir -p -- "$build"
exec 9>"$build/.lock"
flock 9
if [[ ! -f $build/build-ready ]]; then
    [[ $mode != run ]] || { echo "Build required: $build" >&2; exit 2; }
    # A failed build may be inspected and retried in a new directory.
    if [[ -e $vdb || -e $build/simv || -e $points ]]; then
        echo "Incomplete VCS build at $build. Choose a new build directory." >&2
        exit 1
    fi
    rtl=$(realpath -e -- "${COVERAGE_RTL:-$root/VexRiscv.v}")
    init_args=()
    case "${COVERAGE_INITREG:-default}" in
        default) ;;
        zero) init_args=(+vcs+initreg+random) ;;
        *) echo 'COVERAGE_INITREG must be default or zero' >&2; exit 2 ;;
    esac
    (cd -- "$build" && "${COVERAGE_VCS:-vcs}" -full64 -sverilog -top genfull_compare_tb \
        -cm "$metrics" -cm_hier "$tools/genfull_vcs_coverage.hier" -cm_dir "$vdb" \
        "${init_args[@]}" "$rtl" "$tools/genfull_compare_tb.sv" -o simv) > "$build/build.log" 2>&1 || {
        echo "VCS build failed. See $build/build.log" >&2; exit 1;
    }
    python3 "$index" index "$vdb" "$points" --simv "$build/simv"
    sha256sum -- "$rtl" "$tools/genfull_compare_tb.sv" "$tools/genfull_vcs_coverage.hier" > "$build/inputs.sha256"
    printf '%s\n' "${COVERAGE_INITREG:-default}" > "$build/initreg"
    touch "$build/build-ready"
fi
[[ -x $build/simv && -s $points && -d $vdb ]] || { echo "Incomplete VCS build: $build" >&2; exit 1; }
if [[ -n ${COVERAGE_RTL:-} ]] && ! sha256sum --check --status "$build/inputs.sha256"; then
    echo "Build inputs have changed or are missing. Choose a new build directory." >&2
    exit 1
fi
if [[ -n ${COVERAGE_RTL:-} ]]; then
    rtl=$(realpath -e -- "$COVERAGE_RTL")
    if [[ $(head -n 1 "$build/inputs.sha256") != "$(sha256sum -- "$rtl")" ]]; then
        echo "This build was generated from a different RTL path. Choose a new build directory." >&2
        exit 1
    fi
fi
initreg=default
if [[ -f $build/initreg ]]; then initreg=$(<"$build/initreg"); fi
if [[ ${COVERAGE_INITREG:-$initreg} != "$initreg" ]]; then
    echo "Build initialization is fixed to $initreg. Choose a new build directory." >&2
    exit 1
fi
printf 'Build: %s\nPoints: %s\n' "$build" "$points"
[[ $mode != build ]] || exit 0

if [[ -n $output ]]; then
    mkdir -p -- "$output_parent"
    run=$(mktemp -d -- "$output_parent/$(basename -- "$output").pending.XXXXXXXX")
else
    mkdir -p -- "$build/runs"
    run=$(mktemp -d -- "$build/runs/run.XXXXXXXX")
fi
test_name=${test_case:-run_${run##*.}}
test_data=$vdb/snps/coverage/db/testdata/$test_name
finished=false
cleanup() {
    if [[ -d $test_data && ( $keep_vdb == false || $finished == false ) ]]; then
        rm -r -- "$test_data"
    fi
    if [[ $finished == false ]]; then
        printf 'Run artifacts: %s\n' "$run" >&2
    fi
}
[[ ! -e $test_data && ! -L $test_data ]] || { echo "VCS test name already in use: $test_name" >&2; exit 1; }
trap cleanup EXIT
printf 'Test: %s\n' "$test_name"
image=$run/program.mem
case "$program_ext" in
    s|S)
        source_dir=$(dirname -- "$program")
        source_copy=$run/program.$program_ext
        cp -- "$program" "$source_copy"
        "${CROSS_COMPILE:-riscv64-unknown-elf-}gcc" -march=rv32im_zicsr -mabi=ilp32 \
            -iquote "$source_dir" -Xassembler -I -Xassembler "$source_dir" \
            -nostdlib -static -Wl,-Ttext=0x80000000,-e,_start,--build-id=none,--no-relax \
            "$source_copy" -o "$run/program.elf"
        elf=$run/program.elf
        ;;
    elf) elf=$run/program.elf; cp -- "$program" "$elf" ;;
    mem) cp -- "$program" "$image" ;;
esac
if [[ $program_ext != mem ]]; then
    "${CROSS_COMPILE:-riscv64-unknown-elf-}objcopy" -O verilog --verilog-data-width=4 \
        --change-addresses=-0x80000000 "$elf" "$image"
fi
python3 "$tools/genfull_vcs_report.py" check-image "$image"
if [[ $initreg == zero ]]; then args+=(+vcs+initreg+0); fi
(cd -- "$run" && "$build/simv" -cm "$metrics" -cm_dir "$vdb" -cm_name "$test_name" \
    +image=program.mem "${args[@]}") > "$run/run.log" 2>&1 || {
    echo "VCS simulation failed. See $run/run.log" >&2; exit 1;
}
rg -q '^GENFULL PASS at ' "$run/run.log" || { echo "Test failed. See $run/run.log" >&2; exit 1; }
python3 "$index" capture "$points" "$vdb" "$test_name" "$run/hits.bin"
if [[ $mode == report ]]; then
    python3 "$index" query "$points" "$run/hits.bin" --instance "$instance" --include-descendants \
        > "$run/coverage.csv"
    python3 "$tools/genfull_vcs_report.py" subtree "$run/coverage.csv" "$instance" > "$run/subtree-summary.csv"
    python3 "$index" summary "$points" "$run/hits.bin" > "$run/summary.csv"
fi
if [[ -n $output ]]; then
    mv -T --no-clobber -- "$run" "$output"
    if [[ -d $run ]]; then
        printf 'Run output already exists: %s\n' "$output" >&2
        exit 1
    fi
    run=$output
fi
finished=true
cleanup
trap - EXIT
printf 'Run: %s\n' "$run"
if [[ $mode == report ]]; then
    printf 'Coverage: %s\nSubtree summary: %s\n' "$run/coverage.csv" "$run/subtree-summary.csv"
fi
printf 'Bitmap: %s\n' "$run/hits.bin"
