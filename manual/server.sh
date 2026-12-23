#!/bin/bash
# 수동 설치한 Altibase 인스턴스 관리 (서버 장비).
#   ./manual/server.sh status            인스턴스 상태 (서버 2대 구성에서는 이 장비의 1번만)
#   ./manual/server.sh start [1|2]       기동 (번호를 생략하면 둘 다)
#   ./manual/server.sh stop  [1|2]       종료
#   ./manual/server.sh sql   <1|2>       isql 접속
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh" || exit 1
act="${1:-status}"; which="${2:-}"
case "$act" in
    status|start|stop)
        all="1 2"; [ "$AVT_TWO_SERVERS" = "1" ] && all="1"
        for n in ${which:-$all}; do "$AVT_REPO/bench/altibase_instance.sh" "$act" "$n" || true; done ;;
    sql)
        [ -n "$which" ] || { echo "usage: $0 sql <1|2>" >&2; exit 2; }
        eval "$("$AVT_REPO/bench/altibase_instance.sh" env "$which")"
        exec isql -s 127.0.0.1 -port "$ALTIBASE_PORT_NO" -u sys -p MANAGER ;;
    *) sed -n '2,6p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' ;;
esac
