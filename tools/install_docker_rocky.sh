#!/usr/bin/env bash
# Rocky Linux 에 Docker Engine + Compose 플러그인 + git 을 설치한다 (Docker 공식 dnf 저장소 사용, sudo 필요).
# RHEL 계열(Rocky Linux, AlmaLinux, RHEL, CentOS Stream) 8 / 9 / 10 에서 쓸 수 있다. 확인한 버전은 Rocky Linux 9 이다.
#
#   사용법: ./tools/install_docker_rocky.sh
#
#   - 이미 조건(Docker Engine 24.0 이상, Compose 2.20 이상)을 만족하면 Docker 는 다시 설치하지 않는다.
#   - 설치 후 현재 사용자를 docker 그룹에 넣는다. 로그아웃했다가 다시 로그인해야 sudo 없이 docker 를 쓸 수 있다.
#   - 방화벽(firewalld) 설정은 바꾸지 않는다. 열어야 하는 포트는 마지막에 안내한다.
#   - 설치가 끝나면  ./avtest.sh doctor  로 준비 사항을 점검한다.
set -euo pipefail

MIN_ENGINE_MAJOR=24
die() { echo "오류: $*" >&2; exit 1; }
say() { echo; echo "==> $*"; }

[ "$(uname -s)" = "Linux" ] || die "Linux 에서만 사용합니다. Windows 는 Docker Desktop 을 설치하세요: winget install -e --id Docker.DockerDesktop"
[ -r /etc/os-release ] || die "/etc/os-release 를 읽을 수 없습니다."
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
    *" rhel "*|*" rocky "*|*" centos "*|*" almalinux "*) ;;
    *" ubuntu "*) die "Ubuntu 에서는 ./tools/install_docker_ubuntu.sh 를 쓰세요." ;;
    *) die "Rocky Linux(RHEL 계열) 전용 스크립트입니다 (현재: ${PRETTY_NAME:-알 수 없음}). 다른 배포판은 https://docs.docker.com/engine/install/ 를 따르세요." ;;
esac
command -v dnf >/dev/null 2>&1 || die "dnf 명령이 없습니다."
case "$(uname -m)" in x86_64) ;; *) die "x86_64 장비가 필요합니다 (현재: $(uname -m))." ;; esac
case "${ID:-}-${VERSION_ID%%.*}" in
    rocky-9) ;;
    *) echo "주의: 확인된 환경은 Rocky Linux 9 입니다 (현재: ${PRETTY_NAME:-알 수 없음}). 계속 진행합니다." ;;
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

say "기본 도구 설치 (git, ca-certificates)"
# curl 은 Rocky Linux 에 기본으로 들어 있다 (curl 또는 curl-minimal).
$SUDO dnf install -y git ca-certificates

if [ "$have_docker" = "0" ]; then
    # 배포판 기본 패키지(podman-docker, runc 등)는 공식 Docker 패키지와 충돌한다.
    old=""
    for p in docker docker-client docker-common docker-latest docker-engine podman-docker runc; do
        if rpm -q "$p" >/dev/null 2>&1; then old="$old $p"; fi
    done
    if [ -n "$old" ]; then
        die "공식 Docker 패키지와 충돌하는 패키지가 설치되어 있습니다:$old
      먼저 지운 뒤 다시 실행하세요:  sudo dnf remove -y$old"
    fi

    say "Docker 공식 dnf 저장소 등록"
    # Rocky Linux / AlmaLinux 는 Docker 의 CentOS 용 저장소를 쓴다 (RHEL 은 rhel 용).
    repo_os="centos"
    [ "${ID:-}" = "rhel" ] && repo_os="rhel"
    tmp="$(mktemp)"
    curl -fsSL "https://download.docker.com/linux/$repo_os/docker-ce.repo" -o "$tmp"
    $SUDO install -m 0644 "$tmp" /etc/yum.repos.d/docker-ce.repo
    rm -f "$tmp"

    say "Docker Engine, Compose 플러그인, buildx 플러그인 설치"
    $SUDO dnf install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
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

if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
    echo
    echo "참고: 이 장비는 방화벽(firewalld)이 켜져 있습니다. 이 스크립트는 방화벽 설정을 바꾸지 않습니다."
    echo "  다른 장비에서 이 장비의 컨테이너에 접속하지 못하면 필요한 포트를 열어 주세요 (docs/TEST_GUIDE_DOCKER.md 2.3절)."
    echo "    예) sudo firewall-cmd --permanent --add-port=21121/tcp && sudo firewall-cmd --reload"
fi

echo
if [ "$need_relogin" = "1" ]; then
    echo "완료. 로그아웃했다가 다시 로그인한 뒤(또는 새 ssh 접속에서) 다음을 실행하세요:"
else
    echo "완료. 다음을 실행해 준비 사항을 점검하세요:"
fi
echo "  ./avtest.sh doctor"
