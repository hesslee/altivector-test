#!/usr/bin/env bash
# altivector-test 실행기 (Linux: Ubuntu / Rocky Linux, Windows 의 Git Bash)
#   Windows PowerShell 에서는 같은 기능의 avtest.ps1 을 사용한다.
#
# 사용법: ./avtest.sh <명령> [인자]
#
#   doctor                 사전 점검: Docker/Compose 버전, git, 장비 사양 등 준비 사항 확인
#   config                 현재 설정과 각 장비의 Docker 상태 확인
#   pull                   altivector 서버 이미지 내려받기
#   build                  테스트용(벤치) 이미지 빌드
#   up                     컨테이너 기동 (db, repl1 -> 서버 장비 / repl2 -> 서버 또는 대기 서버 장비 / bench -> 클라이언트 장비)
#   test all               전체 테스트 + 종합 결과표
#   test search            지표 1,2  검색 응답 속도 / Recall@10
#   test streaming         지표 3    스트리밍 검색 처리량
#   test repl-sync         지표 4    Failover 후 정합성
#   test repl-lag          지표 5    복제 지연 시간
#   report                 종합 결과표 생성 + 결과를 ./results 로 복사
#   collect                결과(원천자료 포함)를 ./results 로 복사
#   status                 컨테이너 상태
#   logs <db|repl1|repl2|bench>   컨테이너 로그 (repl1: 이중화 마스터 노드, repl2: 대기 노드)
#   shell <db|repl1|repl2|bench>  컨테이너 안으로 들어가기
#   sql <db|repl1|repl2>   isql 접속 (db: 벤치마크 DB, repl1: 마스터, repl2: 대기)
#   down                   컨테이너 종료 (데이터/결과 유지)
#   clean [--all]          컨테이너 + DB 데이터 + 결과 볼륨 삭제 (--all: 내려받은 데이터셋도 삭제)
#   extract-package        서버 이미지에서 Altibase 패키지(tar.gz)를 꺼내 ./dist 에 저장 (수동 설치용)
set -uo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash 가 컨테이너 내부 경로(/results 등)를 Windows 경로로 바꾸지 않게 한다

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT" || exit 1
CONF="config/test.env"

die() { echo "오류: $*" >&2; exit 1; }
say() { echo; echo "==> $*"; }

load_config() {
    [ -f "$CONF" ] || die "$CONF 파일이 없습니다. 먼저 실행하세요:  cp config/test.env.example config/test.env"
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        case "$line" in ''|\#*) continue ;; esac
        case "$line" in *=*) ;; *) continue ;; esac
        key="${line%%=*}"; val="${line#*=}"
        case "$key" in *[!A-Za-z0-9_]*) continue ;; esac
        printf -v "$key" '%s' "$val"
    done < "$CONF"
    : "${SERVER_DOCKER_HOST:=}" "${CLIENT_DOCKER_HOST:=}" "${NETWORK_MODE:=bridge}"
    : "${ALTIVECTOR_IMAGE:=hesslee/altivector:latest}" "${ALTIBASE_PORT:=21121}" "${LOCAL_ROLE:=all}"
    : "${STANDBY_DOCKER_HOST:=}" "${REPL_MASTER_ADDR:=}" "${REPL_STANDBY_ADDR:=}"
    : "${REPL_MASTER_PORT:=21131}" "${REPL_MASTER_REPL_PORT:=31131}" "${REPL_STANDBY_PORT:=21132}" "${REPL_STANDBY_REPL_PORT:=31132}"
    case "$LOCAL_ROLE" in all|server|standby|client) ;; *) die "LOCAL_ROLE 은 all, server, standby, client 중 하나여야 합니다 (현재: $LOCAL_ROLE)" ;; esac
    case "$NETWORK_MODE" in bridge|host) ;; *) die "NETWORK_MODE 는 bridge 또는 host 여야 합니다 (현재: $NETWORK_MODE)" ;; esac
    FILES=(--env-file "$CONF" -f docker/compose.yaml -f "docker/net-$NETWORK_MODE.yaml")
    # 이중화 노드를 서버 2대에 나눠 띄우는가 (REPL_STANDBY_ADDR 가 있으면 2대)
    if two_servers; then
        [ -n "$REPL_MASTER_ADDR" ] || die "REPL_STANDBY_ADDR 를 설정했으면 REPL_MASTER_ADDR (마스터 서버의 IP)도 설정해야 합니다."
        FILES+=(-f "docker/repl-two-$NETWORK_MODE.yaml")
    else
        [ "$LOCAL_ROLE" != "standby" ] || die "LOCAL_ROLE=standby 는 이중화 노드를 서버 2대에 나눌 때만 씁니다. REPL_MASTER_ADDR, REPL_STANDBY_ADDR 를 설정하세요."
        STANDBY_DOCKER_HOST="$SERVER_DOCKER_HOST"
    fi
}
two_servers() { [ -n "${REPL_STANDBY_ADDR:-}" ]; }

# 서버 장비 / 클라이언트 장비의 Docker 를 대상으로 docker 실행
dsrv() { if [ -n "$SERVER_DOCKER_HOST" ]; then DOCKER_HOST="$SERVER_DOCKER_HOST" docker "$@"; else docker "$@"; fi; }
dcli() { if [ -n "$CLIENT_DOCKER_HOST" ]; then DOCKER_HOST="$CLIENT_DOCKER_HOST" docker "$@"; else docker "$@"; fi; }
# 대기 서버 장비(이중화 대기 노드 avt-repl2 를 띄우는 곳). 서버가 1대면 서버 장비와 같다.
dstb() { if [ -n "$STANDBY_DOCKER_HOST" ]; then DOCKER_HOST="$STANDBY_DOCKER_HOST" docker "$@"; else docker "$@"; fi; }
csrv() { dsrv compose "${FILES[@]}" "$@"; }
ccli() { dcli compose "${FILES[@]}" "$@"; }
cstb() { dstb compose "${FILES[@]}" "$@"; }
same_host() { [ "$SERVER_DOCKER_HOST" = "$CLIENT_DOCKER_HOST" ]; }
# LOCAL_ROLE: 이 장비에서 서버 쪽/대기 서버 쪽/클라이언트 쪽 컨테이너를 다루는가
has_server() { [ "$LOCAL_ROLE" = "all" ] || [ "$LOCAL_ROLE" = "server" ]; }
has_client() { [ "$LOCAL_ROLE" = "all" ] || [ "$LOCAL_ROLE" = "client" ]; }
has_standby() { if two_servers; then [ "$LOCAL_ROLE" = "all" ] || [ "$LOCAL_ROLE" = "standby" ]; else has_server; fi; }
# 대기 노드가 서버 장비와 다른 Docker 에 있는가
standby_elsewhere() { two_servers && { ! has_server || [ "$STANDBY_DOCKER_HOST" != "$SERVER_DOCKER_HOST" ]; }; }
need_server() { has_server || die "LOCAL_ROLE=$LOCAL_ROLE 입니다. 이 작업($1)은 서버 장비에서 실행하세요."; }
need_client() { has_client || die "LOCAL_ROLE=$LOCAL_ROLE 입니다. 이 작업($1)은 클라이언트 장비에서 실행하세요."; }
exists_srv() { dsrv container inspect "$1" >/dev/null 2>&1; }
exists_cli() { dcli container inspect "$1" >/dev/null 2>&1; }

cmd_config() {
    say "설정 ($CONF)"
    echo "  서버 장비 Docker       : ${SERVER_DOCKER_HOST:-(이 장비)}"
    echo "  클라이언트 장비 Docker : ${CLIENT_DOCKER_HOST:-(이 장비)}"
    if two_servers; then
        echo "  이중화 노드 배치       : 서버 2대 (마스터 $REPL_MASTER_ADDR:$REPL_MASTER_PORT, 대기 $REPL_STANDBY_ADDR:$REPL_STANDBY_PORT)"
        echo "  대기 서버 장비 Docker  : ${STANDBY_DOCKER_HOST:-(이 장비)}"
    else
        echo "  이중화 노드 배치       : 서버 1대 (서버 장비에 컨테이너 2개: avt-repl1, avt-repl2)"
    fi
    echo "  DB 접속 주소           : ${ALTIBASE_HOST:-}:${ALTIBASE_PORT}"
    echo "  네트워크 방식          : $NETWORK_MODE"
    echo "  서버 이미지            : $ALTIVECTOR_IMAGE"
    echo "  VectorDBBench          : ${VDBBENCH_REPO:-} (${VDBBENCH_REF:-})"
    echo "  반복 횟수              : ${REPEAT:-10}"
    echo "  이 장비의 역할         : $LOCAL_ROLE"
    if has_server; then
        say "서버 장비 Docker 확인"
        dsrv version --format '  Docker {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})' || die "서버 장비의 Docker 에 접속할 수 없습니다"
        dsrv info --format '  CPU {{.NCPU}} 코어, 메모리 {{.MemTotal}} bytes'
    fi
    if has_standby && standby_elsewhere; then
        say "대기 서버 장비 Docker 확인"
        dstb version --format '  Docker {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})' || die "대기 서버 장비의 Docker 에 접속할 수 없습니다"
        dstb info --format '  CPU {{.NCPU}} 코어, 메모리 {{.MemTotal}} bytes'
    fi
    if has_client; then
        say "클라이언트 장비 Docker 확인"
        dcli version --format '  Docker {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})' || die "클라이언트 장비의 Docker 에 접속할 수 없습니다"
        dcli info --format '  CPU {{.NCPU}} 코어, 메모리 {{.MemTotal}} bytes'
    fi
}

cmd_pull() {
    if has_server; then
        say "서버 이미지 내려받기 (서버 장비): $ALTIVECTOR_IMAGE"
        dsrv pull "$ALTIVECTOR_IMAGE" || die "이미지를 내려받지 못했습니다"
    fi
    if has_standby && standby_elsewhere; then
        say "서버 이미지 내려받기 (대기 서버 장비): $ALTIVECTOR_IMAGE"
        dstb pull "$ALTIVECTOR_IMAGE" || die "이미지를 내려받지 못했습니다"
    fi
    if has_client && { ! same_host || ! has_server; }; then
        say "서버 이미지 내려받기 (클라이언트 장비): $ALTIVECTOR_IMAGE"
        dcli pull "$ALTIVECTOR_IMAGE" || die "이미지를 내려받지 못했습니다"
    fi
}

cmd_build() {
    if has_server; then
        say "벤치 이미지 빌드 (서버 장비)"
        csrv build repl1 || die "빌드 실패"
    fi
    if has_standby && standby_elsewhere; then
        say "벤치 이미지 빌드 (대기 서버 장비)"
        cstb build repl2 || die "빌드 실패"
    fi
    if has_client && { ! same_host || ! has_server; }; then
        say "벤치 이미지 빌드 (클라이언트 장비)"
        ccli build bench || die "빌드 실패"
    fi
}

up_db() {
    if ! has_server; then
        echo "(LOCAL_ROLE=client: DB 컨테이너는 서버 장비에서 이미 기동되어 있어야 합니다)"
        return 0
    fi
    say "DB 컨테이너 기동 (서버 장비, 준비될 때까지 대기)"
    csrv up -d --wait db || die "avt-db 기동 실패  (./avtest.sh logs db 로 확인)"
}
# 대기 노드를 다른 장비로 옮긴 뒤(REPL_STANDBY_ADDR 를 새로 적은 뒤) 서버 장비에 남은 예전 avt-repl2 를 지운다
remove_stale_repl2() {
    if has_server && standby_elsewhere; then dsrv rm -f avt-repl2 >/dev/null 2>&1; fi
    true
}

up_standby() {
    if ! has_standby; then
        echo "(LOCAL_ROLE=$LOCAL_ROLE: 대기 노드 컨테이너(avt-repl2)는 대기 서버 장비에서 이미 기동되어 있어야 합니다)"
        return 0
    fi
    remove_stale_repl2
    if standby_elsewhere; then say "이중화 대기 노드 기동 (대기 서버 장비, 준비될 때까지 대기)"
    else say "이중화 대기 노드 기동 (서버 장비, 준비될 때까지 대기)"; fi
    cstb up -d --wait repl2 || die "avt-repl2 기동 실패  (./avtest.sh logs repl2 로 확인)"
}
up_repl() {
    need_server "이중화 테스트"
    up_standby
    say "이중화 마스터 노드 기동 (서버 장비, 준비될 때까지 대기)"
    csrv up -d --wait repl1 || die "avt-repl1 기동 실패  (./avtest.sh logs repl1 로 확인)"
}
up_bench() {
    need_client "검색/스트리밍 테스트, 결과표 생성"
    say "벤치 컨테이너 기동 (클라이언트 장비)"
    ccli up -d bench || die "avt-bench 기동 실패"
}

cmd_up() {
    if has_server; then up_db; up_repl; elif has_standby; then up_standby; fi
    if has_client; then up_bench; fi
    cmd_status
}

run_test() {
    case "$1" in
        search|streaming)
            up_db; up_bench
            say "DB 접속 확인"
            dcli exec avt-bench avt check 120 || die "클라이언트 컨테이너에서 DB($ALTIBASE_HOST:$ALTIBASE_PORT)에 접속할 수 없습니다"
            dcli exec avt-bench avt run "$1"
            ;;
        repl-lag|repl-sync)
            up_repl
            dsrv exec avt-repl1 avt run "$1"
            ;;
        *) die "알 수 없는 테스트: $1  (all|search|streaming|repl-sync|repl-lag)" ;;
    esac
}

cmd_test() {
    local what="${1:-}"
    [ -n "$what" ] || die "테스트 이름이 필요합니다: all|search|streaming|repl-sync|repl-lag"
    if [ "$what" = "all" ]; then
        [ "$LOCAL_ROLE" = "all" ] || die "test all 은 LOCAL_ROLE=all 일 때만 쓸 수 있습니다. 장비별로 개별 테스트를 실행하세요."
        local failed=""
        for t in search streaming repl-lag repl-sync; do
            run_test "$t" || failed="$failed $t"
        done
        cmd_report
        if [ -n "$failed" ]; then
            echo; echo "완료되지 않았거나 실패한 테스트:$failed"
            return 1
        fi
        return 0
    fi
    run_test "$what"
    local rc=$?
    echo; echo "종합 결과표를 갱신하려면:  ./avtest.sh report"
    return $rc
}

# 서버 장비의 결과 -> 이 장비의 ./results
pull_server_results() {
    has_server || return 0
    exists_srv avt-repl1 || return 0
    mkdir -p results
    dsrv cp avt-repl1:/results/. results/ >/dev/null 2>&1 || true
}
pull_client_results() {
    has_client || return 0
    exists_cli avt-bench || return 0
    mkdir -p results
    dcli cp avt-bench:/results/. results/ >/dev/null 2>&1 || true
}

cmd_collect() {
    say "결과를 ./results 로 복사"
    pull_server_results
    pull_client_results
    echo "  $ROOT/results"
}

cmd_report() {
    up_bench
    if ! same_host || ! has_server; then
        say "이중화 테스트 결과(./results/repl_*)를 벤치 컨테이너로 전달"
        pull_server_results
        for d in repl_lag repl_sync env; do
            [ -d "results/$d" ] && dcli cp "results/$d" avt-bench:/results/ >/dev/null
        done
    fi
    say "종합 결과표 생성"
    dcli exec avt-bench avt report || die "결과표 생성 실패"
    cmd_collect
    echo
    echo "종합 결과표: $ROOT/results/REPORT.md  (웹 브라우저용: results/REPORT.html)"
}

cmd_status() {
    if has_server; then
        say "서버 장비"
        if standby_elsewhere || ! has_standby; then csrv ps -a db repl1; else csrv ps -a db repl1 repl2; fi
    fi
    if has_standby && standby_elsewhere; then say "대기 서버 장비"; cstb ps -a repl2; fi
    if has_client; then say "클라이언트 장비"; ccli ps -a bench; fi
}

cmd_logs() {
    case "${1:-}" in
        db|repl1) csrv logs --tail 200 "$1" ;;
        repl2)    cstb logs --tail 200 repl2 ;;
        bench)    ccli logs --tail 200 bench ;;
        *) die "logs <db|repl1|repl2|bench>" ;;
    esac
}

# 터미널에서 실행하면 -it, 입력을 파이프로 넘기면(예: echo "select ..." | ./avtest.sh sql db) -i
tty_opt() { if [ -t 0 ]; then echo "-it"; else echo "-i"; fi; }

cmd_shell() {
    case "${1:-}" in
        db)    dsrv exec $(tty_opt) avt-db bash ;;
        repl1) dsrv exec $(tty_opt) avt-repl1 bash ;;
        repl2) dstb exec $(tty_opt) avt-repl2 bash ;;
        bench) dcli exec $(tty_opt) avt-bench bash ;;
        *) die "shell <db|repl1|repl2|bench>" ;;
    esac
}

cmd_sql() {
    case "${1:-}" in
        db)    dsrv exec $(tty_opt) avt-db isql -s 127.0.0.1 -port "$ALTIBASE_PORT" -u sys -p MANAGER ;;
        repl1) dsrv exec $(tty_opt) avt-repl1 isql -s 127.0.0.1 -port "$REPL_MASTER_PORT" -u sys -p MANAGER ;;
        repl2) dstb exec $(tty_opt) avt-repl2 isql -s 127.0.0.1 -port "$REPL_STANDBY_PORT" -u sys -p MANAGER ;;
        *) die "sql <db|repl1|repl2>" ;;
    esac
}

cmd_down() {
    say "컨테이너 종료 (데이터와 결과는 유지)"
    if has_client; then ccli stop bench 2>/dev/null; ccli rm -f bench 2>/dev/null; fi
    if has_server; then csrv stop db repl1 2>/dev/null; csrv rm -f db repl1 2>/dev/null; fi
    if has_standby; then cstb stop repl2 2>/dev/null; cstb rm -f repl2 2>/dev/null; fi
    # 이전 버전의 이중화 컨테이너(avt-repl)가 남아 있으면 함께 지운다
    if has_server; then dsrv rm -f avt-repl >/dev/null 2>&1; fi
    remove_stale_repl2
    true
}

cmd_clean() {
    cmd_down
    say "볼륨 삭제"
    local vols="avtest_avt_db_data avtest_avt_db_logs avtest_avt_results"
    [ "${1:-}" = "--all" ] && vols="$vols avtest_avt_dataset"
    for v in $vols; do
        if has_server; then dsrv volume rm "$v" 2>/dev/null && echo "  (서버) $v 삭제"; fi
        if has_client; then dcli volume rm "$v" 2>/dev/null && echo "  (클라이언트) $v 삭제"; fi
    done
    echo "이 장비의 ./results 폴더는 지우지 않았습니다."
}

cmd_extract() {
    local out="dist/altivector-linux-x86_64.tar.gz"
    mkdir -p dist
    say "서버 이미지에서 Altibase 패키지 추출: $ALTIVECTOR_IMAGE"
    dcli rm -f avt-extract >/dev/null 2>&1
    dcli run --name avt-extract --entrypoint bash "$ALTIVECTOR_IMAGE" -c '
        set -e
        mkdir -p /tmp/pkg/altivector
        cp -a /altibase/altibase_home /tmp/pkg/altivector/altibase_home
        # OpenSSL 1.0.2 라이브러리는 개발용 이미지(altivector:dev)에만 있다. 있을 때만 함께 담는다.
        if [ -d /opt/deps/openssl-1.0.2l-install/lib ]; then
            mkdir -p /tmp/pkg/altivector/openssl-1.0.2l
            cp -a /opt/deps/openssl-1.0.2l-install/lib /tmp/pkg/altivector/openssl-1.0.2l/lib
        fi
        cd /tmp/pkg/altivector/altibase_home
        rm -rf dbs/* logs/* trc/* arch_logs/* conf/altibase.properties
        cd /tmp/pkg
        tar czf /tmp/altivector-linux-x86_64.tar.gz altivector
        ls -l /tmp/altivector-linux-x86_64.tar.gz' || die "추출 실패"
    dcli cp avt-extract:/tmp/altivector-linux-x86_64.tar.gz "$out" || die "복사 실패"
    dcli rm -f avt-extract >/dev/null
    echo "패키지: $ROOT/$out"
}

# ---------------------------------------------------------------------------
# 사전 점검 (doctor)
# ---------------------------------------------------------------------------
MIN_ENGINE="24.0"     # Docker Engine 최소 버전
MIN_COMPOSE="2.20"    # Docker Compose 플러그인 최소 버전
PROBE_IMAGE="busybox:stable"   # 디스크/인터넷 점검에 쓰는 작은 이미지 (약 2 MB)
DOC_FAIL=0; DOC_WARN=0
d_ok()   { echo "  [정상] $*"; }
d_note() { echo "  [참고] $*"; }
d_warn() { echo "  [주의] $*"; DOC_WARN=$((DOC_WARN + 1)); }
d_bad()  { echo "  [실패] $*"; DOC_FAIL=$((DOC_FAIL + 1)); }

# ver_ge A B : 버전 A 가 B 이상인가 (앞의 "숫자.숫자" 만 비교)
ver_ge() {
    local a b
    a="$(printf '%s' "$1" | sed -n 's/^[^0-9]*\([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p')"
    b="$(printf '%s' "$2" | sed -n 's/^[^0-9]*\([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p')"
    [ -n "$a" ] && [ -n "$b" ] || return 1
    # shellcheck disable=SC2086
    set -- $a $b
    [ "$1" -gt "$3" ] || { [ "$1" -eq "$3" ] && [ "$2" -ge "$4" ]; }
}

# doctor_engine <이름> <dsrv|dcli> <주소> : 컨테이너를 띄울 장비의 Docker 엔진 점검
doctor_engine() {
    local name="$1" d="$2" where="${3:-(이 장비)}" v os arch ncpu mem gb
    say "$name 의 Docker 엔진: $where"
    v="$($d version --format '{{.Server.Version}}' 2>/dev/null)"
    if [ -z "$v" ]; then
        d_bad "Docker 엔진에 접속할 수 없습니다. Docker 가 실행 중인지 확인하세요."
        echo "         (Linux) sudo systemctl start docker / docker 그룹에 속해 있는지: id -nG"
        echo "         (Windows) Docker Desktop 을 실행해 두었는지"
        echo "         (원격) ssh 로 비밀번호 없이 접속되는지: ssh 계정@주소 docker version"
        return
    fi
    if ver_ge "$v" "$MIN_ENGINE"; then d_ok "Docker Engine $v (필요: $MIN_ENGINE 이상)"
    else d_bad "Docker Engine $v — $MIN_ENGINE 이상이 필요합니다. Docker 를 업그레이드하세요."; fi
    read -r os arch ncpu mem <<<"$($d info --format '{{.OSType}} {{.Architecture}} {{.NCPU}} {{.MemTotal}}' 2>/dev/null)"
    if [ "$os" = "linux" ]; then d_ok "컨테이너 종류: Linux"
    else d_bad "컨테이너 종류: ${os:-알 수 없음} — Linux 컨테이너가 필요합니다 (Docker Desktop: 'Switch to Linux containers')."; fi
    case "$arch" in
        x86_64|amd64) d_ok "CPU 아키텍처: $arch" ;;
        *) d_bad "CPU 아키텍처: ${arch:-알 수 없음} — x86_64(amd64) 장비가 필요합니다 (서버 이미지가 linux/amd64 전용)." ;;
    esac
    case "$ncpu" in ''|*[!0-9]*) ncpu=0 ;; esac
    case "$mem" in ''|*[!0-9]*) mem=0 ;; esac
    gb=$((mem / 1073741824))
    if [ "$ncpu" -ge 16 ]; then d_ok "CPU $ncpu 코어"
    else d_note "CPU $ncpu 코어 — 공식 측정 조건은 16 코어입니다."; fi
    if [ "$gb" -ge 60 ]; then d_ok "Docker 가 쓸 수 있는 메모리 약 ${gb} GB"
    elif [ "$gb" -ge 14 ]; then d_note "Docker 가 쓸 수 있는 메모리 약 ${gb} GB — 소규모 동작 확인만 가능합니다 (공식 측정 조건: 64 GB)."
    else d_warn "Docker 가 쓸 수 있는 메모리 약 ${gb} GB — 16 GB 이상을 권장합니다 (Windows 는 .wslconfig 로 조정)."; fi
    [ "$os" = "linux" ] || return 0

    # 디스크 여유 공간 / 인터넷 접속: 그 장비의 Docker 에서 작은 컨테이너를 실행해 확인한다.
    local out line free desktop host purpose
    desktop="$($d info --format '{{.OperatingSystem}}' 2>/dev/null)"
    out="$($d run --rm "$PROBE_IMAGE" sh -c 'set -- $(df -kP / | tail -1); echo DF $4; m=; for x in avx2 fma; do grep -qw $x /proc/cpuinfo || m=$m.$x; done; echo CPUFLAGS ${m:-ok}; for h in registry-1.docker.io ghcr.io github.com pypi.org files.pythonhosted.org assets.zilliz.com; do if nc -w 5 $h 443 </dev/null >/dev/null 2>&1; then echo OK $h; else echo FAIL $h; fi; done' 2>/dev/null)"
    if [ -z "$out" ]; then
        d_bad "점검용 이미지($PROBE_IMAGE)를 실행하지 못했습니다 — 이 장비에서 Docker Hub 에 접속할 수 없는 것으로 보입니다."
        echo "         직접 확인: docker run --rm $PROBE_IMAGE true      (프록시 환경이면 Docker 의 프록시 설정 필요)"
        return
    fi
    d_ok "Docker Hub 에서 이미지 받기/컨테이너 실행 가능 ($PROBE_IMAGE)"
    # altivector 서버는 AVX2, FMA 명령을 지원하는 CPU 에서만 시작한다.
    line="$(printf '%s\n' "$out" | sed -n 's/^CPUFLAGS //p' | head -1)"
    case "$line" in
        ok) d_ok "CPU 명령어: AVX2, FMA 지원" ;;
        '') ;;
        *)  d_bad "CPU 가 지원하지 않는 명령어:${line//./ } — altivector 서버는 AVX2 와 FMA 를 지원하는 x86_64 CPU 에서만 시작합니다." ;;
    esac
    free="$(printf '%s\n' "$out" | sed -n 's/^DF \([0-9][0-9]*\).*/\1/p' | head -1)"
    case "$free" in ''|*[!0-9]*) free=0 ;; esac
    free=$((free / 1048576))
    local what="Docker 데이터 디스크 여유 공간"
    case "$desktop" in *"Docker Desktop"*) what="Docker 데이터 디스크(Docker Desktop 가상 디스크) 여유 공간" ;; esac
    if [ "$free" -ge 60 ]; then d_ok "$what 약 ${free} GB (필요: 60 GB 이상)"
    elif [ "$free" -ge 20 ]; then d_note "$what 약 ${free} GB — 소규모 동작 확인만 가능합니다 (공식 측정: 60 GB 이상)."
    else d_warn "$what 약 ${free} GB — 부족합니다 (소규모 20 GB, 공식 측정 60 GB 이상 필요)."; fi
    # Docker Desktop(Windows)은 가상 디스크가 실제 드라이브보다 크게 보이므로 실제 드라이브도 확인한다.
    if [ -z "$3" ] && [ -n "${LOCALAPPDATA:-}" ]; then
        case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
            free="$(df -kP "$LOCALAPPDATA" 2>/dev/null | tail -1 | awk '{print $4}')"
            case "$free" in ''|*[!0-9]*) free=0 ;; esac
            free=$((free / 1048576))
            what="Docker Desktop 데이터가 저장되는 Windows 드라이브 여유 공간"
            if [ "$free" -ge 60 ]; then d_ok "$what 약 ${free} GB (필요: 60 GB 이상)"
            elif [ "$free" -ge 20 ]; then d_note "$what 약 ${free} GB — 소규모 동작 확인만 가능합니다 (공식 측정: 60 GB 이상)."
            else d_warn "$what 약 ${free} GB — 부족합니다 (소규모 20 GB, 공식 측정 60 GB 이상 필요)."; fi ;;
        esac
    fi
    while read -r line; do
        host="${line#* }"
        case "$host" in
            registry-1.docker.io) purpose="Docker Hub: 서버 이미지" ;;
            ghcr.io)              purpose="GitHub 컨테이너 저장소: 빌드 도구(uv)" ;;
            github.com)           purpose="GitHub: VectorDBBench, Python" ;;
            pypi.org|files.pythonhosted.org) purpose="PyPI: Python 패키지" ;;
            assets.zilliz.com)    purpose="데이터셋" ;;
            *) purpose="" ;;
        esac
        case "$line" in
            "OK "*)   d_ok "인터넷 접속: $host:443 ($purpose)" ;;
            "FAIL "*) d_bad "인터넷 접속 불가: $host:443 ($purpose) — 방화벽/프록시/DNS 를 확인하세요." ;;
        esac
    done <<<"$out"
}

cmd_doctor() {
    local v need_ssh=0
    say "이 장비 (명령을 입력하는 곳)"
    case "$(uname -s)" in
        Linux)
            if [ -r /etc/os-release ]; then d_ok "운영체제: $(. /etc/os-release; echo "${PRETTY_NAME:-Linux}")"; else d_ok "운영체제: Linux"; fi ;;
        *) d_ok "운영체제: $(uname -s)" ;;
    esac
    if command -v git >/dev/null 2>&1; then d_ok "git: $(git --version | sed 's/^git version //')"
    else d_warn "git 이 없습니다 (저장소를 새로 받거나 갱신할 때 필요)."; fi
    v="$(docker version --format '{{.Client.Version}}' 2>/dev/null)"
    if [ -n "$v" ]; then d_ok "docker 명령: $v"; else d_bad "docker 명령이 동작하지 않습니다."; fi
    v="$(docker compose version --short 2>/dev/null)"
    if [ -z "$v" ]; then
        d_bad "Docker Compose 플러그인이 없습니다 ('docker compose version' 실패). docker-compose-plugin 을 설치하세요."
    elif ver_ge "$v" "$MIN_COMPOSE"; then d_ok "Docker Compose $v (필요: $MIN_COMPOSE 이상)"
    else d_bad "Docker Compose $v — $MIN_COMPOSE 이상이 필요합니다."; fi
    if docker buildx version >/dev/null 2>&1; then d_ok "docker buildx: $(docker buildx version | awk '{print $2}')"
    else d_warn "docker buildx 플러그인이 없습니다 (이미지 빌드에 필요할 수 있음). docker-buildx-plugin 을 설치하세요."; fi
    case "$SERVER_DOCKER_HOST$CLIENT_DOCKER_HOST$STANDBY_DOCKER_HOST" in *ssh://*) need_ssh=1 ;; esac
    if [ "$need_ssh" = 1 ]; then
        if command -v ssh >/dev/null 2>&1; then d_ok "ssh 클라이언트 있음 (원격 장비 조작용)"
        else d_bad "ssh 클라이언트가 없습니다 (SERVER_DOCKER_HOST / CLIENT_DOCKER_HOST 가 ssh:// 인 경우 필요)."; fi
    fi
    if [ -f "$CONF" ]; then d_ok "설정 파일: $CONF (역할 LOCAL_ROLE=$LOCAL_ROLE, 네트워크 $NETWORK_MODE)"
    else d_warn "$CONF 파일이 아직 없습니다. 기본값으로 이 장비만 점검합니다:  cp config/test.env.example config/test.env"; fi

    if has_server; then doctor_engine "서버 장비" dsrv "$SERVER_DOCKER_HOST"; fi
    if has_standby && standby_elsewhere; then doctor_engine "대기 서버 장비" dstb "$STANDBY_DOCKER_HOST"; fi
    if has_client && { ! same_host || ! has_server; }; then doctor_engine "클라이언트 장비" dcli "$CLIENT_DOCKER_HOST"; fi

    echo
    if [ "$DOC_FAIL" -gt 0 ]; then
        echo "점검 결과: 실패 $DOC_FAIL 건, 주의 $DOC_WARN 건 — [실패] 항목을 해결한 뒤 다시 실행하세요."
        echo "  Ubuntu 에 Docker 설치:       ./tools/install_docker_ubuntu.sh"
        echo "  Rocky Linux 에 Docker 설치:  ./tools/install_docker_rocky.sh"
        echo "  자세한 내용:            docs/TEST_GUIDE_DOCKER.md 2장"
        return 1
    fi
    echo "점검 결과: 실패 없음 (주의 $DOC_WARN 건) — 테스트를 진행할 수 있습니다."
}

usage() { sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

cmd="${1:-help}"
[ $# -gt 0 ] && shift
case "$cmd" in
    help|-h|--help) usage; exit 0 ;;
esac
command -v docker >/dev/null 2>&1 || die "docker 명령을 찾을 수 없습니다. Docker 를 먼저 설치하세요.
      Ubuntu:       ./tools/install_docker_ubuntu.sh
      Rocky Linux:  ./tools/install_docker_rocky.sh      (자세한 내용: docs/TEST_GUIDE_DOCKER.md 2장)"
if [ "$cmd" = "doctor" ]; then
    if [ -f "$CONF" ]; then load_config
    else SERVER_DOCKER_HOST=""; CLIENT_DOCKER_HOST=""; STANDBY_DOCKER_HOST=""; REPL_STANDBY_ADDR=""; NETWORK_MODE="bridge"; LOCAL_ROLE="all"; fi
    cmd_doctor; exit $?
fi
docker compose version >/dev/null 2>&1 || die "Docker Compose 플러그인이 없습니다 ('docker compose version' 실패).
      준비 사항 점검:  ./avtest.sh doctor"
load_config
case "$cmd" in
    config)          cmd_config ;;
    pull)            cmd_pull ;;
    build)           cmd_build ;;
    up)              cmd_up ;;
    test)            cmd_test "$@" ;;
    report)          cmd_report ;;
    collect)         cmd_collect ;;
    status)          cmd_status ;;
    logs)            cmd_logs "$@" ;;
    shell)           cmd_shell "$@" ;;
    sql)             cmd_sql "$@" ;;
    down)            cmd_down ;;
    clean)           cmd_clean "$@" ;;
    extract-package) cmd_extract ;;
    *) usage; exit 2 ;;
esac
