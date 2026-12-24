# Docker 없이 Linux 에 직접 설치해서 테스트하기

Docker 를 쓰지 않고 Linux 장비(Ubuntu, Rocky Linux)에 altivector(Altibase) 와 VectorDBBench 를 직접 설치해서 테스트하는 방법입니다.
테스트 스크립트(`bench/`)는 Docker 방식과 **같은 것**을 쓰므로 결과 형식과 종합 결과표도 같습니다.

## 목차

1. [전체 구성](#1-전체-구성)
2. [준비 사항](#2-준비-사항)
3. [설치 (서버 장비)](#3-설치-서버-장비)
4. [설치 (클라이언트 장비)](#4-설치-클라이언트-장비)
5. [테스트 실행](#5-테스트-실행)
6. [개별 테스트와 원천자료](#6-개별-테스트와-원천자료)
7. [서버 관리와 직접 확인](#7-서버-관리와-직접-확인)
8. [스크립트를 쓰지 않고 손으로 설치하는 경우](#8-스크립트를-쓰지-않고-손으로-설치하는-경우)
9. [정리](#9-정리)
10. [문제 해결](#10-문제-해결)

---

## 1. 전체 구성

```
   클라이언트 장비                              서버 장비
 ┌───────────────────────┐             ┌───────────────────────────────────────────┐
 │ VectorDBBench         │ ODBC :21121 │ Altibase 1번 인스턴스  포트 21121 / 31121  │
 │  + Altibase ODBC 드라이버│ ──────────>│   (벤치마크 DB, 이중화 마스터)             │
 │  검색 / 스트리밍 테스트 │             │ Altibase 2번 인스턴스  포트 21122 / 31122  │
 └───────────────────────┘             │   (이중화 대기)                            │
                                       │ VectorDBBench (이중화 테스트 프로그램 실행) │
                                       └───────────────────────────────────────────┘
```

| 장비 | 설치하는 것 | 실행하는 테스트 |
|---|---|---|
| 서버 | Altibase 패키지, 인스턴스 2개, VectorDBBench | `repl-lag` (지표 5), `repl-sync` (지표 4) |
| 클라이언트 | Altibase 패키지(ODBC 드라이버용), VectorDBBench. Altibase 인스턴스는 만들지도 띄우지도 않습니다 | `search` (지표 1, 2), `streaming` (지표 3) |

- 검색·스트리밍 테스트(지표 1, 2, 3)는 클라이언트 장비에서 서버 장비의 1번 인스턴스에 접속해 측정합니다.
- 이중화 테스트(지표 4, 5)는 클라이언트 장비를 쓰지 않습니다. 마스터 프로세스를 직접 kill/재기동하므로 **서버 장비에서** 실행합니다.
- Docker 방식과 달리 1번 인스턴스가 벤치마크 DB 와 이중화 마스터를 겸합니다. 그래서 이중화 테스트는 검색·스트리밍 테스트가 끝난 뒤에 실행합니다 ([5.1](#51-순서)).
- 장비가 1대뿐이면 서버 장비 설치(3장)만 하고 모든 테스트를 그 장비에서 실행하면 됩니다
  (`ALTIBASE_HOST` 를 기본값 그대로 두면 `127.0.0.1` 로 접속).

### 이중화 노드를 서버 2대에 나누는 구성

위 그림은 서버 1대에 인스턴스 2개를 두는 구성입니다. 지표 4, 5 를 **서버 2대(마스터 서버, 대기 서버)** 로 측정하려면
두 서버 모두의 `config/test.env` 에 두 서버의 IP 를 적습니다. 가장 정식에 가까운 방식입니다.

```
REPL_MASTER_ADDR=192.168.0.11
REPL_STANDBY_ADDR=192.168.0.12
```

(장비 2대 구성의 예: `192.168.0.11` 은 서버 장비, `192.168.0.12` 는 지표 1, 2, 3 에서 클라이언트였던 장비)

| 장비 | 설치하는 것 | 실행하는 것 |
|---|---|---|
| 마스터 서버 (위의 "서버" 장비) | 3장의 1~4단계. 인스턴스는 1개만 만들어집니다 | `repl-lag`, `repl-sync` |
| 대기 서버 | 3장의 1~3단계 (`04_install_vectordbbench.sh` 는 필요 없음) | 없음 (Altibase 만 떠 있으면 됨) |

- 두 서버 모두 Altibase 는 포트 21121, 복제 포트 31121 을 씁니다.
- 방화벽: 마스터 → 대기 `21121`, `31121` / 대기 → 마스터 `31121` 이 열려 있어야 합니다.
- 테스트는 마스터 서버에서 실행합니다. 대기 서버에는 네트워크로 접속합니다.
- 이중화 테스트에는 클라이언트 장비가 필요 없습니다. 장비가 2대라면 지표 1, 2, 3 을 측정할 때 클라이언트였던 장비를 대기 서버로 쓰면 됩니다
  (그 장비의 `config/test.env` 에도 위 두 주소를 적고 `03_install_server.sh` 만 추가로 실행).

설치 위치 (바꾸려면 스크립트 실행 전에 `export AVT_INSTANCE_BASE=/원하는/경로`):

| 경로 | 내용 |
|---|---|
| `$HOME/altivector/altibase_home` | Altibase 1번 인스턴스 (클라이언트 장비에서는 ODBC 드라이버 용도) |
| `$HOME/altivector/altibase_home2` | Altibase 2번 인스턴스 (서버 장비만) |
| `<저장소>/work/VectorDBBench` | VectorDBBench 소스 |
| `<저장소>/work/venv` | Python 3.11 가상환경 |
| `<저장소>/work/dataset` | 내려받은 데이터셋 |
| `<저장소>/results` | 테스트 결과 |

## 2. 준비 사항

- Ubuntu 22.04 / 24.04 / 26.04 LTS 또는 Rocky Linux 9 (x86_64)
- `sudo` 권한 (운영체제 패키지 설치 때 한 번만 필요)
- 미리 설치되어 있어야 하는 것은 저장소를 받기 위한 git 뿐입니다: `sudo apt-get update && sudo apt-get install -y git` (Rocky Linux: `sudo dnf install -y git`)
  나머지(curl, unixodbc, Python 3.11, VectorDBBench 등)는 `manual/01_prereq.sh` ~ `04_install_vectordbbench.sh` 가 설치합니다.
  `01_prereq.sh` 는 시작할 때 Linux / x86_64 / apt 또는 dnf / sudo 여부를 확인하고, 맞지 않으면 중단합니다.
- 인터넷 접속: GitHub, PyPI, `astral.sh`(Python 설치 도구 uv), `assets.zilliz.com`(데이터셋)
- 공식 측정 조건: 16 core / 64 GB / SSD, 장비 2대 (동일 사양). 테스트에 따라 두 장비의 역할이 달라집니다.
  - 검색·스트리밍 (지표 1, 2, 3): 서버 1대 + 클라이언트 1대
  - 이중화 (지표 4, 5): 이중화 마스터 서버 1대 + 이중화 대기 서버 1대. 클라이언트 장비는 필요 없음
    ([이중화 노드를 서버 2대에 나누는 구성](#이중화-노드를-서버-2대에-나누는-구성))
- 서버 장비 방화벽에서 TCP 21121 을 클라이언트 장비에 열어 둘 것 (이중화를 서버 2대로 할 때의 포트는 위 구성 설명 참고)
  Rocky Linux 는 방화벽(firewalld)이 기본으로 켜져 있습니다: `sudo firewall-cmd --permanent --add-port=21121/tcp && sudo firewall-cmd --reload`

### Altibase 패키지를 구하는 방법

altivector 소스 저장소는 비공개이므로, 빌드된 패키지(`altivector-linux-x86_64.tar.gz`)를 다음 중 하나로 구합니다.
`manual/02_get_package.sh` 가 아래 순서대로 자동으로 시도합니다.

1. `<저장소>/dist/altivector-linux-x86_64.tar.gz` 파일이 이미 있으면 그것을 사용
2. `config/test.env` 의 `ALTIVECTOR_PACKAGE_URL` (GitHub Release) 에서 내려받기
3. 이 장비에 Docker 가 있으면 Docker Hub 의 `hesslee/altivector` 이미지에서 추출

Docker 가 있는 **다른 장비**(Windows 포함)에서 패키지를 꺼내 옮길 수도 있습니다.

```bash
./avtest.sh extract-package
```

(Windows: `.\avtest.cmd extract-package`) → `dist/altivector-linux-x86_64.tar.gz` 가 만들어지면 이 파일을
테스트 장비의 `<저장소>/dist/` 아래로 복사합니다.

## 3. 설치 (서버 장비)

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

`config/test.env` 를 열어 서버 메모리에 맞게 확인합니다 (64 GB 장비 기준 기본값 그대로 사용).

| 항목 | 기본값 | 수동 설치에서의 의미 |
|---|---|---|
| `DB_MEM_MAX_DB_SIZE` | `20G` | 1번 인스턴스의 메모리 DB 최대 크기 |
| `DB_BUFFER_AREA_SIZE` | `2G` | 1번, 2번 인스턴스의 버퍼 크기 |
| `REPL_MEM_MAX_DB_SIZE` | `4G` | 2번 인스턴스의 메모리 DB 최대 크기 |

운영체제 패키지 설치 (sudo):

```bash
./manual/01_prereq.sh
```

Altibase 패키지 받기 + 압축 풀기:

```bash
./manual/02_get_package.sh
```

인스턴스 생성 + 기동 (각각 `server create UTF8 UTF8` 후 `server start`). 서버 1대 구성이면 2개, 서버 2대 구성이면 이 장비에 1개를 만듭니다:

```bash
./manual/03_install_server.sh
```

마지막에 다음과 같이 나오면 정상입니다.

```
[instance 1] 실행 중 (port 21121)
[instance 2] 실행 중 (port 21122)
```

(서버 2대 구성에서는 `[instance 1]` 줄만 나옵니다. 대기 서버에서도 여기까지 똑같이 실행합니다.)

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

## 4. 설치 (클라이언트 장비)

```bash
git clone https://github.com/hesslee/altivector-test.git
```

```bash
cd altivector-test
```

```bash
cp config/test.env.example config/test.env
```

`config/test.env` 에서 `ALTIBASE_HOST` 를 **서버 장비의 IP** 로 바꿉니다. 나머지 테스트 파라미터는 서버 장비와 같은 값으로 둡니다.

```
ALTIBASE_HOST=192.168.0.11
ALTIBASE_PORT=21121
```

```bash
./manual/01_prereq.sh
```

```bash
./manual/02_get_package.sh
```

(클라이언트 장비에서는 `03_install_server.sh` 를 실행하지 않습니다. 패키지는 ODBC 드라이버 때문에 필요합니다.)

```bash
./manual/04_install_vectordbbench.sh
```

서버 접속 확인:

```bash
./manual/avt.sh check
```

## 5. 테스트 실행

### 5.1 순서

| 순서 | 장비 | 명령 | 지표 |
|---|---|---|---|
| 1 | 클라이언트 | `./manual/avt.sh run search` | 1, 2 |
| 2 | 클라이언트 | `./manual/avt.sh run streaming` | 3 |
| 3 | 서버 | `./manual/avt.sh run repl-lag` | 5 |
| 4 | 서버 | `./manual/avt.sh run repl-sync` | 4 |
| 5 | 서버 → 클라이언트 | 결과 폴더 복사 | |
| 6 | 클라이언트 | `./manual/avt.sh report` | 종합 결과표 |

> 이중화 테스트(3, 4)는 **검색/스트리밍 테스트가 모두 끝난 뒤에** 실행하세요.
> 이중화 테스트는 시작할 때 1번 인스턴스의 벤치마크 테이블(`vdbbench`)을 지우고, 진행 중에 1번 인스턴스를 여러 번 kill/재기동합니다.
> (100만 건이 들어 있는 상태로 kill/재기동하면 재기동이 매우 오래 걸리기 때문입니다.)

### 5.2 클라이언트 장비

두 테스트를 이어서 실행 (오래 걸리므로 `nohup` 권장):

```bash
nohup ./manual/avt.sh run client-all > client_all.log 2>&1 &
```

```bash
tail -f client_all.log
```

### 5.3 서버 장비

```bash
./manual/avt.sh run server-all
```

### 5.4 결과를 한곳에 모아 종합 결과표 만들기

서버 장비에서 실행 (`ubuntu@192.168.0.12:altivector-test` 는 클라이언트 장비의 계정, 주소, 저장소 위치):

```bash
scp -r results/repl_lag results/repl_sync results/env ubuntu@192.168.0.12:altivector-test/results/
```

클라이언트 장비에서:

```bash
./manual/avt.sh report
```

결과: `results/REPORT.md`, `results/REPORT.html`, `results/report.json`

장비 1대에서 모두 실행했다면 복사 없이 바로 `./manual/avt.sh report` 를 실행합니다.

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
두 인스턴스의 설치 경로와 포트, 반복 횟수는 환경변수로 넘기며, 실제로 넘긴 값은 `results/repl_*/command.txt` 에 남습니다.

같은 프로그램을 직접 실행할 수도 있습니다. `manual/env.sh` 가 1번 인스턴스 경로를 `ALTIBASE_HOME` 으로 설정하고,
프로그램은 2번 인스턴스를 `${ALTIBASE_HOME}2` 에서 찾습니다.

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

인스턴스 상태 / 기동 / 종료:

```bash
./manual/server.sh status
```

```bash
./manual/server.sh start
```

```bash
./manual/server.sh stop
```

isql 로 직접 접속 (1번: 벤치마크 DB·마스터, 2번: 대기):

```bash
./manual/server.sh sql 1
```

```bash
./manual/server.sh sql 2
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

`manual/` 스크립트가 하는 일을 손으로 하려면 다음과 같습니다 (서버 장비, 1번 인스턴스 기준).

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

2번 인스턴스는 같은 패키지를 `$HOME/altivector/altibase_home2` 에 한 번 더 풀고,
`ALTIBASE_HOME`, `ALTIBASE_PORT_NO=21122`, `ALTIBASE_REPLICATION_PORT_NO=31122` 만 바꿔 같은 순서로 진행합니다.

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
| `Altibase 패키지를 구하지 못했습니다` | [2장](#altibase-패키지를-구하는-방법) 의 방법으로 `dist/altivector-linux-x86_64.tar.gz` 준비 |
| `libodbcinst.so: cannot open shared object file` | `./manual/01_prereq.sh` 를 실행했는지 확인 (링크 생성) |
| `[instance N] 기동 실패` | `$HOME/altivector/altibase_home/trc/altibase_boot.log` 확인. 메모리 부족이면 `DB_MEM_MAX_DB_SIZE` 를 줄이고 다시 `03_install_server.sh` |
| 포트 21121/21122/31121/31122 가 사용 중 | `ss -ltnp \| grep -E '2112[12]\|3112[12]'` 로 점유 프로세스 확인 후 종료 |
| 클라이언트에서 `[check] 접속 실패` | `ALTIBASE_HOST`, 서버 방화벽(21121), 서버에서 `./manual/server.sh status` 확인 |
| `repl-sync` 중단 후 1번 인스턴스가 안 올라옴 | `./manual/server.sh start 2` 로 2번을 먼저 띄운 뒤 `./manual/server.sh start 1`. (동기 복제가 남아 있으면 상대 노드가 떠 있어야 기동이 끝납니다) |
| `uv` 설치가 막힘 (사내망 등) | Python 3.11 을 직접 설치한 뒤 [8장](#8-스크립트를-쓰지-않고-손으로-설치하는-경우) 의 venv 방식으로 설치하고, `export AVT_VENV=/그/venv/경로` 후 `./manual/avt.sh` 사용 |
