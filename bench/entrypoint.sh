#!/bin/bash
# 벤치 이미지 진입점.
#   repl-node : 이중화 노드 하나(Altibase 인스턴스 1개)를 띄우고 대기 (마스터 또는 대기 노드)
#               포트는 ALTIBASE_PORT1 / ALTIBASE_REPL_PORT1 환경변수로 받는다.
#   그 외      : 넘겨받은 명령을 그대로 실행 (기본: sleep infinity)
set -euo pipefail

if [ "${1:-}" = "repl-node" ]; then
    rm -f /tmp/avt_repl_ready
    stop_all() {
        echo "[repl-node] 종료 중"
        /opt/avtest/altibase_instance.sh stop 1 || true
        exit 0
    }
    trap stop_all SIGTERM SIGINT
    /opt/avtest/altibase_instance.sh setup 1
    touch /tmp/avt_repl_ready
    echo "[repl-node] ${AVT_REPL_NODE:-node} 노드 준비 완료 (서비스 포트 ${ALTIBASE_PORT1:-21121}, 복제 포트 ${ALTIBASE_REPL_PORT1:-31121})"
    while true; do sleep 5 & wait $!; done
fi

exec "$@"
