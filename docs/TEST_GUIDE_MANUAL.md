# Docker 없이 Linux 에 직접 설치해서 테스트하기 (Linux 장비 2대)

Docker 를 쓰지 않고 **Linux 장비 2대**(Ubuntu 또는 Rocky Linux)에 altivector(Altibase) 와 VectorDBBench 를 직접 설치해서 테스트하는 방법입니다.
테스트 스크립트(`bench/`)는 Docker 방식과 **같은 것**을 쓰므로 결과 형식과 종합 결과표도 같습니다.

> - 예시의 주소와 계정: 장비 1 은 `192.168.0.11`, 장비 2 는 `192.168.0.12`, 로그인 계정은 `testuser` 입니다. 실제 값으로 바꿔 입력하세요.
> - 장비 1대로 하는 방법, 서버 1대에 인스턴스 2개를 두는 방법 등은 [TEST_GUIDE_ETC.md](TEST_GUIDE_ETC.md) 에 있습니다.
> - VECTOR 자료형, HNSW 인덱스, KNN 질의의 사용법은 [VECTOR_USER_MANUAL.md](VECTOR_USER_MANUAL.md) 에 있습니다.

## 목차

1. [전체 구성](#1-전체-구성)
2. [준비 사항](#2-준비-사항)
3. [설치 (장비 1: 서버)](#3-설치-장비-1-서버)
4. [설치 (장비 2: 클라이언트)](#4-설치-장비-2-클라이언트)
5. [테스트 실행](#5-테스트-실행)
6. [개별 테스트와 원천자료](#6-개별-테스트와-원천자료)
7. [서버 관리와 직접 확인](#7-서버-관리와-직접-확인)
8. [스크립트를 쓰지 않고 손으로 설치하는 경우](#8-스크립트를-쓰지-않고-손으로-설치하는-경우)
9. [정리](#9-정리)
10. [문제 해결](#10-문제-해결)

---

## 1. 전체 구성

장비 2대가 테스트에 따라 다음 역할을 맡습니다.

| 테스트 | 장비 1 (`192.168.0.11`) | 장비 2 (`192.168.0.12`) |
|---|---|---|
| 검색·스트리밍 (지표 1, 2, 3) | 서버 | 클라이언트 |
| 이중화 (지표 4, 5) | 이중화 마스터 서버 | 이중화 대기 서버 |

```
        장비 1 (서버, 이중화 마스터)                       장비 2 (클라이언트, 이중화 대기)
 ┌───────────────────────────────────┐            ┌──────────────────────────────────┐
 │ Altibase  포트 21121 / 복제 31121  │ <───────── │ VectorDBBench                    │
 │   (벤치마크 DB, 이중화 마스터)      │ ODBC :21121│  + Altibase ODBC 드라이버          │
 │                                   │            │  검색 / 스트리밍 테스트            │
 │ VectorDBBench                     │ <────────> │ Altibase  포트 21121 / 복제 31121 │
 │   (이중화 테스트 프로그램 실행)      │    복제     │   (이중화 대기)                   │
 └───────────────────────────────────┘            └──────────────────────────────────┘
```

| 장비 | 설치하는 것 | 실행하는 테스트 |
|---|---|---|
| 장비 1 | Altibase 패키지, 인스턴스 1개, VectorDBBench | `repl-lag` (지표 5), `repl-sync` (지표 4) |
| 장비 2 | Altibase 패키지, VectorDBBench. 이중화 테스트 전에 인스턴스 1개(대기 노드) | `search` (지표 1, 2), `streaming` (지표 3) |

- 검색·스트리밍 테스트(지표 1, 2, 3)는 장비 2 에서 장비 1 의 Altibase 에 접속해 측정합니다. 이때 장비 2 에는 Altibase 를 띄우지 않습니다
  (패키지는 ODBC 드라이버 때문에 필요합니다).
- 이중화 테스트(지표 4, 5)는 마스터 프로세스를 직접 kill/재기동하므로 **장비 1 에서** 실행합니다. 장비 2 의 대기 노드에는 네트워크로 접속합니다.
- Docker 방식과 달리 장비 1 의 Altibase 하나가 벤치마크 DB 와 이중화 마스터를 겸합니다. 그래서 이중화 테스트는 검색·스트리밍 테스트가 끝난 뒤에 실행합니다 ([5.1](#51-순서)).
- 두 장비 모두 Altibase 는 포트 21121, 복제 포트 31121 을 씁니다.

두 장비 모두의 `config/test.env` 에 두 장비의 IP 를 적습니다 (3장, 4장).

```
REPL_MASTER_ADDR=192.168.0.11
REPL_STANDBY_ADDR=192.168.0.12
```

설치 위치 (바꾸려면 스크립트 실행 전에 `export AVT_INSTANCE_BASE=/원하는/경로`):

| 경로 | 내용 |
|---|---|
| `$HOME/altivector/altibase_home` | Altibase (장비 2 에서는 ODBC 드라이버와 이중화 대기 노드 용도) |
| `<저장소>/work/VectorDBBench` | VectorDBBench 소스 |
| `<저장소>/work/venv` | Python 3.11 가상환경 |
| `<저장소>/work/dataset` | 내려받은 데이터셋 |
| `<저장소>/results` | 테스트 결과 |

## 2. 준비 사항

- Ubuntu 22.04 / 24.04 / 26.04 LTS 또는 Rocky Linux 9 (x86_64)
- **CPU 가 AVX2 와 FMA 명령을 지원할 것.** Altibase(altivector) 서버는 이 명령을 지원하는 x86_64 CPU 에서만 시작하고,
  지원하지 않는 CPU 에서는 시작할 때 메시지를 내고 종료합니다. 2013년 이후의 Intel Xeon/Core (Haswell 이후)와 AMD EPYC/Ryzen 은 대부분 지원합니다.
  다음 명령이 `avx2` 와 `fma` 를 모두 출력하면 됩니다 (`01_prereq.sh` 도 확인합니다).

  ```bash
  grep -o -w -E 'avx2|fma' /proc/cpuinfo | sort -u
  ```

- `sudo` 권한 (운영체제 패키지 설치 때 한 번만 필요)
- 미리 설치되어 있어야 하는 것은 저장소를 받기 위한 git 뿐입니다.

  | Ubuntu | Rocky Linux |
  |---|---|
  | `sudo apt-get update && sudo apt-get install -y git` | `sudo dnf install -y git` |

  나머지(curl, unixODBC, Python 3.11, VectorDBBench 등)는 `manual/01_prereq.sh` ~ `04_install_vectordbbench.sh` 가 설치합니다.
  `01_prereq.sh` 는 시작할 때 Linux / x86_64 / AVX2·FMA / apt 또는 dnf / sudo 여부를 확인하고, 맞지 않으면 중단합니다.
- 인터넷 접속: GitHub, PyPI, `astral.sh`(Python 설치 도구 uv), `assets.zilliz.com`(데이터셋)
- 공식 측정 조건: 16 core / 64 GB / SSD, 장비 2대 (동일 사양)
- 방화벽: 두 장비가 서로 다음 포트로 접속할 수 있어야 합니다.

  | 받는 장비 | 포트 | 보내는 장비 | 용도 |
  |---|---|---|---|
  | 장비 1 | `21121` | 장비 2 | 검색·스트리밍 테스트의 DB 접속 |
  | 장비 1 | `31121` | 장비 2 | 복제 (대기 → 마스터) |
  | 장비 2 | `21121` | 장비 1 | 이중화 테스트 프로그램이 대기 노드에 접속 |
  | 장비 2 | `31121` | 장비 1 | 복제 (마스터 → 대기) |

  Rocky Linux (firewalld 가 기본으로 켜져 있음. 두 장비 모두):

  ```bash
  sudo firewall-cmd --permanent --add-port=21121/tcp --add-port=31121/tcp && sudo firewall-cmd --reload
  ```

  Ubuntu (ufw 를 켜 둔 경우에만. 기본은 꺼져 있음. 두 장비 모두):

  ```bash
  sudo ufw allow 21121/tcp && sudo ufw allow 31121/tcp
  ```

### Altibase 패키지를 구하는 방법

altivector 소스 저장소는 비공개이므로, 빌드된 패키지(`altivector-linux-x86_64.tar.gz`)를 다음 중 하나로 구합니다.
`manual/02_get_package.sh` 가 아래 순서대로 자동으로 시도합니다.

1. `<저장소>/dist/altivector-linux-x86_64.tar.gz` 파일이 이미 있으면 그것을 사용
2. `config/test.env` 의 `ALTIVECTOR_PACKAGE_URL` (GitHub Release) 에서 내려받기
3. 이 장비에 Docker 가 있으면 Docker Hub 의 `hesslee/altivector` 이미지에서 추출

GitHub 에 접속할 수 없는 장비라면 다른 장비에서 받은 파일을 1번 위치에 복사해 둡니다
([TEST_GUIDE_ETC.md 8장](TEST_GUIDE_ETC.md#8-직접-설치-다른-장비에서-altibase-패키지-꺼내기)).

## 3. 설치 (장비 1: 서버)

명령을 한 줄씩 차례로 실행합니다.

```bash
git clone https://github.com/hesslee/altivector-test.git
```

```bash
cd altivector-test
```

```bash
cp config/test.env.example config/test.env
```

`config/test.env` 에 두 장비의 IP 를 적습니다.

```
REPL_MASTER_ADDR=192.168.0.11
REPL_STANDBY_ADDR=192.168.0.12
```

메모리 설정도 확인합니다 (64 GB 장비 기준 기본값 그대로 사용).

| 항목 | 기본값 | 수동 설치에서의 의미 |
|---|---|---|
| `DB_MEM_MAX_DB_SIZE` | `20G` | Altibase 의 메모리 DB 최대 크기 |
| `DB_BUFFER_AREA_SIZE` | `2G` | Altibase 의 버퍼 크기 |

운영체제 패키지 설치 (sudo):

```bash
./manual/01_prereq.sh
```

Altibase 패키지 받기 + 압축 풀기:

```bash
./manual/02_get_package.sh
```

인스턴스 생성 + 기동 (`server create UTF8 UTF8` 후 `server start`):

```bash
./manual/03_install_server.sh
```

마지막에 다음과 같이 나오면 정상입니다.

```
[instance 1] 실행 중 (port 21121)
```

VectorDBBench 설치 (이중화 테스트 프로그램 실행용):

```bash
./manual/04_install_vectordbbench.sh
```

접속 확인:

```bash
./manual/avt.sh check
```

```
[check] 접속 성공: 127.0.0.1:21121  Altibase 7.2.0.0.0
```

## 4. 설치 (장비 2: 클라이언트)

```bash
git clone https://github.com/hesslee/altivector-test.git
```

```bash
cd altivector-test
```

```bash
cp config/test.env.example config/test.env
```

`config/test.env` 에 두 장비의 IP 를 적고, `ALTIBASE_HOST` 를 **장비 1 의 IP** 로 바꿉니다. 나머지 테스트 파라미터는 장비 1 과 같은 값으로 둡니다.

```
REPL_MASTER_ADDR=192.168.0.11
REPL_STANDBY_ADDR=192.168.0.12
ALTIBASE_HOST=192.168.0.11
ALTIBASE_PORT=21121
```

```bash
./manual/01_prereq.sh
```

```bash
./manual/02_get_package.sh
```

```bash
./manual/04_install_vectordbbench.sh
```

(`03_install_server.sh` 는 지금 실행하지 않습니다. 검색·스트리밍 테스트가 끝난 뒤, 이중화 테스트 전에 실행합니다 → [5.1](#51-순서).)

장비 1 의 Altibase 에 접속되는지 확인:

```bash
./manual/avt.sh check
```

```
[check] 접속 성공: 192.168.0.11:21121  Altibase 7.2.0.0.0
```

## 5. 테스트 실행

### 5.1 순서

| 순서 | 장비 | 명령 | 지표 |
|---|---|---|---|
| 1 | 장비 2 | `./manual/avt.sh run search` | 1, 2 |
| 2 | 장비 2 | `./manual/avt.sh run streaming` | 3 |
| 3 | 장비 2 | `./manual/03_install_server.sh` | 이중화 대기 노드 생성·기동 |
| 4 | 장비 1 | `./manual/avt.sh run repl-lag` | 5 |
| 5 | 장비 1 | `./manual/avt.sh run repl-sync` | 4 |
| 6 | 장비 1 → 장비 2 | 결과 폴더 복사 | |
| 7 | 장비 2 | `./manual/avt.sh report` | 종합 결과표 |

> 이중화 테스트(4, 5)는 **검색/스트리밍 테스트가 모두 끝난 뒤에** 실행하세요.
> 이중화 테스트는 시작할 때 장비 1 의 벤치마크 테이블(`vdbbench`)을 지우고, 진행 중에 장비 1 의 Altibase 를 여러 번 kill/재기동합니다.
> (100만 건이 들어 있는 상태로 kill/재기동하면 재기동이 매우 오래 걸리기 때문입니다.)

### 5.2 장비 2: 검색·스트리밍

두 테스트를 이어서 실행 (오래 걸리므로 `nohup` 권장):

```bash
nohup ./manual/avt.sh run client-all > client_all.log 2>&1 &
```

```bash
tail -f client_all.log
```

### 5.3 장비 2: 이중화 대기 노드 준비

검색·스트리밍 테스트가 끝나면 장비 2 에 대기 노드로 쓸 Altibase 인스턴스를 만들어 띄웁니다.

```bash
./manual/03_install_server.sh
```

```
[instance 1] 실행 중 (port 21121)
```

### 5.4 장비 1: 이중화 테스트

```bash
./manual/avt.sh run server-all
```

### 5.5 결과를 한곳에 모아 종합 결과표 만들기

장비 1 의 저장소 폴더에서 실행 (`testuser@192.168.0.12:altivector-test` 는 장비 2 의 계정, 주소, 저장소 위치):

```bash
scp -r results/repl_lag results/repl_sync results/env testuser@192.168.0.12:altivector-test/results/
```

(`scp` 는 장비 2 계정의 비밀번호를 묻습니다. USB 등 다른 방법으로 세 폴더를 장비 2 의 `results/` 아래에 옮겨도 됩니다.)

장비 2 에서:

```bash
./manual/avt.sh report
```

결과: `results/REPORT.md`, `results/REPORT.html`, `results/report.json`

## 6. 개별 테스트와 원천자료

| 지표 | 명령 | 실제로 실행되는 테스트 프로그램 | 원천자료 |
|---|---|---|---|
| 1, 2 | `./manual/avt.sh run search` | `vectordbbench altibasehnsw --case-type Performance768D1M --k 10 ...` | `results/search/run_NN/` |
| 3 | `./manual/avt.sh run streaming` | `vectordbbench altibasehnsw --case-type StreamingPerformanceCase ...` | `results/streaming/run_NN/` |
| 4 | `./manual/avt.sh run repl-sync` | `work/VectorDBBench/tests/altibase_failback_sync.py` | `results/repl_sync/output.log`, `results/repl_sync/altibase_failback_out/` |
| 5 | `./manual/avt.sh run repl-lag` | `work/VectorDBBench/tests/altibase_async_repl_timing.py` | `results/repl_lag/output.log` |

각 테스트가 하는 일, 화면 출력 읽는 법, 원천자료 파일 설명은 Docker 방식과 같습니다 →
[TEST_GUIDE_DOCKER.md 8장](TEST_GUIDE_DOCKER.md#8-개별-테스트-실행과-결과-확인), [RESULTS_GUIDE.md](RESULTS_GUIDE.md).
수동 설치에서는 결과가 처음부터 `<저장소>/results/` 에 만들어지므로 `collect` 단계가 없습니다.

빠른 확인 예:

```bash
grep -h "avg_latency=" results/search/run_*/console.log
```

```bash
diff results/repl_sync/altibase_failback_out/cycle_01_standby_before.tsv results/repl_sync/altibase_failback_out/cycle_01_master_after.tsv
```

### 이중화 테스트 프로그램을 직접 실행하는 경우

`./manual/avt.sh run repl-lag` 와 `run repl-sync` 는 VectorDBBench 저장소의 테스트 프로그램을 그대로 실행합니다
(`python tests/altibase_async_repl_timing.py`, `python tests/altibase_failback_sync.py`).
두 노드의 주소와 포트, 반복 횟수는 환경변수로 넘기며, 실제로 넘긴 값은 `results/repl_*/command.txt` 에 남습니다.

같은 프로그램을 장비 1 에서 직접 실행할 수도 있습니다. `manual/env.sh` 가 장비 1 의 Altibase 경로를 `ALTIBASE_HOME` 으로 설정합니다.
대기 노드의 주소 등 프로그램에 넘겨야 하는 환경변수는 `results/repl_*/command.txt` 에 적힌 값을 그대로 쓰면 됩니다.

```bash
source manual/env.sh
```

```bash
cd work/VectorDBBench
```

```bash
python tests/altibase_async_repl_timing.py
```

```bash
python tests/altibase_failback_sync.py
```

(반복 횟수 등은 `LR_CYCLES`, `FB_CYCLES` 같은 환경변수로 바꿉니다. 각 프로그램 파일의 머리말에 목록이 있습니다.)

## 7. 서버 관리와 직접 확인

Altibase 상태 / 기동 / 종료 (그 장비의 Altibase):

```bash
./manual/server.sh status
```

```bash
./manual/server.sh start
```

```bash
./manual/server.sh stop
```

isql 로 직접 접속 (장비 1: 벤치마크 DB·마스터, 장비 2: 대기):

```bash
./manual/server.sh sql 1
```

```sql
SELECT COUNT(*) FROM vdbbench;
SELECT COUNT(*) FROM VDB_FAILBACK_T;
SELECT PRODUCT_VERSION FROM V$VERSION;
```

장비 사양 기록 확인:

```bash
./manual/avt.sh sysinfo
```

## 8. 스크립트를 쓰지 않고 손으로 설치하는 경우

`manual/` 스크립트가 하는 일을 손으로 하려면 다음과 같습니다 (Altibase 를 띄우는 장비 기준).

```bash
mkdir -p $HOME/altivector && tar xzf dist/altivector-linux-x86_64.tar.gz -C $HOME/altivector --strip-components=1
```

```bash
export ALTIBASE_HOME=$HOME/altivector/altibase_home
export ALTIBASE_PORT_NO=21121
export ALTIBASE_REPLICATION_PORT_NO=31121
export ALTIBASE_MEM_MAX_DB_SIZE=20G
export ALTIBASE_BUFFER_AREA_SIZE=2G
export ALTIBASE_NLS_USE=UTF8
export PATH=${ALTIBASE_HOME}/bin:${PATH}
export LD_LIBRARY_PATH=${ALTIBASE_HOME}/lib:${LD_LIBRARY_PATH}
export LANG=en_US.UTF-8
```

```bash
cp $ALTIBASE_HOME/conf/altibase.properties.release $ALTIBASE_HOME/conf/altibase.properties
```

```bash
server create UTF8 UTF8
```

```bash
server start
```

VectorDBBench:

```bash
git clone https://github.com/hesslee/VectorDBBench.git
```

```bash
cd VectorDBBench && python3.11 -m venv .venv && source .venv/bin/activate && pip install -e ".[altibase]"
```

(`pip install -e ".[altibase]"` 가 `pyproject.toml` 의 `altibase = ["pyodbc"]` 항목까지 함께 설치합니다.
Python 3.11 이상이 필요합니다. unixODBC 가 설치되어 있어야 하고 `libodbcinst.so` 링크가 필요합니다 → `manual/01_prereq.sh` 참고.)

## 9. 정리

두 장비에서 각각:

```bash
./manual/server.sh stop
```

```bash
rm -rf $HOME/altivector work
```

(`results/` 는 지우지 않았습니다. 필요하면 따로 보관하세요.)

## 10. 문제 해결

| 증상 | 확인 / 조치 |
|---|---|
| `01_prereq.sh` 가 `CPU 가 avx2 명령을 지원하지 않습니다` (또는 `fma`) 로 중단 | 그 장비의 CPU 로는 Altibase(altivector) 서버를 띄울 수 없습니다. AVX2·FMA 를 지원하는 장비를 쓰세요 ([2장](#2-준비-사항)). 가상머신이면 CPU 명령어를 가리지 않도록 설정 |
| Altibase 가 시작하지 않고 AVX2 또는 FMA 관련 메시지를 냄 | 위와 같음 |
| `Altibase 패키지를 구하지 못했습니다` | [2장](#altibase-패키지를-구하는-방법) 의 방법으로 `dist/altivector-linux-x86_64.tar.gz` 준비 |
| `libodbcinst.so: cannot open shared object file` | `./manual/01_prereq.sh` 를 실행했는지 확인 (링크 생성) |
| `[instance 1] 기동 실패` | `$HOME/altivector/altibase_home/trc/altibase_boot.log` 확인. 메모리 부족이면 `DB_MEM_MAX_DB_SIZE` 를 줄이고 다시 `03_install_server.sh` |
| 포트 21121/31121 이 사용 중 | `ss -ltnp \| grep -E '21121\|31121'` 로 점유 프로세스 확인 후 종료 |
| 장비 2 에서 `[check] 접속 실패` | `ALTIBASE_HOST`, 장비 1 의 방화벽(21121), 장비 1 에서 `./manual/server.sh status` 확인 |
| 이중화 테스트에서 대기 노드에 접속하지 못함 | 장비 2 에서 [5.3](#53-장비-2-이중화-대기-노드-준비)을 했는지, `./manual/server.sh status`, 장비 2 의 방화벽(21121, 31121) 확인 |
| `repl-sync` 중단 후 장비 1 의 Altibase 가 안 올라옴 | 장비 2 의 Altibase 가 떠 있는지 확인(`./manual/server.sh start`)한 뒤 장비 1 에서 `./manual/server.sh start`. (동기 복제가 남아 있으면 상대 노드가 떠 있어야 기동이 끝납니다) |
| `uv` 설치가 막힘 (사내망 등) | Python 3.11 을 직접 설치한 뒤 [8장](#8-스크립트를-쓰지-않고-손으로-설치하는-경우) 의 venv 방식으로 설치하고, `export AVT_VENV=/그/venv/경로` 후 `./manual/avt.sh` 사용 |
