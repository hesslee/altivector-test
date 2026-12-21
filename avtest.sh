#!/usr/bin/env bash
# altivector-test 실행기 (Linux / Ubuntu, Windows 의 Git Bash)
#   Windows PowerShell 에서는 같은 기능의 avtest.ps1 을 사용한다.
#
# 사용법: ./avtest.sh <명령> [인자]
#
#   config                 현재 설정과 각 장비의 Docker 상태 확인
#   pull                   altivector 서버 이미지 내려받기
#   build                  테스트용(벤치) 이미지 빌드
#   up                     컨테이너 기동 (db, repl -> 서버 장비 / bench -> 클라이언트 장비)
#   test all               전체 테스트 + 종합 결과표
#   test search            지표 1,2  검색 응답 속도 / Recall@10
#   test streaming         지표 3    스트리밍 검색 처리량
#   test repl-sync         지표 4    Failover 후 정합성
#   test repl-lag          지표 5    복제 지연 시간
#   report                 종합 결과표 생성 + 결과를 ./results 로 복사
#   collect                결과(원천자료 포함)를 ./results 로 복사
#   status                 컨테이너 상태
#   logs <db|repl|bench>   컨테이너 로그
#   shell <db|repl|bench>  컨테이너 안으로 들어가기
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
    case "$LOCAL_ROLE" in all|server|client) ;; *) die "LOCAL_ROLE 은 all, server, client 중 하나여야 합니다 (현재: $LOCAL_ROLE)" ;; esac
    case "$NETWORK_MODE" in bridge|host) ;; *) die "NETWORK_MODE 는 bridge 또는 host 여야 합니다 (현재: $NETWORK_MODE)" ;; esac
    FILES=(--env-file "$CONF" -f docker/compose.yaml -f "docker/net-$NETWORK_MODE.yaml")
}

# 서버 장비 / 클라이언트 장비의 Docker 를 대상으로 docker 실행
dsrv() { if [ -n "$SERVER_DOCKER_HOST" ]; then DOCKER_HOST="$SERVER_DOCKER_HOST" docker "$@"; else docker "$@"; fi; }
dcli() { if [ -n "$CLIENT_DOCKER_HOST" ]; then DOCKER_HOST="$CLIENT_DOCKER_HOST" docker "$@"; else docker "$@"; fi; }
csrv() { dsrv compose "${FILES[@]}" "$@"; }
ccli() { dcli compose "${FILES[@]}" "$@"; }
same_host() { [ "$SERVER_DOCKER_HOST" = "$CLIENT_DOCKER_HOST" ]; }
# LOCAL_ROLE: 이 장비에서 서버 쪽/클라이언트 쪽 컨테이너를 다루는가
has_server() { [ "$LOCAL_ROLE" != "client" ]; }
has_client() { [ "$LOCAL_ROLE" != "server" ]; }
need_server() { has_server || die "LOCAL_ROLE=client 입니다. 이 작업($1)은 서버 장비에서 실행하세요."; }
need_client() { has_client || die "LOCAL_ROLE=server 입니다. 이 작업($1)은 클라이언트 장비에서 실행하세요."; }
exists_srv() { dsrv container inspect "$1" >/dev/null 2>&1; }
exists_cli() { dcli container inspect "$1" >/dev/null 2>&1; }

cmd_config() {
    say "설정 ($CONF)"
    echo "  서버 장비 Docker       : ${SERVER_DOCKER_HOST:-(이 장비)}"
    echo "  클라이언트 장비 Docker : ${CLIENT_DOCKER_HOST:-(이 장비)}"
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
    if has_client && { ! same_host || ! has_server; }; then
        say "서버 이미지 내려받기 (클라이언트 장비): $ALTIVECTOR_IMAGE"
        dcli pull "$ALTIVECTOR_IMAGE" || die "이미지를 내려받지 못했습니다"
    fi
}

cmd_build() {
    if has_server; then
        say "벤치 이미지 빌드 (서버 장비)"
        csrv build repl || die "빌드 실패"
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
up_repl() {
    need_server "이중화 테스트"
    say "이중화 컨테이너 기동 (서버 장비, 인스턴스 2개 준비될 때까지 대기)"
    csrv up -d --wait repl || die "avt-repl 기동 실패  (./avtest.sh logs repl 로 확인)"
}
up_bench() {
    need_client "검색/스트리밍 테스트, 결과표 생성"
    say "벤치 컨테이너 기동 (클라이언트 장비)"
    ccli up -d bench || die "avt-bench 기동 실패"
}

cmd_up() {
    if has_server; then up_db; up_repl; fi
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
            dsrv exec avt-repl avt run "$1"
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
    exists_srv avt-repl || return 0
    mkdir -p results
    dsrv cp avt-repl:/results/. results/ >/dev/null 2>&1 || true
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
    if has_server; then say "서버 장비"; csrv ps -a db repl; fi
    if has_client; then say "클라이언트 장비"; ccli ps -a bench; fi
}

cmd_logs() {
    case "${1:-}" in
        db|repl) csrv logs --tail 200 "$1" ;;
        bench)   ccli logs --tail 200 bench ;;
        *) die "logs <db|repl|bench>" ;;
    esac
}

cmd_shell() {
    case "${1:-}" in
        db)    dsrv exec -it avt-db bash ;;
        repl)  dsrv exec -it avt-repl bash ;;
        bench) dcli exec -it avt-bench bash ;;
        *) die "shell <db|repl|bench>" ;;
    esac
}

cmd_sql() {
    case "${1:-}" in
        db)    dsrv exec -it avt-db isql -s 127.0.0.1 -port "$ALTIBASE_PORT" -u sys -p MANAGER ;;
        repl1) dsrv exec -it avt-repl isql -s 127.0.0.1 -port 21121 -u sys -p MANAGER ;;
        repl2) dsrv exec -it avt-repl isql -s 127.0.0.1 -port 21122 -u sys -p MANAGER ;;
        *) die "sql <db|repl1|repl2>" ;;
    esac
}

cmd_down() {
    say "컨테이너 종료 (데이터와 결과는 유지)"
    if has_client; then ccli stop bench 2>/dev/null; ccli rm -f bench 2>/dev/null; fi
    if has_server; then csrv stop db repl 2>/dev/null; csrv rm -f db repl 2>/dev/null; fi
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
        mkdir -p /tmp/pkg/altivector/openssl-1.0.2l
        cp -a /altibase/altibase_home /tmp/pkg/altivector/altibase_home
        cp -a /opt/deps/openssl-1.0.2l-install/lib /tmp/pkg/altivector/openssl-1.0.2l/lib
        cd /tmp/pkg/altivector/altibase_home
        rm -rf dbs/* logs/* trc/* arch_logs/* conf/altibase.properties
        cd /tmp/pkg
        tar czf /tmp/altivector-linux-x86_64.tar.gz altivector
        ls -l /tmp/altivector-linux-x86_64.tar.gz' || die "추출 실패"
    dcli cp avt-extract:/tmp/altivector-linux-x86_64.tar.gz "$out" || die "복사 실패"
    dcli rm -f avt-extract >/dev/null
    echo "패키지: $ROOT/$out"
}

usage() { sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

cmd="${1:-help}"
[ $# -gt 0 ] && shift
case "$cmd" in
    help|-h|--help) usage; exit 0 ;;
esac
command -v docker >/dev/null 2>&1 || die "docker 명령을 찾을 수 없습니다. Docker 를 먼저 설치하세요."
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
