#!/bin/bash
# [수동 설치 2단계] Altibase(altivector) 패키지를 받아서 설치 위치에 푼다.
#                   서버 장비와 클라이언트 장비 모두에서 실행 (클라이언트는 ODBC 드라이버 때문에 필요).
#
# 패키지를 찾는 순서
#   1) <저장소>/dist/altivector-linux-x86_64.tar.gz 파일이 이미 있으면 그것을 사용
#   2) config/test.env 의 ALTIVECTOR_PACKAGE_URL 에서 내려받기
#   3) 이 장비에 Docker 가 있으면 서버 이미지(ALTIVECTOR_IMAGE)에서 추출
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
PKG="$AVT_REPO/dist/altivector-linux-x86_64.tar.gz"
mkdir -p "$AVT_REPO/dist"

if [ ! -s "$PKG" ] && [ -n "${ALTIVECTOR_PACKAGE_URL:-}" ]; then
    echo "==> 패키지 내려받기: $ALTIVECTOR_PACKAGE_URL"
    curl -fL --retry 3 -o "$PKG.part" "$ALTIVECTOR_PACKAGE_URL" && mv "$PKG.part" "$PKG" || { rm -f "$PKG.part"; echo "    내려받기 실패"; }
fi
if [ ! -s "$PKG" ] && command -v docker >/dev/null 2>&1; then
    echo "==> Docker 이미지에서 패키지 추출: ${ALTIVECTOR_IMAGE}"
    docker pull "$ALTIVECTOR_IMAGE"
    (cd "$AVT_REPO" && SERVER_DOCKER_HOST= CLIENT_DOCKER_HOST= ./avtest.sh extract-package)
fi
if [ ! -s "$PKG" ]; then
    cat >&2 <<MSG
오류: Altibase 패키지를 구하지 못했습니다.
  다음 중 한 가지 방법으로 $PKG 파일을 준비한 뒤 다시 실행하세요.
   - Docker 가 있는 다른 장비에서  ./avtest.sh extract-package  실행 후 dist/ 의 파일을 이 장비로 복사
   - config/test.env 의 ALTIVECTOR_PACKAGE_URL 을 올바른 주소로 수정
MSG
    exit 1
fi

if [ -d "$AVT_INSTANCE_BASE/altibase_home/bin" ]; then
    echo "==> 이미 설치되어 있습니다: $AVT_INSTANCE_BASE/altibase_home  (다시 설치하려면 이 폴더를 지우고 재실행)"
else
    echo "==> 압축 풀기: $AVT_INSTANCE_BASE"
    mkdir -p "$AVT_INSTANCE_BASE"
    tar xzf "$PKG" -C "$AVT_INSTANCE_BASE" --strip-components=1
fi
ls -d "$AVT_INSTANCE_BASE"/altibase_home "$AVT_INSTANCE_BASE"/openssl-1.0.2l/lib
"$AVT_INSTANCE_BASE/altibase_home/bin/altibase" -v 2>&1 | head -n 3 || true
echo "완료. 다음: (서버 장비) ./manual/03_install_server.sh   /   (클라이언트 장비) ./manual/04_install_vectordbbench.sh"
