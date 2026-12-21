#!/bin/bash
# 장비 사양과 소프트웨어 버전을 results/env/<역할>_sysinfo.txt 에 기록한다.
#   sysinfo.sh        기록만
#   sysinfo.sh show   기록 후 화면에도 출력
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESULTS="${AVT_RESULTS:-$HERE/../results}"
ROLE="${AVT_ROLE:-host}"
mkdir -p "$RESULTS/env"
OUT="$RESULTS/env/${ROLE}_sysinfo.txt"
VDB="${VDBBENCH_DIR:-$HERE/../work/VectorDBBench}"
{
    echo "role            : $ROLE"
    echo "time            : $(date -Is)"
    echo "hostname        : $(hostname)"
    echo "kernel          : $(uname -srm)"
    echo "os              : $(. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME")"
    echo "cpu model       : $(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ //')"
    echo "cpu cores       : $(nproc 2>/dev/null)"
    echo "memory total    : $(awk '/MemTotal/ {printf "%.1f GB", $2/1024/1024}' /proc/meminfo 2>/dev/null)"
    echo "disk (results)  : $(df -h "$RESULTS" 2>/dev/null | awk 'NR==2 {print $2" total, "$4" free, "$1}')"
    echo "python          : $("${AVT_PYTHON:-python}" --version 2>&1)"
    if [ -f "$VDB/.avtest_commit" ]; then
        echo "VectorDBBench   : $(cat "$VDB/.avtest_commit")"
    elif [ -d "$VDB/.git" ]; then
        echo "VectorDBBench   : $(git -C "$VDB" rev-parse HEAD 2>/dev/null)"
    fi
    echo "VectorDBBench url: ${VDBBENCH_REPO:-}  (ref ${VDBBENCH_REF:-})"
    echo "altivector image: ${ALTIVECTOR_IMAGE:-}"
    AH="${ALTIBASE_HOME:-}"
    if [ -n "$AH" ] && [ -x "$AH/bin/altibase" ]; then
        echo "altibase        : $("$AH/bin/altibase" -v 2>&1 | head -n 1)"
    fi
    echo
    echo "---- lscpu ----"
    lscpu 2>/dev/null || true
    echo
    echo "---- free -h ----"
    free -h 2>/dev/null || true
    echo
    echo "---- 테스트 설정 (환경변수) ----"
    env | grep -E '^(ALTIBASE_HOST|ALTIBASE_PORT|NETWORK_MODE|ALTIVECTOR_IMAGE|VDBBENCH_|DB_|REPL_|REPEAT|K|HNSW_|LOAD_CONCURRENCY|SEARCH_|STREAM_|TARGET_)' | sort
} > "$OUT" 2>&1
[ "${1:-}" = "show" ] && cat "$OUT"
exit 0
