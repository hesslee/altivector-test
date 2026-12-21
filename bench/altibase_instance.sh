#!/bin/bash
# Altibase 인스턴스(1번/2번) 설정, 기동, 종료.
#
#   altibase_instance.sh setup  <1|2>   프로퍼티 설정 + (없으면) DB 생성 + 기동
#   altibase_instance.sh start  <1|2>
#   altibase_instance.sh stop   <1|2>
#   altibase_instance.sh status <1|2>
#   altibase_instance.sh env    <1|2>   해당 인스턴스용 환경변수 export 문 출력
#
#   1번: $AVT_INSTANCE_BASE/altibase_home   포트 21121 / 복제 포트 31121
#   2번: $AVT_INSTANCE_BASE/altibase_home2  포트 21122 / 복제 포트 31122
#   2번 홈이 없으면 1번 홈을 복사해서 만든다 (DB 파일/로그는 제외).
set -euo pipefail

ACTION="${1:-}"
N="${2:-}"
case "$N" in 1|2) ;; *) echo "usage: $0 setup|start|stop|status|env <1|2>" >&2; exit 2 ;; esac

BASE="${AVT_INSTANCE_BASE:-/altibase}"
HOME1="${ALTIBASE_HOME1:-$BASE/altibase_home}"
HOME2="${ALTIBASE_HOME2:-$BASE/altibase_home2}"
if [ "$N" = "1" ]; then
    INST_HOME="$HOME1"; PORT="${ALTIBASE_PORT1:-21121}"; REPL_PORT="${ALTIBASE_REPL_PORT1:-31121}"
    MEM_MAX="${AVT_MEM_MAX_1:-${REPL_MEM_MAX_DB_SIZE:-4G}}"
else
    INST_HOME="$HOME2"; PORT="${ALTIBASE_PORT2:-21122}"; REPL_PORT="${ALTIBASE_REPL_PORT2:-31122}"
    MEM_MAX="${AVT_MEM_MAX_2:-${REPL_MEM_MAX_DB_SIZE:-4G}}"
fi
BUFFER="${AVT_BUFFER_AREA_SIZE:-}"
OPENSSL_LIB=""
for d in "$BASE/openssl-1.0.2l/lib" /opt/deps/openssl-1.0.2l-install/lib; do
    [ -d "$d" ] && OPENSSL_LIB="$d" && break
done

inst_env() {
    export ALTIBASE_HOME="$INST_HOME"
    export ALTIBASE_PORT_NO="$PORT"
    export ALTIBASE_REPLICATION_PORT_NO="$REPL_PORT"
    export ALTIBASE_NLS_USE=UTF8
    export PATH="$INST_HOME/bin:$PATH"
    export LD_LIBRARY_PATH="$INST_HOME/lib${OPENSSL_LIB:+:$OPENSSL_LIB}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    unset ALTIBASE_MEM_MAX_DB_SIZE ALTIBASE_BUFFER_AREA_SIZE || true
}

set_prop() {  # set_prop NAME VALUE
    local props="$INST_HOME/conf/altibase.properties"
    if grep -qE "^\s*$1\s*=" "$props"; then
        sed -i -E "s|^\s*$1\s*=.*|$1 = $2|" "$props"
    else
        echo "$1 = $2" >> "$props"
    fi
}

is_up() {
    echo "SELECT 1 FROM DUAL;" | "$INST_HOME/bin/isql" -s 127.0.0.1 -port "$PORT" -u sys -p MANAGER -silent 2>/dev/null \
        | grep -qE "^\s*1\s*$"
}

wait_up() {
    for _ in $(seq 1 150); do
        is_up && return 0
        sleep 2
    done
    return 1
}

do_setup() {
    if [ ! -d "$INST_HOME/bin" ]; then
        if [ "$N" = "2" ] && [ -d "$HOME1/bin" ]; then
            echo "[instance $N] $HOME1 을 복사하여 $INST_HOME 생성"
            mkdir -p "$INST_HOME"
            (cd "$HOME1" && tar cf - --exclude='./dbs/*' --exclude='./logs/*' --exclude='./trc/*' \
                --exclude='./arch_logs/*' --exclude='./conf/altibase.properties' .) | (cd "$INST_HOME" && tar xf -)
        else
            echo "[instance $N] Altibase 홈이 없습니다: $INST_HOME" >&2
            exit 1
        fi
    fi
    mkdir -p "$INST_HOME/dbs" "$INST_HOME/logs" "$INST_HOME/trc" "$INST_HOME/arch_logs"
    local props="$INST_HOME/conf/altibase.properties"
    if [ ! -f "$props" ]; then
        for t in altibase.properties.release altibase.properties.sample altibase.properties.community; do
            if [ -f "$INST_HOME/conf/$t" ]; then cp "$INST_HOME/conf/$t" "$props"; break; fi
        done
    fi
    [ -f "$props" ] || { echo "[instance $N] altibase.properties 템플릿이 없습니다" >&2; exit 1; }
    set_prop PORT_NO "$PORT"
    set_prop REPLICATION_PORT_NO "$REPL_PORT"
    set_prop MEM_MAX_DB_SIZE "$MEM_MAX"
    [ -n "$BUFFER" ] && set_prop BUFFER_AREA_SIZE "$BUFFER"
    inst_env
    if is_up; then
        echo "[instance $N] 이미 실행 중 (port $PORT)"
        return 0
    fi
    if ! ls "$INST_HOME"/dbs/*-0-0 >/dev/null 2>&1; then
        echo "[instance $N] DB 생성 (UTF8 / UTF8)"
        server create UTF8 UTF8 > "$INST_HOME/trc/avt_create.log" 2>&1 \
            || { tail -n 30 "$INST_HOME/trc/avt_create.log"; exit 1; }
    fi
    do_start
}

do_start() {
    inst_env
    if is_up; then echo "[instance $N] 이미 실행 중 (port $PORT)"; return 0; fi
    echo "[instance $N] 기동 (home=$INST_HOME, port=$PORT, repl_port=$REPL_PORT, mem_max=$MEM_MAX)"
    server start > "$INST_HOME/trc/avt_start.log" 2>&1 || true
    if wait_up; then
        echo "[instance $N] 준비 완료"
    else
        echo "[instance $N] 기동 실패" >&2
        tail -n 30 "$INST_HOME/trc/avt_start.log" >&2 || true
        tail -n 30 "$INST_HOME/trc/altibase_boot.log" >&2 || true
        exit 1
    fi
}

case "$ACTION" in
    setup)  do_setup ;;
    start)  do_start ;;
    stop)   inst_env; echo "[instance $N] 종료"; server stop > /dev/null 2>&1 || true ;;
    status) inst_env; if is_up; then echo "[instance $N] 실행 중 (port $PORT)"; else echo "[instance $N] 중지됨 (port $PORT)"; exit 1; fi ;;
    env)
        cat <<EOF
export ALTIBASE_HOME="$INST_HOME"
export ALTIBASE_PORT_NO=$PORT
export ALTIBASE_REPLICATION_PORT_NO=$REPL_PORT
export ALTIBASE_NLS_USE=UTF8
export PATH="$INST_HOME/bin:\$PATH"
export LD_LIBRARY_PATH="$INST_HOME/lib${OPENSSL_LIB:+:$OPENSSL_LIB}\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
EOF
        ;;
    *) echo "usage: $0 setup|start|stop|status|env <1|2>" >&2; exit 2 ;;
esac
