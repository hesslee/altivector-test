#!/usr/bin/env bash
# Ubuntu 에 Docker Engine + Compose 플러그인 + git 을 설치한다 (Docker 공식 apt 저장소 사용, sudo 필요).
#
#   사용법: ./tools/install_docker_ubuntu.sh
#
#   - 이미 조건(Docker Engine 24.0 이상, Compose 2.20 이상)을 만족하면 Docker 는 다시 설치하지 않는다.
#   - 설치 후 현재 사용자를 docker 그룹에 넣는다. 로그아웃했다가 다시 로그인해야 sudo 없이 docker 를 쓸 수 있다.
#   - 설치가 끝나면  ./avtest.sh doctor  로 준비 사항을 점검한다.
set -euo pipefail

MIN_ENGINE_MAJOR=24
die() { echo "오류: $*" >&2; exit 1; }
say() { echo; echo "==> $*"; }

[ "$(uname -s)" = "Linux" ] || die "Linux(Ubuntu) 에서만 사용합니다. Windows 는 Docker Desktop 을 설치하세요: winget install -e --id Docker.DockerDesktop"
[ -r /etc/os-release ] || die "/etc/os-release 를 읽을 수 없습니다."
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in *" rhel "*|*" rocky "*|*" centos "*) die "Rocky Linux(RHEL 계열)에서는 ./tools/install_docker_rocky.sh 를 쓰세요." ;; esac
[ "${ID:-}" = "ubuntu" ] || die "Ubuntu 전용 스크립트입니다 (현재: ${PRETTY_NAME:-알 수 없음}). 다른 배포판은 https://docs.docker.com/engine/install/ 를 따르세요."
case "$(uname -m)" in x86_64) ;; *) die "x86_64 장비가 필요합니다 (현재: $(uname -m))." ;; esac
case "${VERSION_ID:-}" in
    22.04|24.04|26.04) ;;
    *) echo "주의: 확인된 버전은 Ubuntu 22.04 / 24.04 / 26.04 입니다 (현재: ${VERSION_ID:-알 수 없음}). 계속 진행합니다." ;;
esac

SUDO="sudo"
[ "$(id -u)" = "0" ] && SUDO=""
if [ -n "$SUDO" ]; then command -v sudo >/dev/null 2>&1 || die "sudo 가 필요합니다."; fi

have_docker=0
if command -v docker >/dev/null 2>&1; then
    cur="$(docker version --format '{{.Client.Version}}' 2>/dev/null || true)"
    major="${cur%%.*}"
    case "$major" in ''|*[!0-9]*) major=0 ;; esac
    if [ "$major" -ge "$MIN_ENGINE_MAJOR" ] && docker compose version >/dev/null 2>&1; then
        have_docker=1
        echo "Docker $cur, Compose $(docker compose version --short) 가 이미 설치되어 있습니다. Docker 설치는 건너뜁니다."
    fi
fi

say "기본 도구 설치 (git, curl, ca-certificates)"
$SUDO apt-get update
$SUDO apt-get install -y --no-install-recommends ca-certificates curl git

if [ "$have_docker" = "0" ]; then
    # 배포판 기본 패키지(docker.io 등)는 공식 패키지와 충돌한다.
    old=""
    for p in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
        if dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed"; then old="$old $p"; fi
    done
    if [ -n "$old" ]; then
        die "공식 Docker 패키지와 충돌하는 패키지가 설치되어 있습니다:$old
      먼저 지운 뒤 다시 실행하세요:  sudo apt-get remove -y$old"
    fi

    say "Docker 공식 apt 저장소 등록"
    $SUDO install -m 0755 -d /etc/apt/keyrings
    $SUDO curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    $SUDO chmod a+r /etc/apt/keyrings/docker.asc
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME:-$VERSION_CODENAME} stable" \
        | $SUDO tee /etc/apt/sources.list.d/docker.list >/dev/null

    say "Docker Engine, Compose 플러그인, buildx 플러그인 설치"
    $SUDO apt-get update
    $SUDO apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    $SUDO systemctl enable --now docker || true
fi

need_relogin=0
if [ "$(id -u)" != "0" ]; then
    USER="${USER:-$(id -un)}"
    if ! id -nG "$USER" | tr ' ' '\n' | grep -qx docker; then
        say "사용자 $USER 를 docker 그룹에 추가"
        $SUDO usermod -aG docker "$USER"
        need_relogin=1
    elif ! id -nG | tr ' ' '\n' | grep -qx docker; then
        need_relogin=1
    fi
fi

say "설치된 버전"
docker --version
docker compose version
git --version

echo
if [ "$need_relogin" = "1" ]; then
    echo "완료. 로그아웃했다가 다시 로그인한 뒤(또는 새 ssh 접속에서) 다음을 실행하세요:"
else
    echo "완료. 다음을 실행해 준비 사항을 점검하세요:"
fi
echo "  ./avtest.sh doctor"
