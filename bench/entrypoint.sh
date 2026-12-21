#!/bin/bash
# 벤치 이미지 진입점.
#   repl-server : Altibase 인스턴스 2개를 띄우고 대기 (이중화 테스트용, 서버 장비)
#   그 외        : 넘겨받은 명령을 그대로 실행 (기본: sleep infinity)
set -euo pipefail

if [ "${1:-}" = "repl-server" ]; then
    rm -f /tmp/avt_repl_ready
    stop_all() {
        echo "[repl-server] 종료 중"
        /opt/avtest/altibase_instance.sh stop 2 || true
        /opt/avtest/altibase_instance.sh stop 1 || true
        exit 0
    }
    trap stop_all SIGTERM SIGINT
    /opt/avtest/altibase_instance.sh setup 1
    /opt/avtest/altibase_instance.sh setup 2
    touch /tmp/avt_repl_ready
    echo "[repl-server] 인스턴스 2개 준비 완료 (21121, 21122)"
    while true; do sleep 5 & wait $!; done
fi

exec "$@"
