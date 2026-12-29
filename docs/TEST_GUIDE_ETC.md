# 그 밖의 테스트 방법

정식 테스트는 **Linux 장비 2대**로 하며, 그 방법은 [TEST_GUIDE_DOCKER.md](TEST_GUIDE_DOCKER.md)(Docker)와
[TEST_GUIDE_MANUAL.md](TEST_GUIDE_MANUAL.md)(직접 설치)에 있습니다.
이 문서는 그 밖의 방법을 모았습니다. 동작 확인이나 사전 연습에 쓰는 방법이며, **여기의 방법으로 얻은 결과는 공식 측정 조건이 아닙니다.**

설치, 테스트 내용, 결과 확인 방법은 위 두 문서와 같으므로 여기서는 다른 부분만 적습니다.

## 목차

1. [Docker: 장비 1대에 모두 띄우기](#1-docker-장비-1대에-모두-띄우기)
2. [Docker: 이중화를 장비 1대 안에서 측정하기](#2-docker-이중화를-장비-1대-안에서-측정하기)
3. [Docker: 제3의 장비에서 ssh 로 두 장비를 조작하기](#3-docker-제3의-장비에서-ssh-로-두-장비를-조작하기)
4. [Docker: 이중화 대기 노드를 세 번째 장비에 두기](#4-docker-이중화-대기-노드를-세-번째-장비에-두기)
5. [Windows 에서 실행하기](#5-windows-에서-실행하기)
6. [직접 설치: 장비 1대에서 모두 실행하기](#6-직접-설치-장비-1대에서-모두-실행하기)
7. [직접 설치: 서버 1대에 인스턴스 2개로 이중화 측정하기](#7-직접-설치-서버-1대에-인스턴스-2개로-이중화-측정하기)
8. [직접 설치: 다른 장비에서 Altibase 패키지 꺼내기](#8-직접-설치-다른-장비에서-altibase-패키지-꺼내기)

---

## 1. Docker: 장비 1대에 모두 띄우기

장비가 1대뿐이거나 동작만 확인할 때 씁니다. 컨테이너 4개(`avt-db`, `avt-bench`, `avt-repl1`, `avt-repl2`)가 모두 한 장비에 뜹니다.
메모리 16 GB 이상이면 [소규모 설정](TEST_GUIDE_DOCKER.md#7-빠른-동작-확인-소규모-설정)으로 돌릴 수 있습니다.

`config/test.env` 는 견본 파일의 기본값 그대로입니다.

```
SERVER_DOCKER_HOST=
CLIENT_DOCKER_HOST=
STANDBY_DOCKER_HOST=
LOCAL_ROLE=all
REPL_MASTER_ADDR=
REPL_STANDBY_ADDR=
ALTIBASE_HOST=host.docker.internal
NETWORK_MODE=bridge
```

```bash
./avtest.sh doctor
```

```bash
./avtest.sh pull
```

```bash
./avtest.sh build
```

```bash
./avtest.sh test all
```

- `NETWORK_MODE=host` 로 쓸 때는 `ALTIBASE_HOST=127.0.0.1` 로 적습니다.
- 서버와 클라이언트가 같은 장비의 CPU 와 메모리를 나눠 쓰므로 측정값은 참고용입니다.

## 2. Docker: 이중화를 장비 1대 안에서 측정하기

`REPL_MASTER_ADDR`, `REPL_STANDBY_ADDR` 를 비워 두면 이중화 노드 `avt-repl1`, `avt-repl2` 가 **둘 다 서버 장비에** 뜹니다.
두 컨테이너는 `NETWORK_MODE` 값과 관계없이 Docker 의 가상 네트워크로 서로 연결되며, 복제가 장비 밖으로 나가지 않습니다.

- 장비 2대 구성에서도 두 주소를 비우면 이렇게 됩니다. `test all` 은 5개 지표를 모두 측정하고 끝나지만, 이중화는 장비 2대 사이의 복제가 아닙니다.
- 종합 결과표의 "노드 배치" 줄에 `avt-repl1`, `avt-repl2` 라는 컨테이너 이름이 찍힙니다 (장비 2대로 나눴을 때는 두 장비의 IP).
- 이 경우 `STANDBY_DOCKER_HOST` 는 무시되고, `LOCAL_ROLE=standby` 는 쓸 수 없습니다.

## 3. Docker: 제3의 장비에서 ssh 로 두 장비를 조작하기

테스트 장비 2대가 아닌 별도의 장비(Linux 또는 Windows PC)에서 명령을 입력하고, 컨테이너는 모두 원격 장비에 띄우는 방법입니다.
그 장비에는 docker 명령(Compose, buildx 플러그인 포함), git, ssh 클라이언트만 있으면 되고, 컨테이너는 뜨지 않습니다.

```
SERVER_DOCKER_HOST=ssh://testuser@192.168.0.11
CLIENT_DOCKER_HOST=ssh://testuser@192.168.0.12
STANDBY_DOCKER_HOST=ssh://testuser@192.168.0.12
LOCAL_ROLE=all
REPL_MASTER_ADDR=192.168.0.11
REPL_STANDBY_ADDR=192.168.0.12
ALTIBASE_HOST=192.168.0.11
ALTIBASE_PORT=21121
```

조건:

- 두 원격 장비에 Docker 가 설치되어 있고, 접속 계정(`testuser`)이 `sudo` 없이 `docker` 를 쓸 수 있을 것
- 명령을 입력하는 장비에서 두 장비로 **비밀번호 입력 없이** ssh 접속이 될 것

ssh 키 준비 (명령을 입력하는 장비에서. Linux 와 Windows PowerShell 공통):

```bash
ssh-keygen -t ed25519
```

Linux 에서 공개키 등록 (장비마다 한 번씩):

```bash
ssh-copy-id testuser@192.168.0.11
```

```bash
ssh-copy-id testuser@192.168.0.12
```

Windows PowerShell 에서 공개키 등록 (장비마다 한 번씩):

```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh testuser@192.168.0.11 "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"
```

접속 확인 (비밀번호를 묻지 않고 Docker 버전이 나오면 정상):

```bash
ssh testuser@192.168.0.11 docker version
```

그다음은 정식 방법과 같습니다: `doctor` → `pull` → `build` → `test all`. 결과는 명령을 입력한 장비의 `results/` 에 모입니다.
측정은 두 Linux 장비 사이에서 이루어지므로 측정값 자체는 정식 방법과 같은 조건입니다.

## 4. Docker: 이중화 대기 노드를 세 번째 장비에 두기

대기 노드 `avt-repl2` 를 클라이언트 장비가 아닌 별도의 세 번째 장비에 둘 수 있습니다. `REPL_STANDBY_ADDR` 에 그 장비의 IP 를 적습니다.

- ssh 로 조작하는 경우: `STANDBY_DOCKER_HOST=ssh://testuser@<세 번째 장비 IP>`
- 장비마다 따로 실행하는 경우: 세 번째 장비에도 저장소를 받고, `config/test.env` 에 두 주소와 `LOCAL_ROLE=standby` 를 적은 뒤
  `./avtest.sh build`, `./avtest.sh up` 을 실행합니다. 그다음 서버 장비에서 이중화 테스트를 실행합니다.

열어야 하는 포트는 [TEST_GUIDE_DOCKER.md 2.4절](TEST_GUIDE_DOCKER.md#24-방화벽에서-열어야-하는-포트)에서 "장비 2"를 세 번째 장비로 바꿔 읽으면 됩니다.

## 5. Windows 에서 실행하기

Windows 에서는 Docker Desktop 으로 이 키트를 실행할 수 있습니다. 두 가지 용도가 있습니다.

- 명령을 입력하는 장비로만 쓰기 ([3장](#3-docker-제3의-장비에서-ssh-로-두-장비를-조작하기)). 컨테이너는 Linux 장비 2대에 뜹니다.
- Windows PC 1대에 모두 띄워 소규모로 동작 확인하기 ([1장](#1-docker-장비-1대에-모두-띄우기)).

실행기는 `.\avtest.cmd` 이고 기능은 `./avtest.sh` 와 같습니다. 다른 문서의 `./avtest.sh <명령>` 을 `.\avtest.cmd <명령>` 으로 바꿔 입력하면 됩니다.

### 5.1 필요한 것

| 항목 | 조건 |
|---|---|
| 운영체제 | Windows 10 22H2(빌드 19045) 이상 또는 Windows 11, 64비트(x86_64) |
| Docker | Docker Desktop 4.22 이상 (Docker Engine 24.0 이상 포함), WSL 2 방식. Compose 와 buildx 는 Docker Desktop 에 포함 |
| WSL 2 | 필요 (Docker Desktop 이 사용) |
| git | Git for Windows |
| ssh 클라이언트 | Windows 에 기본 포함된 OpenSSH (ssh 로 조작할 때만) |
| 셸 | Windows PowerShell 5.1 (기본 포함) |
| CPU | PC 에 컨테이너를 띄울 때는 AVX2 와 FMA 명령을 지원해야 함 (`doctor` 가 점검) |

### 5.2 설치

**관리자 권한 PowerShell** 에서 실행합니다 (시작 버튼 오른쪽 클릭 → "터미널(관리자)").

1) WSL 2 설치 — 이미 설치되어 있으면 건너뜁니다. 설치 후 **재부팅**이 필요합니다.

```powershell
wsl --install --no-distribution
```

2) Docker Desktop 설치 — 설치 중 Docker 구독 약관에 동의해야 하고, 설치 후 로그아웃 또는 재부팅을 요구할 수 있습니다.

```powershell
winget install -e --id Docker.DockerDesktop
```

3) git 설치

```powershell
winget install -e --id Git.Git
```

Docker Desktop 이나 git 이 이미 설치되어 있는 장비에서 위 `winget install` 명령을 실행하면 **최신 버전으로 업그레이드**합니다.
조건(Docker Desktop 4.22 이상)에 맞으면 다시 설치할 필요가 없습니다. 설치된 버전은 `winget list -e --id Docker.DockerDesktop` 로 확인합니다.

`winget` 이 없는 경우에는 https://www.docker.com/products/docker-desktop/ 과 https://git-scm.com/download/win 에서 설치 파일을 받아 설치합니다.

4) 시작 메뉴에서 **Docker Desktop 을 실행**하고(처음 실행 시 약관 동의), 트레이 아이콘이 "Engine running" 이 될 때까지 기다립니다.
   이후 **새 PowerShell 창**을 열어 확인합니다.

```powershell
docker run --rm hello-world
```

```powershell
docker compose version
```

WSL 2, Docker Desktop, git 설치는 관리자 권한, 약관 동의, 재부팅이 필요해서 자동화하지 않았습니다.

Docker Desktop 은 WSL 2 가상머신에 메모리를 제한해서 주므로(기본값: 장비 메모리의 절반), PC 에 컨테이너를 띄워 큰 테스트를 하려면
`%UserProfile%\.wslconfig` 에 다음과 같이 적고 `wsl --shutdown` 후 Docker Desktop 을 다시 시작합니다.

```ini
[wsl2]
memory=48GB
processors=16
```

### 5.3 저장소 받기와 실행

```powershell
git clone https://github.com/hesslee/altivector-test.git
```

```powershell
cd altivector-test
```

```powershell
Copy-Item config\test.env.example config\test.env
```

`config\test.env` 를 메모장 등으로 열어 [1장](#1-docker-장비-1대에-모두-띄우기) 또는 [3장](#3-docker-제3의-장비에서-ssh-로-두-장비를-조작하기)의 설정을 적습니다.

```powershell
.\avtest.cmd doctor
```

```powershell
.\avtest.cmd pull
```

```powershell
.\avtest.cmd build
```

```powershell
.\avtest.cmd test all
```

`doctor` 는 Windows 에서 WSL, Windows 빌드 번호도 점검하고, Docker Desktop 의 가상 디스크가 실제 드라이브보다 크게 보이므로
실제 Windows 드라이브의 여유 공간도 함께 표시합니다.

### 5.4 Windows 에서 알아 둘 것

- `NETWORK_MODE` 는 `bridge` 만 쓸 수 있습니다 (PC 에 컨테이너를 띄울 때). `host` 는 Linux 전용입니다.
- 테스트가 오래 걸리므로 PowerShell 창을 닫지 말고, 전원 옵션에서 절전 모드를 꺼 두세요.
- 결과 확인 명령의 PowerShell 판:

  ```powershell
  Select-String -Path results\search\run_*\console.log -Pattern "avg_latency="
  ```

  ```powershell
  Get-FileHash results\repl_sync\altibase_failback_out\cycle_01_*.tsv
  ```

  (두 해시 값이 같으면 대기노드 덤프와 마스터노드 덤프가 동일합니다.)
- 결과 폴더 묶기: `Compress-Archive -Path results -DestinationPath altivector-test-results.zip`
- 결과의 `env/` 사양 기록에는 PC 전체가 아니라 WSL 2 가상머신에 할당된 CPU·메모리가 찍힙니다.

| 증상 | 확인 / 조치 |
|---|---|
| `.\avtest.ps1` 실행이 막힘 | `.\avtest.cmd` 를 사용 (실행 정책을 이 명령에 한해 우회) |
| 한글이 깨져 보임 | Windows Terminal 또는 PowerShell 창의 글꼴을 한글 지원 글꼴로 변경. 결과 파일(`REPORT.html`)은 정상 |
| `doctor` 에서 메모리가 적게 나옴 | 위 `.wslconfig` 로 WSL 2 가상머신의 메모리를 늘림 |

## 6. 직접 설치: 장비 1대에서 모두 실행하기

[TEST_GUIDE_MANUAL.md](TEST_GUIDE_MANUAL.md) 의 방법을 장비 1대로 하는 경우입니다.

- `config/test.env` 의 `REPL_MASTER_ADDR`, `REPL_STANDBY_ADDR` 를 비워 둡니다. `ALTIBASE_HOST` 는 기본값 그대로 두면 `127.0.0.1` 로 접속합니다.
- 서버 장비 설치(TEST_GUIDE_MANUAL.md 3장)만 합니다. `03_install_server.sh` 가 이 장비에 인스턴스 2개를 만듭니다 ([7장](#7-직접-설치-서버-1대에-인스턴스-2개로-이중화-측정하기)).
- 모든 테스트를 그 장비에서 실행하고, 결과 복사 없이 바로 결과표를 만듭니다.

```bash
./manual/avt.sh run client-all
```

```bash
./manual/avt.sh run server-all
```

```bash
./manual/avt.sh report
```

## 7. 직접 설치: 서버 1대에 인스턴스 2개로 이중화 측정하기

`REPL_MASTER_ADDR`, `REPL_STANDBY_ADDR` 를 비워 두면 서버 장비 한 대에 Altibase 인스턴스 2개를 만들어 그 사이에서 이중화를 측정합니다.

| 인스턴스 | 위치 | 포트 / 복제 포트 | 역할 |
|---|---|---|---|
| 1번 | `$HOME/altivector/altibase_home` | 21121 / 31121 | 벤치마크 DB, 이중화 마스터 |
| 2번 | `$HOME/altivector/altibase_home2` | 21122 / 31122 | 이중화 대기 |

- `03_install_server.sh` 가 끝나면 `[instance 1] 실행 중 (port 21121)`, `[instance 2] 실행 중 (port 21122)` 두 줄이 나옵니다.
- 2번 인스턴스의 메모리 DB 최대 크기는 `REPL_MEM_MAX_DB_SIZE`(기본 `4G`)입니다.
- 클라이언트 장비에는 Altibase 인스턴스를 만들지 않습니다 (`03_install_server.sh` 를 실행하지 않음).
- 인스턴스 관리: `./manual/server.sh start 2`, `./manual/server.sh stop 2`, `./manual/server.sh sql 2`
- 이중화 테스트 프로그램을 직접 실행할 때는 2번 인스턴스를 `${ALTIBASE_HOME}2` 에서 찾습니다.
- `repl-sync` 가 중단된 뒤 1번 인스턴스가 올라오지 않으면 `./manual/server.sh start 2` 로 2번을 먼저 띄운 뒤 `./manual/server.sh start 1` 을 실행합니다.
- 손으로 설치할 때 2번 인스턴스는 같은 패키지를 `$HOME/altivector/altibase_home2` 에 한 번 더 풀고,
  `ALTIBASE_HOME`, `ALTIBASE_PORT_NO=21122`, `ALTIBASE_REPLICATION_PORT_NO=31122` 만 바꿔 같은 순서로 만듭니다.
- 종합 결과표의 "노드 배치" 줄에 `한 장비에 인스턴스 2개` 로 찍힙니다.

## 8. 직접 설치: 다른 장비에서 Altibase 패키지 꺼내기

테스트 장비에서 GitHub Release 에 접속할 수 없을 때, Docker 가 있는 다른 장비(Windows 포함)에서 서버 이미지의 패키지를 꺼내 옮길 수 있습니다.

```bash
./avtest.sh extract-package
```

(Windows: `.\avtest.cmd extract-package`) → `dist/altivector-linux-x86_64.tar.gz` 가 만들어지면 이 파일을
테스트 장비의 `<저장소>/dist/` 아래로 복사합니다. `manual/02_get_package.sh` 는 이 파일이 있으면 그것을 씁니다.
