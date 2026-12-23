#!/bin/bash
# [수동 설치 3단계] Altibase 인스턴스를 만들고 기동한다. 서버 장비에서 실행.
#
#   서버 1대 (config/test.env 의 REPL_STANDBY_ADDR 가 비어 있음): 이 장비에 인스턴스 2개
#     1번: $AVT_INSTANCE_BASE/altibase_home   포트 21121 / 복제 포트 31121  (벤치마크 DB + 이중화 마스터)
#     2번: $AVT_INSTANCE_BASE/altibase_home2  포트 21122 / 복제 포트 31122  (이중화 대기)
#
#   서버 2대 (REPL_MASTER_ADDR, REPL_STANDBY_ADDR 에 두 서버의 IP 를 적음): 서버마다 인스턴스 1개
#     마스터 서버와 대기 서버에서 각각 이 스크립트를 실행한다.
#     1번: $AVT_INSTANCE_BASE/altibase_home   포트 21121 / 복제 포트 31121
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
if [ "$AVT_TWO_SERVERS" = "1" ]; then
    echo "==> 이중화 노드 배치: 서버 2대 (마스터 ${REPL_MASTER_ADDR:-?}, 대기 $REPL_STANDBY_ADDR). 이 장비에 인스턴스 1개를 만듭니다."
    NODES="1"
else
    echo "==> 이중화 노드 배치: 서버 1대. 이 장비에 인스턴스 2개를 만듭니다."
    NODES="1 2"
fi
for n in $NODES; do "$AVT_REPO/bench/altibase_instance.sh" setup "$n"; done
echo
for n in $NODES; do "$AVT_REPO/bench/altibase_instance.sh" status "$n"; done
if [ "$AVT_TWO_SERVERS" = "1" ]; then
    echo "완료. 대기 서버는 여기까지입니다. 마스터 서버에서는 다음: ./manual/04_install_vectordbbench.sh"
else
    echo "완료. 다음: ./manual/04_install_vectordbbench.sh"
fi
