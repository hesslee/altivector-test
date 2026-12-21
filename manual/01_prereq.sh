#!/bin/bash
# [수동 설치 1단계] 운영체제 패키지 설치 (sudo 필요). 서버 장비와 클라이언트 장비 모두에서 실행.
set -euo pipefail
echo "==> 필요한 패키지 설치 (sudo 비밀번호를 물을 수 있습니다)"
sudo apt-get update
sudo apt-get install -y --no-install-recommends ca-certificates curl git tar gzip unixodbc procps
# Altibase ODBC 드라이버가 버전 없는 이름(libodbcinst.so)을 찾으므로 링크를 만들어 준다.
LIBDIR=/usr/lib/x86_64-linux-gnu
if [ ! -e "$LIBDIR/libodbcinst.so" ] && [ -e "$LIBDIR/libodbcinst.so.2" ]; then
    sudo ln -s libodbcinst.so.2 "$LIBDIR/libodbcinst.so"
    echo "    $LIBDIR/libodbcinst.so 링크 생성"
fi
echo "==> 확인"
echo "    OS      : $(. /etc/os-release && echo "$PRETTY_NAME")"
echo "    CPU     : $(nproc) 코어"
echo "    메모리  : $(awk '/MemTotal/ {printf "%.1f GB", $2/1024/1024}' /proc/meminfo)"
echo "    열 수 있는 파일 수(ulimit -n): $(ulimit -n)   (4096 보다 작으면 'ulimit -n 65536' 권장)"
echo "완료. 다음: ./manual/02_get_package.sh"
