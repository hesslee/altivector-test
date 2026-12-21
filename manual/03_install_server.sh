#!/bin/bash
# [수동 설치 3단계] Altibase 인스턴스 2개를 만들고 기동한다. 서버 장비에서만 실행.
#   1번: $AVT_INSTANCE_BASE/altibase_home   포트 21121 / 복제 포트 31121  (벤치마크 DB + 이중화 마스터)
#   2번: $AVT_INSTANCE_BASE/altibase_home2  포트 21122 / 복제 포트 31122  (이중화 대기)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
"$AVT_REPO/bench/altibase_instance.sh" setup 1
"$AVT_REPO/bench/altibase_instance.sh" setup 2
echo
"$AVT_REPO/bench/altibase_instance.sh" status 1
"$AVT_REPO/bench/altibase_instance.sh" status 2
echo "완료. 다음: ./manual/04_install_vectordbbench.sh"
