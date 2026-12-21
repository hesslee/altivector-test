#!/bin/bash
# 수동 설치 환경에서 테스트를 실행한다. (Docker 방식의 "avt" 명령과 같은 스크립트를 쓴다.)
#
#   ./manual/avt.sh check                 DB 접속 확인                      (클라이언트 장비)
#   ./manual/avt.sh run search            지표 1,2                          (클라이언트 장비)
#   ./manual/avt.sh run streaming         지표 3                            (클라이언트 장비)
#   ./manual/avt.sh run repl-lag          지표 5                            (서버 장비)
#   ./manual/avt.sh run repl-sync         지표 4                            (서버 장비)
#   ./manual/avt.sh run client-all        search + streaming
#   ./manual/avt.sh run server-all        repl-lag + repl-sync
#   ./manual/avt.sh report                종합 결과표 생성 (results/REPORT.md)
#   ./manual/avt.sh sysinfo               장비 사양 기록/출력
#
# 서버 장비에서 실행할 때는 앞에 AVT_ROLE=server 를, 클라이언트 장비에서는 AVT_ROLE=client 를 붙이면
# 장비 사양 기록 파일(results/env/)이 역할별로 나뉜다.  예) AVT_ROLE=server ./manual/avt.sh run server-all
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh" || exit 1
[ -x "$AVT_PYTHON" ] || { echo "오류: VectorDBBench 가 설치되지 않았습니다. ./manual/04_install_vectordbbench.sh 를 먼저 실행하세요." >&2; exit 1; }
case "${2:-}" in
    repl-lag|repl-sync|server-all) export AVT_ROLE="${AVT_ROLE:-server}" ;;
    search|streaming|client-all)   export AVT_ROLE="${AVT_ROLE:-client}" ;;
esac
exec bash "$AVT_REPO/bench/avt" "$@"
