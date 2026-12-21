# Docker 로 테스트하기

altivector 서버와 테스트 프로그램(VectorDBBench)을 Docker 컨테이너로 띄워서 5개 평가지표를 측정하는 방법입니다.
명령을 입력하는 장비는 Windows 또는 Ubuntu 어느 쪽이든 되고, 컨테이너 안은 항상 Ubuntu 22.04 입니다.

> 명령 표기
> - **Ubuntu** : `./avtest.sh <명령>`
> - **Windows PowerShell** : `.\avtest.cmd <명령>`
>
> 두 실행기는 기능이 같습니다. 아래 본문은 Ubuntu 기준으로 적고, Windows 에서는 `./avtest.sh` 를 `.\avtest.cmd` 로 바꿔 입력하면 됩니다.

## 목차

1. [전체 구성](#1-전체-구성)
2. [준비 사항](#2-준비-사항)
3. [저장소 받기와 설정 파일 만들기](#3-저장소-받기와-설정-파일-만들기)
4. [컨테이너를 어느 장비에 띄울지 정하기](#4-컨테이너를-어느-장비에-띄울지-정하기)
5. [이미지 준비](#5-이미지-준비)
6. [전체 테스트 한 번에 실행](#6-전체-테스트-한-번에-실행)
7. [빠른 동작 확인 (소규모 설정)](#7-빠른-동작-확인-소규모-설정)
8. [개별 테스트 실행과 결과 확인](#8-개별-테스트-실행과-결과-확인)
9. [DB 에 직접 접속해서 확인하기](#9-db-에-직접-접속해서-확인하기)
10. [테스트 파라미터](#10-테스트-파라미터)
11. [종료와 정리](#11-종료와-정리)
12. [문제 해결](#12-문제-해결)
13. [명령 요약](#13-명령-요약)

---

## 1. 전체 구성

컨테이너는 3개입니다.

| 컨테이너 | 이미지 | 띄우는 장비 | 역할 |
|---|---|---|---|
| `avt-db` | `hesslee/altivector` | 서버 장비 | 벤치마크 대상 Altibase 서버 (포트 21121). 지표 1, 2, 3 |
| `avt-bench` | `altivector-test-bench:local` | 클라이언트 장비 | VectorDBBench 실행. `avt-db` 에 접속해 지표 1, 2, 3 측정. 종합 결과표 생성 |
| `avt-repl` | `altivector-test-bench:local` | 서버 장비 | Altibase 인스턴스 2개(마스터 21121, 대기 21122)와 이중화 테스트 프로그램. 지표 4, 5 |

```
   클라이언트 장비                              서버 장비
 ┌───────────────────┐                 ┌──────────────────────────────────┐
 │ avt-bench         │   ODBC :21121   │ avt-db   (Altibase, 벤치마크 DB) │
 │  VectorDBBench    │ ───────────────>│                                  │
 │  검색 / 스트리밍  │                 │ avt-repl                         │
 └───────────────────┘                 │   Altibase 마스터 ⇄ 대기 (복제)  │
                                       │   이중화 테스트 프로그램         │
                                       └──────────────────────────────────┘
```

- `altivector-test-bench:local` 이미지는 `hesslee/altivector` 이미지 위에 Python 3.11 과 VectorDBBench 를 올린 것으로,
  이 저장소의 `docker/Dockerfile.bench` 로 직접 빌드합니다 (`build` 명령).
- 이중화 테스트(지표 4, 5)는 마스터 프로세스를 직접 kill/재기동해야 하므로 두 인스턴스가 있는 컨테이너 **안에서** 실행됩니다.
  그래서 벤치마크 DB(`avt-db`)와 분리된 별도 컨테이너(`avt-repl`)를 씁니다.
- 테스트 결과는 Docker 볼륨에 쌓이고, `report` / `collect` 명령이 명령을 실행한 장비의 `results/` 폴더로 복사합니다.

## 2. 준비 사항

### 2.1 장비 사양 (공식 측정 조건)

| 항목 | 조건 |
|---|---|
| OS | Linux (컨테이너는 Ubuntu 22.04) |
| CPU | 16 core (Intel Xeon Platinum 8375C 2.90GHz 급) |
| 메모리 | 64 GB |
| 디스크 | SSD, 여유 공간 60 GB 이상 (데이터셋 약 4 GB + DB 데이터 + 이미지) |
| 장비 수 | 서버 1대 + 클라이언트 1대 (동일 사양) |

동작 확인만 할 때는 장비 1대(메모리 16 GB 이상)로도 됩니다 → [7장](#7-빠른-동작-확인-소규모-설정).

### 2.2 소프트웨어

**컨테이너를 띄울 장비** (서버 장비, 클라이언트 장비)

- Docker Engine 24 이상 + Docker Compose v2 (`docker compose version` 으로 확인)
- 인터넷 접속: Docker Hub, GitHub, PyPI, `assets.zilliz.com` (데이터셋)

Ubuntu 에 Docker 설치:

```bash
curl -fsSL https://get.docker.com | sudo sh
```

```bash
sudo usermod -aG docker $USER
```

위 명령 실행 후 **로그아웃했다가 다시 로그인**해야 `sudo` 없이 `docker` 를 쓸 수 있습니다. 확인:

```bash
docker run --rm hello-world
```

```bash
docker compose version
```

**명령을 입력할 장비** (위 장비와 같아도 됨)

- git
- Docker 명령행 도구 (Windows 는 Docker Desktop, Ubuntu 는 위와 같이 설치)
- 원격 장비의 Docker 를 조작하려면 ssh 클라이언트와 ssh 키 → [4.3절](#43-구성-c--명령은-한-곳에서-컨테이너는-원격-장비-2대에-ssh)

Windows 에서는 Docker Desktop 을 설치하고 **실행해 둔 상태**에서 PowerShell 을 엽니다.
Docker Desktop 은 WSL2 가상머신에 메모리를 제한해서 주므로, 큰 테스트를 하려면
`%UserProfile%\.wslconfig` 에 다음과 같이 적고 `wsl --shutdown` 후 Docker Desktop 을 다시 시작합니다.

```ini
[wsl2]
memory=48GB
processors=16
```

## 3. 저장소 받기와 설정 파일 만들기

**Ubuntu**

```bash
git clone https://github.com/hesslee/altivector-test.git
```

```bash
cd altivector-test
```

```bash
cp config/test.env.example config/test.env
```

**Windows PowerShell**

```powershell
git clone https://github.com/hesslee/altivector-test.git
```

```powershell
cd altivector-test
```

```powershell
Copy-Item config\test.env.example config\test.env
```

이후 모든 설정은 `config/test.env` 한 파일에서 합니다. 메모장이나 vi 등으로 열어 수정합니다.

> `config/test.env` 작성 규칙: `이름=값` 형식으로 쓰고, `=` 앞뒤에 공백을 넣지 않으며, 값에 따옴표·공백을 쓰지 않고,
> 값 뒤에 주석을 붙이지 않습니다.

설정이 제대로 읽히는지, Docker 에 접속되는지 확인합니다.

```bash
./avtest.sh config
```

## 4. 컨테이너를 어느 장비에 띄울지 정하기

`config/test.env` 의 맨 위 5개 항목으로 정합니다.

| 항목 | 뜻 |
|---|---|
| `SERVER_DOCKER_HOST` | `avt-db`, `avt-repl` 을 띄울 장비의 Docker. 비우면 명령을 실행하는 이 장비 |
| `CLIENT_DOCKER_HOST` | `avt-bench` 를 띄울 장비의 Docker. 비우면 이 장비 |
| `LOCAL_ROLE` | 이 장비에서 다룰 범위. `all`(기본) / `server` / `client` |
| `ALTIBASE_HOST`, `ALTIBASE_PORT` | `avt-bench` 가 DB 에 접속할 때 쓰는 주소와 포트 |
| `NETWORK_MODE` | `bridge`(기본) 또는 `host`(Linux 전용) |

세 가지 구성 가운데 하나를 고릅니다.

### 4.1 구성 A — 장비 1대에 모두 띄우기

동작 확인용, 또는 장비가 1대뿐일 때. 설정을 바꿀 필요가 없습니다 (기본값).

```
SERVER_DOCKER_HOST=
CLIENT_DOCKER_HOST=
LOCAL_ROLE=all
ALTIBASE_HOST=host.docker.internal
NETWORK_MODE=bridge
```

### 4.2 구성 B — 장비 2대, 장비마다 저장소를 받아 따로 실행

서버 장비와 클라이언트 장비 **양쪽 모두에** 이 저장소를 clone 하고, 각자 `config/test.env` 를 만듭니다.
테스트 파라미터(5~9번 항목)는 두 장비에서 같은 값으로 맞춥니다.

서버 장비의 `config/test.env`:

```
SERVER_DOCKER_HOST=
CLIENT_DOCKER_HOST=
LOCAL_ROLE=server
```

클라이언트 장비의 `config/test.env` (`192.168.0.11` 자리에 서버 장비의 IP):

```
SERVER_DOCKER_HOST=
CLIENT_DOCKER_HOST=
LOCAL_ROLE=client
ALTIBASE_HOST=192.168.0.11
ALTIBASE_PORT=21121
```

서버 장비의 방화벽에서 TCP 21121 포트를 클라이언트 장비에 열어 두어야 합니다.

이 구성에서 실행 순서는 다음과 같습니다 ([8.6절](#86-구성-b-장비-2대-따로-실행-에서의-전체-순서) 에 한 번 더 정리).

| 순서 | 장비 | 명령 |
|---|---|---|
| 1 | 서버 | `./avtest.sh pull` → `./avtest.sh build` → `./avtest.sh up` |
| 2 | 클라이언트 | `./avtest.sh pull` → `./avtest.sh build` → `./avtest.sh test search` → `./avtest.sh test streaming` |
| 3 | 서버 | `./avtest.sh test repl-lag` → `./avtest.sh test repl-sync` → `./avtest.sh collect` |
| 4 | 서버 → 클라이언트 | 서버의 `results/repl_lag`, `results/repl_sync`, `results/env` 폴더를 클라이언트의 `results/` 아래로 복사 |
| 5 | 클라이언트 | `./avtest.sh report` |

### 4.3 구성 C — 명령은 한 곳에서, 컨테이너는 원격 장비 2대에 (ssh)

명령을 입력하는 장비(Windows 또는 Ubuntu, 서버/클라이언트 장비 중 하나여도 됨) 한 곳에서 두 장비의 Docker 를 ssh 로 조작합니다.
`test all` 한 번으로 끝까지 진행되는 구성입니다.

```
SERVER_DOCKER_HOST=ssh://ubuntu@192.168.0.11
CLIENT_DOCKER_HOST=ssh://ubuntu@192.168.0.12
LOCAL_ROLE=all
ALTIBASE_HOST=192.168.0.11
ALTIBASE_PORT=21121
```

조건:

- 두 원격 장비에 Docker 가 설치되어 있고, 접속 계정(`ubuntu`)이 `sudo` 없이 `docker` 를 쓸 수 있을 것
- 명령을 입력하는 장비에서 두 장비로 **비밀번호 입력 없이** ssh 접속이 될 것 (ssh 키)

ssh 키 준비 (명령을 입력하는 장비에서, Windows PowerShell 과 Ubuntu 공통):

```bash
ssh-keygen -t ed25519
```

Ubuntu 에서 공개키 등록:

```bash
ssh-copy-id ubuntu@192.168.0.11
```

```bash
ssh-copy-id ubuntu@192.168.0.12
```

Windows PowerShell 에서 공개키 등록 (장비마다 한 번씩):

```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh ubuntu@192.168.0.11 "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"
```

접속 확인 (비밀번호를 묻지 않고 Docker 버전이 나오면 정상):

```bash
ssh ubuntu@192.168.0.11 docker version
```

```bash
./avtest.sh config
```

### 4.4 네트워크 방식 (`NETWORK_MODE`)

| 값 | 설명 |
|---|---|
| `bridge` | 기본값. 어디서나 동작. `avt-db` 의 21121 포트를 장비 포트로 내보냄. Windows Docker Desktop 은 이 값만 사용 |
| `host` | Linux 전용. 컨테이너가 장비의 네트워크를 그대로 써서 포트 변환이 없음. **공식 측정에 권장** |

`host` 를 쓸 때 `ALTIBASE_HOST` 는 서버 장비의 IP 로 적습니다 (구성 A 에서는 `127.0.0.1`).

## 5. 이미지 준비

서버 이미지를 내려받습니다 (약 750 MB).

```bash
./avtest.sh pull
```

테스트용 벤치 이미지를 빌드합니다 (VectorDBBench 내려받기 + Python 패키지 설치, 5~10분).

```bash
./avtest.sh build
```

## 6. 전체 테스트 한 번에 실행

(구성 A 또는 구성 C)

```bash
./avtest.sh test all
```

이 명령이 하는 일:

1. `avt-db`, `avt-bench` 기동 → `search` (지표 1, 2) → `streaming` (지표 3)
2. `avt-repl` 기동 → `repl-lag` (지표 5) → `repl-sync` (지표 4)
3. 종합 결과표 생성, 모든 결과를 `results/` 로 복사

끝나면 화면에 종합 결과표가 출력됩니다. 파일로는 다음 위치에 있습니다.

| 파일 | 설명 |
|---|---|
| `results/REPORT.html` | 종합 결과표. 웹 브라우저로 열기 |
| `results/REPORT.md` | 같은 내용 (텍스트) |
| `results/report.json` | 같은 내용 (기계 판독용) |

종합 결과표의 예:

```
| 순번 | 평가지표                     | 연구개발 목표치              | 측정값 (반복 평균) | 유효 수행 횟수 | 판정 | 원천자료            |
| 1    | 벡터 검색 응답 속도 (Latency) | 평균 10 ms 이하              | 3.21 ms            | 10/10          | 합격 | results/search/     |
| 2    | 벡터 검색 정확도 (Recall@10)  | 95 % 이상                    | 97.80 %            | 10/10          | 합격 | results/search/     |
| 3    | 스트리밍 벡터 검색 처리량     | 초당 500 row 삽입 중 306 QPS | 512.4 QPS          | 10/10          | 합격 | results/streaming/  |
| 4    | Failover 후 ... 정합성        | 100 %                        | 100.0000 %         | 10/10          | 합격 | results/repl_sync/  |
| 5    | 벡터 데이터 복제 지연 시간    | 1000 row 삽입 후 1 초 이내   | 0.008 초           | 10/10          | 합격 | results/repl_lag/   |
```

(위 숫자는 표의 모양을 보여 주기 위한 예시이며 실제 측정값이 아닙니다.)

### 소요 시간 (공식 조건: Cohere 1M, 10회 반복, 16 core / 64 GB 기준 대략값)

| 테스트 | 대략 소요 시간 | 설명 |
|---|---|---|
| `search` | 2 ~ 4 시간 | 최초 1회 데이터셋 내려받기(약 3 GB) + 100만 건 적재 + 인덱스 생성, 이후 검색 10회 (회차당 약 5~10분) |
| `streaming` | 7 ~ 10 시간 | 회차마다 100만 건을 초당 500 row 로 삽입 (약 34분) + 측정. 10회 |
| `repl-lag` | 1 ~ 2 분 | |
| `repl-sync` | 10 ~ 30 분 | 회차마다 삽입 → kill → 재기동 → 비교 |

오래 걸리므로 Ubuntu 에서는 터미널이 끊겨도 계속 돌도록 다음과 같이 실행하는 것을 권합니다.

```bash
nohup ./avtest.sh test all > test_all.log 2>&1 &
```

```bash
tail -f test_all.log
```

Windows 에서는 PowerShell 창을 닫지 말고, 전원 옵션에서 절전 모드를 꺼 두세요.

테스트가 중간에 끊겼다면 끝난 테스트는 다시 하지 않아도 됩니다. 남은 테스트만 개별 실행([8장](#8-개별-테스트-실행과-결과-확인))한 뒤
`./avtest.sh report` 로 결과표를 다시 만들면 됩니다.

## 7. 빠른 동작 확인 (소규모 설정)

공식 측정 전에 전체 흐름이 도는지 20~30분 안에 확인하는 방법입니다.
`config/test.env` 에서 다음 항목만 바꿉니다 (메모리 16 GB 장비 1대 기준).

```
DB_MEM_MAX_DB_SIZE=4G
DB_SHM_SIZE=6g
REPL_MEM_MAX_DB_SIZE=2G
REPL_SHM_SIZE=5g
REPEAT=2
SEARCH_CASE_TYPE=Performance1536D50K
SEARCH_NUM_CONCURRENCY=1,5
SEARCH_CONCURRENCY_DURATION=10
STREAM_DATASET=OpenAISmall
STREAM_INSERT_RATE=100
STREAM_REPEAT=1
```

(`STREAM_INSERT_RATE=100`: 5만 건짜리 작은 데이터셋을 초당 500 row 로 넣으면 100초 만에 끝나서 측정 단계 사이에
동시 검색을 돌릴 시간이 모자랍니다. 그래서 동작 확인 때만 삽입 속도를 낮춥니다.)

```bash
./avtest.sh test all
```

이 설정의 결과표는 유효 수행 횟수가 2회이고 데이터셋도 다르므로 **공식 결과가 아닙니다.**
공식 측정 전에 값을 원래대로 돌리고(견본 파일 `config/test.env.example` 참고) 이전 데이터를 지웁니다.

```bash
./avtest.sh clean
```

## 8. 개별 테스트 실행과 결과 확인

각 테스트는 따로 실행할 수 있습니다. 실행할 때마다 해당 테스트의 이전 결과는
`results/_archive/<날짜_시각>/` 로 옮겨지고 새 결과가 만들어집니다.

개별 테스트 뒤에 종합 결과표를 갱신하고 결과를 `results/` 로 가져오려면:

```bash
./avtest.sh report
```

결과표 없이 원천자료만 가져오려면:

```bash
./avtest.sh collect
```

지표별 계산 방법과 원천자료 파일의 자세한 설명은 [RESULTS_GUIDE.md](RESULTS_GUIDE.md) 에 있습니다.

### 8.1 지표 1, 2 — 검색 응답 속도 / 검색 정확도 (`search`)

```bash
./avtest.sh test search
```

- 하는 일: VectorDBBench 표준 명령으로 Cohere 1M(768차원) 데이터를 적재하고 HNSW 인덱스를 만든 뒤,
  테스트 질의 1,000개를 단일 접속으로 차례로 검색하여 응답 시간과 Recall@10 을 잽니다. 이를 10회 반복합니다
  (1회차에만 적재·인덱스 생성, 2회차부터는 검색만).
- 화면 마지막에 회차별 한 줄 요약이 나옵니다.

  ```
  [search] 3회차: recall=0.9780  avg_latency=3.21ms  p99=5.10ms  max_qps=2150.3
  ```

- 원천자료 (`./avtest.sh collect` 후 `results/search/`)

  | 파일 | 내용 |
  |---|---|
  | `summary.json` | 회차별 값과 평균 |
  | `run_NN/command.txt` | 그 회차에 실제로 실행한 VectorDBBench 명령 |
  | `run_NN/console.log` | VectorDBBench 화면 출력 전체. `avg_latency=` 가 평균 응답 시간(초), `avg_recall=` 이 Recall |
  | `run_NN/vectordb_bench.log` | VectorDBBench 로그 파일 |
  | `run_NN/vdbbench_result/Altibase/result_*.json` | VectorDBBench 가 만든 결과 파일. `recall`, `serial_latency_p99` 등 |

- 눈으로 확인하는 가장 빠른 방법 (Ubuntu):

  ```bash
  grep -h "avg_latency=" results/search/run_*/console.log
  ```

  Windows PowerShell:

  ```powershell
  Select-String -Path results\search\run_*\console.log -Pattern "avg_latency="
  ```

### 8.2 지표 3 — 스트리밍 검색 처리량 (`streaming`)

```bash
./avtest.sh test streaming
```

- 하는 일: VectorDBBench 의 스트리밍 케이스(`StreamingPerformanceCase`)를 실행합니다. 빈 테이블에 초당 500 row 를
  계속 삽입하면서, 전체의 50 %, 80 % 가 들어간 시점에 동시 검색 QPS 를 잽니다. 10회 반복합니다.
- 화면 마지막 요약:

  ```
  [streaming] 1회차: 50%: 520.3 QPS, 80%: 498.7 QPS, 100%: 610.2 QPS
  ```

  `50%`, `80%` 가 삽입이 진행되는 중의 값이고, `100%` 는 삽입이 끝난 뒤의 참고값입니다.
- 원천자료 (`results/streaming/`)

  | 파일 | 내용 |
  |---|---|
  | `summary.json` | 회차별·단계별 QPS 와 평균 |
  | `run_NN/command.txt` | 실행 명령과 스트리밍 케이스 설정 (데이터셋, 삽입 속도, 측정 시점) |
  | `run_NN/console.log` | 화면 출력 전체. `Insert 50% done`, `max_qps=` 등 |
  | `run_NN/vdbbench_result/Altibase/result_*.json` | `st_search_stage_list`(측정 시점), `st_max_qps_list_list`(시점별 최대 QPS), `st_recall_list` |

- 삽입 속도가 실제로 초당 500 row 였는지는 `console.log` 의 삽입 진행 로그와,
  `summary.json` 의 `insert_duration_s`(실제 삽입 소요 시간)가 `ideal_insert_duration_s`(= 전체 row 수 ÷ 500)에
  가까운지로 확인합니다.

### 8.3 지표 4 — Failover 후 정합성 (`repl-sync`)

```bash
./avtest.sh test repl-sync
```

- 하는 일: VectorDBBench 저장소의 `tests/altibase_failback_sync.py` 를 실행합니다. 회차마다
  1. 마스터·대기 양쪽에 테이블을 새로 만들고 동기(EAGER) 양방향 복제를 구성
  2. 마스터에 초당 약 500 row (10 스레드 × 50 row/s) 를 삽입
  3. 5~10초 사이 무작위 시점에 마스터 Altibase 프로세스를 `server kill` 로 강제 종료
  4. **대기노드**의 전체 row 를 파일로 저장 (`cycle_NN_standby_before.tsv`)
  5. 마스터를 다시 기동 (기동 과정에서 failback 동기화 수행)
  6. **마스터노드**의 전체 row 를 파일로 저장 (`cycle_NN_master_after.tsv`)
  7. 두 파일을 row 단위로 비교
- 화면 마지막 요약:

  ```
  [repl-sync] 회차별 비교 (대기노드 kill 직후 덤프  vs  마스터 재기동 후 덤프)
    cycle 01: standby    2900 rows, master    2900 rows, identical    2900 rows -> 100.0000%
  ```

- 원천자료 (`results/repl_sync/`)

  | 파일 | 내용 |
  |---|---|
  | `summary.json` | 회차별 row 수, 동일 row 수, 일치율 |
  | `output.log` | 테스트 프로그램 출력 전체 |
  | `altibase_failback_out/cycle_NN_standby_before.tsv` | 마스터 kill 직후 대기노드의 전체 row (`id\|벡터값`, id 순) |
  | `altibase_failback_out/cycle_NN_master_after.tsv` | 재기동 후 마스터노드의 전체 row |
  | `altibase_failback_out/cycle_NN_diff.txt` | 차이가 있을 때만 생성 |

- 두 파일이 완전히 같은지 직접 확인 (Ubuntu). 아무것도 출력되지 않으면 동일합니다.

  ```bash
  diff results/repl_sync/altibase_failback_out/cycle_01_standby_before.tsv results/repl_sync/altibase_failback_out/cycle_01_master_after.tsv
  ```

  Windows PowerShell (두 해시 값이 같으면 동일):

  ```powershell
  Get-FileHash results\repl_sync\altibase_failback_out\cycle_01_*.tsv
  ```

- 참고: 마스터를 강제 종료하는 순간 `output.log` 에 `pyodbc.Error: ('HY000', 'The driver did not supply an error!')`
  같은 줄이 여러 개 찍힙니다. 삽입 중이던 접속들이 끊기면서 나는 정상적인 메시지입니다.

### 8.4 지표 5 — 복제 지연 시간 (`repl-lag`)

```bash
./avtest.sh test repl-lag
```

- 하는 일: VectorDBBench 저장소의 `tests/altibase_async_repl_timing.py` 를 실행합니다. 비동기(LAZY) 복제를 구성하고,
  회차마다 마스터에 1,000 row 를 한 번에 삽입(1 commit)한 뒤, 대기노드의 row 수가 목표치에 도달할 때까지 걸린 시간을
  0.001초 간격으로 확인하여 잽니다. 10회 반복합니다.
- 화면 출력:

  ```
    cycle 01: insert  0.055s | replicate  0.010s | total  0.065s
    ...
      avg      0.053         0.008      0.061
  ```

  `replicate` 가 복제 지연 시간입니다.
- 원천자료 (`results/repl_lag/`): `output.log` (프로그램 출력 전체), `summary.json`

### 8.5 종합 결과표만 다시 만들기

```bash
./avtest.sh report
```

`results/` 아래 4개 테스트의 `summary.json` 을 읽어 결과표를 다시 만듭니다. 아직 실행하지 않은 테스트는 `미수행` 으로 표시됩니다.

### 8.6 구성 B (장비 2대, 따로 실행) 에서의 전체 순서

**서버 장비**

```bash
./avtest.sh pull
```

```bash
./avtest.sh build
```

```bash
./avtest.sh up
```

**클라이언트 장비**

```bash
./avtest.sh pull
```

```bash
./avtest.sh build
```

```bash
./avtest.sh test search
```

```bash
./avtest.sh test streaming
```

**서버 장비**

```bash
./avtest.sh test repl-lag
```

```bash
./avtest.sh test repl-sync
```

```bash
./avtest.sh collect
```

**서버 장비 → 클라이언트 장비로 결과 복사** (서버 장비에서 실행. `ubuntu@192.168.0.12:altivector-test` 는 클라이언트 장비의 계정, 주소, 저장소 위치)

```bash
scp -r results/repl_lag results/repl_sync results/env ubuntu@192.168.0.12:altivector-test/results/
```

**클라이언트 장비**

```bash
./avtest.sh report
```

## 9. DB 에 직접 접속해서 확인하기

테스트 중이나 테스트 후에 DB 안의 데이터를 직접 조회할 수 있습니다 (계정 `sys`, 비밀번호 `MANAGER`).

벤치마크 DB:

```bash
./avtest.sh sql db
```

이중화 마스터 / 대기:

```bash
./avtest.sh sql repl1
```

```bash
./avtest.sh sql repl2
```

isql 프롬프트(`iSQL>`)에서 쓸 수 있는 확인용 SQL 예:

```sql
-- 벤치마크 테이블의 row 수 (Cohere 1M 적재 후 1000000)
SELECT COUNT(*) FROM vdbbench;
-- 테이블에 만들어진 인덱스
SELECT INDEX_NAME FROM SYSTEM_.SYS_INDICES_ WHERE INDEX_NAME LIKE 'VDBBENCH%';
-- 이중화 테스트 테이블의 row 수 (repl1, repl2 양쪽에서 실행해 비교)
SELECT COUNT(*) FROM VDB_FAILBACK_T;
SELECT COUNT(*) FROM VDB_LAZY_T;
-- 버전
SELECT PRODUCT_VERSION FROM V$VERSION;
```

isql 을 끝낼 때는 `quit;` 를 입력합니다.

컨테이너 안으로 들어가려면:

```bash
./avtest.sh shell bench
```

(`db`, `repl` 도 가능. 나올 때는 `exit`)

## 10. 테스트 파라미터

모두 `config/test.env` 에 있습니다. 공식 조건에 해당하는 값이 기본값입니다.

| 항목 | 기본값 | 설명 |
|---|---|---|
| `REPEAT` | `10` | 각 지표의 반복 횟수 |
| `K` | `10` | 검색 결과 개수 (Recall@10) |
| `HNSW_M` / `HNSW_EF_CONSTRUCTION` / `HNSW_EF_SEARCH` | `16` / `200` / `100` | HNSW 인덱스·검색 파라미터 |
| `DB_TABLESPACE` | `SYS_TBS_MEM_DATA` | 벤치마크 테이블의 테이블스페이스 (메모리) |
| `DB_MEM_MAX_DB_SIZE` | `20G` | 벤치마크 DB 의 메모리 DB 최대 크기 |
| `SEARCH_CASE_TYPE` | `Performance768D1M` | Cohere Medium 1M, 768차원, cosine |
| `SEARCH_RELOAD_EACH_RUN` | `0` | `1` 이면 매 회차 다시 적재·인덱스 생성 |
| `STREAM_DATASET` | `CohereMedium` | 스트리밍 테스트 데이터셋 |
| `STREAM_INSERT_RATE` | `500` | 초당 삽입 row 수 |
| `STREAM_SEARCH_STAGES` | `0.5,0.8` | QPS 를 재는 시점 (삽입 진행률) |
| `STREAM_CONCURRENCIES` | `5,10` | 동시 검색 접속 수. QPS 는 이 중 최댓값 |
| `STREAM_PRECREATE_INDEX` | `1` | 삽입 전에 빈 테이블에 HNSW 인덱스를 만들어 둠 |
| `REPL_LAG_ROWS` | `1000` | 회차당 삽입 row 수 |
| `REPL_SYNC_LOADERS` × `REPL_SYNC_RATE_PER_LOADER` | `10` × `50` | 삽입 스레드 수 × 스레드당 초당 row 수 = 초당 500 row |
| `TARGET_*` | | 합격 기준 (목표치) |

파라미터를 바꾼 뒤에는 컨테이너에 반영되도록 `./avtest.sh up` 을 한 번 실행하거나, 그냥 테스트 명령을 실행하면 됩니다
(테스트 명령이 컨테이너를 설정에 맞게 다시 띄웁니다).

## 11. 종료와 정리

컨테이너만 내리기 (DB 데이터, 결과, 내려받은 데이터셋은 유지):

```bash
./avtest.sh down
```

DB 데이터와 결과 볼륨까지 삭제 (명령을 실행한 장비의 `results/` 폴더는 남음):

```bash
./avtest.sh clean
```

내려받은 데이터셋까지 삭제:

```bash
./avtest.sh clean --all
```

## 12. 문제 해결

| 증상 | 확인 / 조치 |
|---|---|
| `config/test.env 파일이 없습니다` | [3장](#3-저장소-받기와-설정-파일-만들기) 의 복사 명령 실행 |
| `pull` 에서 이미지를 못 받음 | 인터넷/프록시 확인. `docker pull hesslee/altivector:latest` 를 직접 실행해 오류 확인 |
| `avt-db 기동 실패` | `./avtest.sh logs db`. 메모리가 부족하면 `DB_MEM_MAX_DB_SIZE`, `DB_SHM_SIZE` 를 장비에 맞게 줄임 |
| `avt-repl 기동 실패` | `./avtest.sh logs repl`. `REPL_MEM_MAX_DB_SIZE`, `REPL_SHM_SIZE` 확인 |
| `클라이언트 컨테이너에서 DB 에 접속할 수 없습니다` | `ALTIBASE_HOST` 가 서버 장비 IP 인지, 서버 방화벽에서 21121 포트가 열렸는지, 서버에서 `./avtest.sh status` 로 `avt-db` 가 `healthy` 인지 확인 |
| 포트 21121 이 이미 사용 중 | `config/test.env` 의 `ALTIBASE_PORT` 를 다른 값(예: 21131)으로 바꾸고 `./avtest.sh down` 후 다시 실행 |
| 데이터셋 내려받기가 매우 느림 / 실패 | `assets.zilliz.com` 접속 확인. 다시 실행하면 이어서 받음. 받은 파일은 `avtest_avt_dataset` 볼륨에 남아 재사용됨 |
| Windows 에서 `.\avtest.ps1` 실행이 막힘 | `.\avtest.cmd` 를 사용 (실행 정책을 이 명령에 한해 우회) |
| Windows 에서 한글이 깨져 보임 | Windows Terminal 또는 PowerShell 창의 글꼴을 한글 지원 글꼴로 변경. 결과 파일(`REPORT.html`)은 정상 |
| 테스트가 `수행 미완료` 로 나옴 | 일부 회차가 실패한 것. 해당 테스트 폴더의 `summary.json` 의 `error`, `run_NN/console.log` 확인 후 그 테스트만 다시 실행 |
| 원격 장비(구성 C) 접속 실패 | `ssh 계정@주소 docker version` 이 비밀번호 없이 되는지 확인 |

로그 보기:

```bash
./avtest.sh logs db
```

```bash
./avtest.sh status
```

## 13. 명령 요약

| 명령 | 설명 |
|---|---|
| `config` | 현재 설정과 각 장비의 Docker 상태 확인 |
| `pull` | altivector 서버 이미지 내려받기 |
| `build` | 벤치 이미지 빌드 |
| `up` | 컨테이너 기동 |
| `test all` | 전체 테스트 + 종합 결과표 |
| `test search` | 지표 1, 2 |
| `test streaming` | 지표 3 |
| `test repl-sync` | 지표 4 |
| `test repl-lag` | 지표 5 |
| `report` | 종합 결과표 생성 + 결과를 `results/` 로 복사 |
| `collect` | 결과(원천자료)를 `results/` 로 복사 |
| `status` | 컨테이너 상태 |
| `logs <db\|repl\|bench>` | 컨테이너 로그 |
| `shell <db\|repl\|bench>` | 컨테이너 안으로 들어가기 |
| `sql <db\|repl1\|repl2>` | isql 접속 |
| `down` | 컨테이너 종료 (데이터 유지) |
| `clean [--all]` | 컨테이너 + 데이터 삭제 |
| `extract-package` | 서버 이미지에서 Altibase 패키지(tar.gz) 추출 (수동 설치용) |
