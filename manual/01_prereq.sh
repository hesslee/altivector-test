#!/bin/bash
# [수동 설치 1단계] 운영체제 패키지 설치 (sudo 필요). 서버 장비와 클라이언트 장비 모두에서 실행.
set -euo pipefail
# 지원 환경 확인: Ubuntu(apt) 또는 Rocky Linux(dnf), x86_64
[ "$(uname -s)" = "Linux" ] || { echo "오류: Linux(Ubuntu, Rocky Linux) 에서만 실행할 수 있습니다." >&2; exit 1; }
[ "$(uname -m)" = "x86_64" ] || { echo "오류: x86_64 장비가 필요합니다 (현재: $(uname -m)). Altibase 패키지가 x86_64 전용입니다." >&2; exit 1; }
# Altibase(altivector) 서버는 AVX2, FMA 명령을 지원하는 CPU 에서만 시작한다.
for f in avx2 fma; do
    grep -qw "$f" /proc/cpuinfo || { echo "오류: 이 장비의 CPU 가 $f 명령을 지원하지 않습니다. Altibase(altivector) 서버는 AVX2 와 FMA 를 지원하는 x86_64 CPU 에서만 시작합니다." >&2; exit 1; }
done
if command -v apt-get >/dev/null 2>&1; then PKG=apt
elif command -v dnf >/dev/null 2>&1; then PKG=dnf
else echo "오류: apt-get 도 dnf 도 없습니다. Ubuntu 22.04 / 24.04 / 26.04 또는 Rocky Linux 9 에서 실행하세요." >&2; exit 1; fi
command -v sudo >/dev/null 2>&1 || { echo "오류: sudo 가 필요합니다." >&2; exit 1; }
case "$(. /etc/os-release 2>/dev/null; echo "${ID:-}-${VERSION_ID:-}")" in
    ubuntu-22.04|ubuntu-24.04|ubuntu-26.04|rocky-9*) ;;
    *) echo "주의: 확인된 환경은 Ubuntu 22.04 / 24.04 / 26.04, Rocky Linux 9 입니다 (현재: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-알 수 없음}")). 계속 진행합니다." ;;
esac
echo "==> 필요한 패키지 설치 (sudo 비밀번호를 물을 수 있습니다)"
if [ "$PKG" = "apt" ]; then
    sudo apt-get update
    sudo apt-get install -y --no-install-recommends ca-certificates curl git tar gzip unixodbc procps
    LIBDIR=/usr/lib/x86_64-linux-gnu
else
    # curl 은 Rocky Linux 에 기본으로 들어 있다 (curl 또는 curl-minimal).
    # libxcrypt-compat: Altibase 실행 파일이 쓰는 libcrypt.so.1
    sudo dnf install -y ca-certificates git tar gzip unixODBC procps-ng hostname findutils libxcrypt-compat
    LIBDIR=/usr/lib64
fi
# Altibase ODBC 드라이버가 버전 없는 이름(libodbcinst.so)을 찾으므로 링크를 만들어 준다.
if [ ! -e "$LIBDIR/libodbcinst.so" ] && [ -e "$LIBDIR/libodbcinst.so.2" ]; then
    sudo ln -s libodbcinst.so.2 "$LIBDIR/libodbcinst.so"
    echo "    $LIBDIR/libodbcinst.so 링크 생성"
fi
echo "==> 확인"
echo "    OS      : $(. /etc/os-release && echo "$PRETTY_NAME")"
echo "    CPU     : $(nproc) 코어 (AVX2, FMA 지원)"
echo "    메모리  : $(awk '/MemTotal/ {printf "%.1f GB", $2/1024/1024}' /proc/meminfo)"
echo "    열 수 있는 파일 수(ulimit -n): $(ulimit -n)   (4096 보다 작으면 'ulimit -n 65536' 권장)"
echo "완료. 다음: ./manual/02_get_package.sh"
