# 관리자(hesslee) 가 직접 해야 하는 작업

이 문서는 **심사기관용이 아니라 저장소 관리자용**입니다.
테스트 키트 자체는 만들어져 있고 로컬에서 동작을 확인했지만, 아래 작업은 계정 권한·공개 여부 결정이 필요해서 직접 해야 합니다.

- 위에서부터 순서대로 진행하면 됩니다.
- 명령은 한 줄씩 복사해서 실행하면 되도록 적었습니다. `PowerShell` 이라고 적힌 것은 Windows PowerShell 에서 실행합니다.
- 끝난 항목은 `[ ]` 를 `[x]` 로 바꿔 가며 표시하세요.

| 단계 | 작업 | 필수 여부 |
|---|---|---|
| [1](#1-altivector-docker-이미지를-docker-hub-에-올리기) | altivector Docker 이미지를 Docker Hub 에 public 으로 올리기 | **필수** |
| [2](#2-테스트-파라미터-확정) | 테스트 파라미터 확정 (`config/test.env.example`) | **필수** (값 확인) |
| [3](#3-이-저장소-commit--push) | 이 저장소 commit / push, 공개 설정 | **필수** |
| [4](#4-수동-설치용-패키지를-github-release-에-올리기) | 수동 설치용 패키지를 GitHub Release 에 올리기 | 권장 |
| [5](#5-vectordbbench-버전-고정) | VectorDBBench 버전 고정 (tag) | 권장 |
| [6](#6-공식-사양-장비에서-전체-테스트-1회-수행) | 공식 사양 장비에서 전체 테스트 1회 수행 | **필수** |
| [7](#7-vectordbbench-에서-발견한-문제-수정은-선택) | VectorDBBench 에서 발견한 문제 3건 (수정은 선택) | 선택 |
| [8](#8-내가-확인한-것과-확인하지-못한-것) | 확인한 것 / 확인하지 못한 것 목록 | 참고 |

---

## 1. altivector Docker 이미지를 Docker Hub 에 올리기

심사기관은 비공개 저장소(`hesslee/altivector`)에 접근할 수 없으므로, 빌드된 이미지를 Docker Hub 에 public 으로 올려야 합니다.
이 테스트 키트는 `hesslee/altivector:latest` 를 내려받도록 되어 있습니다.

### 1.1 올릴 이미지: `altivector:release` (배포용)

altivector 저장소에는 이미지가 두 가지 있습니다.

| 이미지 | 만드는 파일 | 용도 |
|---|---|---|
| `altivector:dev` | `docker/Dockerfile` | 개발·디버깅용. 심볼이 남아 있고 엔진 정적 라이브러리(`lib/*.a`), `test/`, python3 포함. **공개하지 않습니다** |
| `altivector:release` | `docker/Dockerfile.release` | 배포용. `altivector:dev` 의 `altibase_home` 을 다시 포장한 것. **Docker Hub 에는 이것을 올립니다** |

`altivector:release` 의 내용 (2026-12-22 에 이 PC 에서 빌드해 확인, 464 MB):

- 릴리즈 모드 빌드입니다. `altibase -v` 에 `...-release-GCC11.4.0` 로 표시됩니다.
  (`docker/Dockerfile` 이 `./configure --with-build_mode=release` 로 빌드합니다. `--enable-product` 를 주지 않으면 기본값이 `hdb` 입니다.)
  릴리즈 모드가 아닌 이미지로 `Dockerfile.release` 를 빌드하면 빌드가 실패하도록 되어 있습니다.
- 실행에 필요한 라이브러리만 설치되어 있습니다 (`libncurses5`, `unixodbc`, `locales`, `procps`). 컴파일러, python3, `test/` 는 없습니다.
- 실행 파일과 공유 라이브러리의 심볼 테이블·디버그 정보를 제거했습니다 (`bin/altibase` 의 C++ 심볼 19,138개 → 4개).
  비정상 종료 시의 콜스택 분석은 그대로 됩니다: 서버는 주소만 기록하고 `dumptrc -c` 가 자기 안에 내장된 함수 이름 표로 풀어 주기 때문입니다
  (두 이미지에서 서버에 SIGABRT 를 보내 같은 결과가 나오는 것을 확인). 같은 이유로 서버의 함수 이름은 `bin/dumptrc` 안에 남아 있습니다.
- 실행에 필요 없는 `lib/*.a`, `lib/*.o`, `bin/altibase.map`, `include/`, `sample/`, `altiMon` 을 뺐습니다.
- OpenSSL 1.0.2 라이브러리를 뺐습니다 (지원 종료된 버전, SSL 접속을 쓸 때만 필요). 이 이미지에서는 SSL 접속을 쓸 수 없습니다.
- 소스코드는 들어 있지 않습니다. 다만 추적 메시지용 소스 파일 경로 문자열(`/src/src/sm/...cpp` 형태, 약 1,400개)은 프로그램 본문의 일부라서 남아 있습니다.

`altivector:dev` 는 그대로 두었습니다 (2026-10-04 16:11:44 빌드, 749 MB). 이 이미지는 altivector 저장소의 마지막 commit `a5895da` 와
같은 소스로 빌드된 것임을 확인했습니다 (작업 폴더에 변경이 없는 상태에서 다시 빌드했을 때 모든 단계가 `CACHED`).

- [x] `altivector:release` 빌드 (이 PC 에 만들어 두었습니다).
- [ ] altivector 소스를 바꿨거나 다른 PC 에서 작업한다면 다시 빌드합니다. PowerShell:

```powershell
cd C:\Users\ALTIBASE\Downloads\altivector
```

```powershell
docker build -f docker/Dockerfile -t altivector:dev .
```

```powershell
docker build -f docker/Dockerfile.release -t altivector:release docker
```

- [x] altivector 저장소에 `docker/Dockerfile.release` 추가, `docker/README.md` 수정 — commit `43a5f8c` 로 `master` 에 push 했습니다.

### 1.2 Docker Hub 로그인

- [ ] PowerShell (브라우저 인증 또는 계정/토큰 입력):

```powershell
docker login -u hesslee
```

### 1.3 태그 붙이기

버전 태그(`1.0.0`)와 `latest` 두 개를 붙입니다. 버전 태그는 "심사 때 쓴 이미지"를 나중에도 정확히 가리킬 수 있게 하기 위함입니다.

- [ ] PowerShell:

```powershell
docker tag altivector:release hesslee/altivector:1.0.0
```

```powershell
docker tag altivector:release hesslee/altivector:latest
```

### 1.4 올리기

- [ ] PowerShell:

```powershell
docker push hesslee/altivector:1.0.0
```

```powershell
docker push hesslee/altivector:latest
```

### 1.5 public 으로 설정

Docker Hub 는 처음 push 한 저장소를 계정 기본 설정에 따라 private 으로 만들 수 있습니다.

- [ ] 웹 브라우저에서 https://hub.docker.com/repository/docker/hesslee/altivector/settings 를 열고
  **Visibility settings → Make public** 을 눌러 public 으로 바꿉니다.

### 1.6 로그인하지 않은 상태에서 받아지는지 확인

- [ ] PowerShell:

```powershell
docker logout
```

```powershell
docker pull hesslee/altivector:1.0.0
```

`Status: Image is up to date` 또는 `Downloaded newer image` 가 나오면 됩니다. `pull access denied` 가 나오면 1.5 가 안 된 것입니다.

### 1.7 (권장) 테스트 키트가 버전 태그를 쓰도록 고정

`latest` 는 나중에 이미지를 다시 올리면 내용이 바뀝니다. 심사용으로는 버전 태그로 고정하는 것을 권합니다.

- [ ] `config/test.env.example` 에서 다음 줄을 찾아

```
ALTIVECTOR_IMAGE=hesslee/altivector:latest
```

다음과 같이 바꿉니다.

```
ALTIVECTOR_IMAGE=hesslee/altivector:1.0.0
```

> 이미지 안에는 Altibase 서버 실행 파일, isql, ODBC 드라이버, `test/` 폴더가 들어 있습니다(소스 코드는 없음).
> 공개해도 되는 범위인지는 직접 판단해 주세요.

---

## 2. 테스트 파라미터 확정

`config/test.env.example` 의 기본값 가운데 아래 항목은 제가 **임의로 정한 값**입니다. 평가 계획서와 그동안의 튜닝 결과에 맞게 확인하고, 다르면 고쳐 주세요.

| 항목 | 현재 기본값 | 확인할 점 |
|---|---|---|
| `HNSW_M`, `HNSW_EF_CONSTRUCTION`, `HNSW_EF_SEARCH` | `16`, `200`, `100` | 그동안 Recall 95 % / Latency 10 ms 를 만족시킨 값으로 맞출 것. **제가 Cohere 1M 으로 검증하지 못했습니다.** |
| `HNSW_PARALLEL` | (비어 있음) | 인덱스 생성 병렬도를 지정해 왔다면 그 값 |
| `DB_MEM_MAX_DB_SIZE`, `DB_BUFFER_AREA_SIZE` | `20G`, `2G` | 정리해 주신 수동 설치 메모의 값을 그대로 썼습니다 |
| `SEARCH_NUM_CONCURRENCY` | `1,5,10,20,30,40,60,80` | VectorDBBench 기본값. 지표 판정에는 쓰이지 않고(직렬 검색 값 사용) 참고용 최대 QPS 에만 영향. 줄이면 회차당 시간이 줄어듦 |
| `STREAM_CONCURRENCIES` | `5,10` | VectorDBBench 스트리밍 케이스 기본값. QPS 는 이 중 최댓값이므로 **306 QPS 달성 여부에 직접 영향**. 평소 측정하던 동시 접속 수로 맞출 것 |
| `STREAM_SEARCH_STAGES` | `0.5,0.8` | VectorDBBench 기본값 |
| `STREAM_PRECREATE_INDEX` | `1` | 삽입 전에 빈 HNSW 인덱스를 만들어 둠 (`--create-index-before-load`). `0` 이면 인덱스 없이 삽입하며 검색(전수 검색) → 7.3 참고 |
| `STREAM_OPTIMIZE_AFTER_WRITE` | `0` | 삽입 완료 후 인덱스 재생성 + 재측정 생략(시간 절약). 지표는 "삽입 중" QPS 이므로 판정과 무관 |
| `REPL_LAG_DIM`, `REPL_SYNC_DIM` | `128`, `128` | 테스트 프로그램의 기본값. 측정방법이 "상동(768차원)" 이므로 **768 로 해야 하는지** 판단 필요 |
| `REPL_SYNC_LOADERS` × `REPL_SYNC_RATE_PER_LOADER` | `10` × `50` = 500 row/s | 테스트 프로그램 기본값은 10 × 500 (스레드당 500) 입니다. 평가지표 문구("초당 500row")에 맞춰 합계 500 으로 낮췄습니다. 로컬 확인 시 실제 약 460 row/s |

판정 방식도 제가 정한 것이니 확인해 주세요 (자세한 설명은 [RESULTS_GUIDE.md](RESULTS_GUIDE.md)).

| 지표 | 제가 정한 판정값 | 다른 선택지 |
|---|---|---|
| 1. Latency | 직렬(단일 접속) 검색의 **평균** 응답 시간의 10회 평균 | P99 를 쓸 수도 있음 (결과표에 함께 표시됨) |
| 3. 스트리밍 QPS | 삽입 중 측정 단계(50 %, 80 %) 각각의 10회 평균 가운데 **낮은 쪽** | 두 단계의 평균 (`summary.json` 의 `avg_qps_during_insert` 에 계산되어 있음) |
| 4. 일치율 | 두 덤프 파일에 동일하게 있는 row 수 ÷ 큰 쪽 row 수, 10회 평균. 합격은 모든 회차 100 % | |

- [ ] 값을 고쳤다면 `config/test.env.example` 저장 (3단계에서 함께 commit)
- [ ] 값이나 판정 방식을 바꾸고 싶은데 스크립트 수정이 필요하면 저에게 알려 주세요.

---

## 3. 이 저장소 commit / push

지금까지 만든 파일은 **commit 하지 않았습니다.** (셸 스크립트의 실행 권한 비트를 기록하느라 `git update-index --chmod=+x` 로
일부 파일이 stage 되어 있는 상태입니다.)

- [ ] PowerShell:

```powershell
cd C:\Users\ALTIBASE\Downloads\altivector-test
```

```powershell
git status
```

`config/test.env`, `results/`, `dist/`, `work/` 는 `.gitignore` 에 들어 있어 목록에 나오지 않아야 합니다.

```powershell
git add -A
```

```powershell
git update-index --chmod=+x avtest.sh bench/avt bench/altibase_instance.sh bench/entrypoint.sh bench/sysinfo.sh manual/01_prereq.sh manual/02_get_package.sh manual/03_install_server.sh manual/04_install_vectordbbench.sh manual/avt.sh manual/env.sh manual/server.sh
```

```powershell
git commit -m "altivector 성능 테스트 키트: Docker/수동 설치, 전체·개별 테스트, 종합 결과표, 사용자 가이드"
```

```powershell
git push origin main
```

- [ ] 저장소가 private 이면 public 으로 바꿉니다: https://github.com/hesslee/altivector-test/settings → 맨 아래
  **Danger Zone → Change repository visibility → Change to public**
- [ ] 이 문서(`docs/MAINTAINER_TODO.md`)는 심사기관에 보일 필요가 없습니다. 모든 작업이 끝나면 지우고 commit 해도 됩니다.

```powershell
git rm docs/MAINTAINER_TODO.md
```

```powershell
git commit -m "관리자용 문서 제거"
```

```powershell
git push origin main
```

---

## 4. 수동 설치용 패키지를 GitHub Release 에 올리기

"수동 설치용 빌드 패키지를 어디에 올릴 것인가"에 대한 제안입니다: **이 저장소(altivector-test)의 GitHub Release 첨부 파일**.

- 저장소가 public 이면 누구나 로그인 없이 `curl` 로 받을 수 있고, 파일 하나당 2 GB 까지 됩니다 (패키지는 약 71 MB).
- 테스트 키트와 같은 곳에 있어서 심사기관이 다른 사이트를 찾아갈 필요가 없습니다.
- 올리지 않아도 수동 설치는 가능합니다. `manual/02_get_package.sh` 는 내려받기에 실패하면 Docker Hub 이미지에서 패키지를 추출합니다
  (말씀하신 "이미지를 받은 뒤 그 안의 패키지를 추출하는 방법". `extract-package` 명령으로 구현되어 있습니다).
  다만 그 경우 수동 설치 장비나 다른 장비에 Docker 가 있어야 합니다.

### 4.1 패키지 만들기

Docker Hub 에 올린 것과 같은 이미지에서 꺼냅니다. 이미 `dist\altivector-linux-x86_64.tar.gz` 가 있습니다
(제가 `altivector:release` 에서 꺼낸 것, 71,158,043 bytes). 1.1 에서 이미지를 다시 빌드했다면 다시 만드세요.

- [ ] (다시 만드는 경우만) `config\test.env` 의 `ALTIVECTOR_IMAGE` 가 올린 이미지를 가리키는지 확인한 뒤 PowerShell:

```powershell
.\avtest.cmd extract-package
```

### 4.2 Release 만들고 파일 올리기

`gh` (GitHub CLI) 가 설치되어 있으면 PowerShell:

- [ ] 

```powershell
gh release create v1.0.0 dist/altivector-linux-x86_64.tar.gz --repo hesslee/altivector-test --title "altivector 1.0.0 (Linux x86_64)" --notes "수동 설치용 Altibase(altivector) 패키지. docs/TEST_GUIDE_MANUAL.md 참고."
```

`gh` 가 없으면 웹에서:

- [ ] https://github.com/hesslee/altivector-test/releases/new 열기
- [ ] **Choose a tag** 에 `v1.0.0` 입력 → *Create new tag* 선택
- [ ] 아래쪽 파일 첨부 영역에 `dist\altivector-linux-x86_64.tar.gz` 끌어다 놓기
- [ ] **Publish release**

> 태그 이름(`v1.0.0`)과 파일 이름(`altivector-linux-x86_64.tar.gz`)은 `config/test.env.example` 의
> `ALTIVECTOR_PACKAGE_URL` 과 일치해야 합니다. 다르게 올렸다면 그 값을 고쳐 주세요.

### 4.3 확인

- [ ] PowerShell (크기가 약 71 MB 로 나오면 정상):

```powershell
curl.exe -sIL https://github.com/hesslee/altivector-test/releases/download/v1.0.0/altivector-linux-x86_64.tar.gz | findstr /i "HTTP content-length"
```

---

## 5. VectorDBBench 버전 고정

벤치 이미지는 빌드할 때마다 `VDBBENCH_REF` (기본 `main`) 가 가리키는 최신 commit 을 받습니다 (수동 설치의 4단계 스크립트도 같음). `main` 에 commit 이 더 쌓이면 심사 시점마다 테스트 프로그램이 달라질 수 있으므로,
심사용 버전에 tag 를 붙이고 그 tag 를 쓰게 하는 것을 권합니다. (사용된 commit 은 어느 경우든 `results/env/*_sysinfo.txt` 에 기록됩니다.)

현재 `main` 의 마지막 commit 은 `33503f2` 입니다. **키트는 이 commit 이후의 VectorDBBench 가 필요합니다**
(스트리밍 옵션은 `f15dfb9`, 이중화 노드별 주소는 `33503f2` 에서 추가. 7장 참고).

- [ ] PowerShell:

```powershell
cd C:\Users\ALTIBASE\Downloads\VectorDBBench
```

```powershell
git tag altivector-test-v1
```

```powershell
git push origin altivector-test-v1
```

- [ ] `altivector-test` 저장소의 `config/test.env.example` 에서

```
VDBBENCH_REF=main
```

을 다음으로 바꾸고 commit / push:

```
VDBBENCH_REF=altivector-test-v1
```

---

## 6. 공식 사양 장비에서 전체 테스트 1회 수행

제가 확인한 것은 이 PC(Windows 11, Docker Desktop, 16 코어, WSL2 메모리 약 15 GB)에서의 **소규모 동작 확인**뿐입니다.
공식 조건(Cohere 1M, 10회 반복, 16 core / 64 GB 장비 2대)의 전체 수행은 심사 전에 반드시 한 번 해 보셔야 합니다.

- [ ] 서버/클라이언트 장비(Ubuntu, Docker 설치)를 준비하고 [TEST_GUIDE_DOCKER.md](TEST_GUIDE_DOCKER.md) 대로 진행
- [ ] 구성 B (장비마다 따로 실행) 또는 구성 C (ssh 원격) 가운데 심사 때 쓸 방식으로 수행
- [ ] `NETWORK_MODE=host` 로 수행 (Linux 에서 권장한 설정인데 제가 확인하지 못했습니다)
- [ ] 수동 설치 방식([TEST_GUIDE_MANUAL.md](TEST_GUIDE_MANUAL.md))도 실제 Ubuntu 장비에서 한 번 수행
- [ ] 수행 후 확인할 것
  - 5개 지표가 모두 `합격` 으로 나오는가
  - `TEST_GUIDE_DOCKER.md` 6장의 **소요 시간 표** — 지금 값은 제가 계산으로 추정한 것입니다. 실제 걸린 시간으로 고쳐 주세요
  - `TEST_GUIDE_DOCKER.md` 6장의 결과표 예시 숫자 — 모양만 보여 주는 가짜 숫자입니다. 원하면 실제 결과로 바꿔 주세요
  - 스트리밍 테스트에서 단계별 동시 검색 시간이 충분했는가 (`console.log` 에 `Skip concurrent tests` 경고가 없어야 함)

문제가 생기면 `results/` 폴더(또는 해당 `console.log`)와 함께 알려 주세요.

---

## 7. VectorDBBench 에서 발견한 문제 (수정 완료)

테스트 키트를 만들면서 `hesslee/VectorDBBench` 에서 발견한 문제 3건은 commit `f15dfb9` (2026-12-22, `main` 에 push 됨)에서 고쳤습니다.
키트에 있던 우회 코드도 모두 걷어 냈고, 이제 키트는 VectorDBBench 의 표준 명령과 옵션만 씁니다.

| 문제 | VectorDBBench 에서 고친 내용 | 키트에서 걷어 낸 우회 |
|---|---|---|
| 7.1 `--tablespace` 를 주지 않으면 `Empty field(s): tablespace` 오류로 종료 | `AltibaseConfig` 에서 `tablespace` 를 빈 값 허용 목록에 추가 | 항상 `--tablespace SYS_TBS_MEM_DATA` 를 넘기던 것. `DB_TABLESPACE` 기본값은 이제 비어 있음 |
| 7.2 `tests/altibase_failback_sync.py` 의 설치 경로가 개발 장비 경로로 고정 | 경로·포트를 환경변수(`ALTIBASE_HOME`, `ALTIBASE_HOME2`, `ALTIBASE_PORT_NO` 등)에서 읽음. 개인 경로 기본값은 삭제, 경로가 틀리면 안내 후 종료 | 프로그램을 불러와 `INST` 값을 바꿔 치던 것. 이제 `python tests/…` 를 그대로 실행 |
| 7.3 스트리밍 케이스: 명령행으로 데이터셋 등을 고를 수 없고, 인덱스 없이 검색 | `--streaming-insert-rate` 등 스트리밍 옵션 추가(모든 DB 공통), Altibase 에 `--create-index-before-load` / `--create-index-after-load` 추가 | 케이스 설정을 끼워 넣고 `optimize()` 를 가로채던 것 |

알아 둘 점:

- 스트리밍 옵션을 주지 않으면 VectorDBBench 는 예전과 똑같이 동작합니다 (Cohere 100K, 초당 500 row).
- Altibase 는 스트리밍 케이스에서 따로 지정하지 않아도 "삽입 전에 인덱스 생성"이 기본입니다. 그 밖의 케이스는 예전대로 적재 후 생성입니다.
- 개발 장비에서 `ALTIBASE_HOME` 없이 `tests/altibase_failback_sync.py` 를 실행하면 이제 설정하라는 안내와 함께 종료합니다.
- **확인 부탁**: 그동안 306 QPS 를 어떤 방식(데이터셋, 인덱스 생성 시점, 동시 접속 수)으로 측정해 오셨는지와 지금 방식
  (Cohere 1M, 삽입 전 인덱스 생성, 동시 접속 5·10)이 같은지 확인해 주세요. 다르면 `config/test.env` 의 `STREAM_*` 값으로 맞출 수 있습니다.

### 7.4 이중화 테스트를 노드마다 서버(컨테이너) 하나로

- 이중화 테스트(지표 4, 5)는 이제 노드 하나가 "Altibase 1개"입니다.
  - Docker, 서버 1대: 서버 장비에 컨테이너 2개 (`avt-repl1` 마스터, `avt-repl2` 대기)
  - Docker, 서버 2대: 서버마다 컨테이너 1개 (`REPL_MASTER_ADDR`, `REPL_STANDBY_ADDR` 설정)
  - 수동 설치, 서버 2대: 서버마다 Altibase 1개 (같은 두 설정). 서버 1대면 예전처럼 인스턴스 2개
- 이를 위해 VectorDBBench 의 두 테스트(`tests/altibase_failback_sync.py`, `tests/altibase_async_repl_timing.py`)가
  노드별 주소(`ALTIBASE_MASTER_HOST`, `ALTIBASE_STANDBY_HOST`, `ALTIBASE_MASTER_REPL_HOST`, `ALTIBASE_STANDBY_REPL_HOST`)를
  받도록 고쳤습니다 (commit `33503f2`, `main` 에 push 됨). 주소를 주지 않으면 예전처럼 한 장비의 두 인스턴스로 동작합니다.
- 확인한 것: Docker 서버 1대(컨테이너 2개), Docker 에서 서로 다른 네트워크·공개 포트를 거치는 2대 흉내,
  수동 설치 2대 흉내(우분투 컨테이너 2개), 수동 설치 1대(인스턴스 2개).
- 2026-12-24 추가 확인: 실제 장비 2대(Rocky Linux 9.7, 이 PC 에서 ssh 로 조작)에서 `STANDBY_DOCKER_HOST=ssh://…` 로
  이중화 노드를 두 장비에 나눠 `test all` 통과 (소규모 설정. 대기 쪽 장비는 firewalld 가 켜진 상태 그대로).
- 2026-12-24~25 추가 확인: `NETWORK_MODE=host` 의 2대 구성, `LOCAL_ROLE=standby` 로 대기 서버에서 따로 띄우는 경로,
  수동 설치에서 클라이언트 장비를 대기 서버로 다시 쓰는 절차를 실제 장비에서 모두 통과 (8장 "실제 장비에서 확인한 것").
- **확인하지 못한 것: 공식 조건(10회 반복, 스트리밍 100만 건) 측정.**

---

## 8. 내가 확인한 것과 확인하지 못한 것

### 확인한 것 (이 PC, Windows 11 + Docker Desktop, 서버 이미지 `altivector:release`)

| 항목 | 결과 |
|---|---|
| 벤치 이미지 빌드 (`build`) | 성공 |
| `test repl-lag` (2회) | 성공. 평균 복제 지연 0.006초 |
| `test repl-sync` (2회, 10×50 row/s) | 성공. 2회 모두 100 % 일치 (4,700 / 3,600 row) |
| `test search` (OpenAI 50K 1536차원, 2회) | 성공. Recall@10 0.9939, 평균 Latency 4.05 ms |
| `test streaming` (OpenAI 50K, 초당 100 row 삽입, 1회) | 성공. 삽입 중 QPS: 50 % 시점 1,631.6 / 80 % 시점 1,536.3. 삽입 전 빈 인덱스 생성 확인 |
| `report`, `collect` (bash, PowerShell 양쪽) | 성공. `results/REPORT.md`, `REPORT.html`, `report.json` 생성, 소규모 설정에서 5개 지표 모두 `합격` 표시 |
| `LOCAL_ROLE=server` / `client` 의 차단 동작 | 확인 (다른 역할의 테스트를 실행하면 안내 메시지와 함께 중단) |
| `extract-package` | 성공. 약 71 MB (`altivector:release` 기준, bash·PowerShell 실행기 모두) |
| Windows 실행기 `avtest.cmd` / `avtest.ps1` | `help`, `config`, `status`, `extract-package` 확인 (한글 출력 정상) |
| Git Bash 에서 `avtest.sh` | `config`, `build`, `test …` 확인 |
| 수동 설치 스크립트 (`manual/01`~`04`, `avt.sh`, `server.sh`) | 아무것도 없는 `ubuntu:22.04`, `ubuntu:24.04` 컨테이너에서 일반 사용자(sudo)로 수행 성공: 패키지 설치 → 인스턴스 2개 기동 → VectorDBBench 설치 → `check` → `repl-lag` (22.04 는 `repl-sync`, `report` 까지) |

### 확인하지 못한 것

| 항목 | 이유 |
|---|---|
| 공식 조건 그대로의 수행 (10회 반복, 스트리밍 Cohere 100만 건) | 소요 시간. 검색은 Cohere 100만 건 3회, 스트리밍은 Cohere 10만 건까지만 확인 (아래 "실제 장비에서 확인한 것") |
| 목표치 달성 여부의 공식 수치 | 위와 같음. 아래 결과는 공유 장비에서 줄인 조건으로 잰 값 |
| 실제 Ubuntu 장비(22.04 / 24.04 / 26.04)에서의 수행 | 실제 장비는 Rocky Linux 9.7 만 확인. Ubuntu 는 컨테이너에서 설치 스크립트와 수동 설치만 확인 |
| Docker Hub 의 `hesslee/altivector` 로 `pull` | 아직 이미지가 올라가 있지 않음 (1단계) |
| GitHub Release 에서 패키지 내려받기 | 아직 Release 없음 (4단계) |
### 실제 장비에서 확인한 것 (2026-12-24~25, Rocky Linux 9.7, 12코어)

저장소 받기부터 Docker 설치(`tools/install_docker_rocky.sh`), `doctor`, `pull`, `build`, 테스트, `report`, 정리까지 안내서 순서대로 수행했습니다.
모든 시나리오에서 5개 지표가 `합격` 으로 나왔습니다. 장비는 다른 사용자의 Altibase 가 함께 떠 있는 공유 장비입니다.

| 회차 | 장비 | 조건 | 시나리오 수 |
|---|---|---|---|
| 1차 | 메모리 30 GB + 15 GB (대기 쪽은 firewalld 켜짐) | OpenAI 5만 건, 2회, 스트리밍 초당 100 row | 11 |
| 2차 | 메모리 30 GB + 46 GB, 역할을 바꿔 양방향 | 검색 Cohere 100만 건 3회, 스트리밍 Cohere 10만 건·초당 500 row 1회 | 26 |

2차에서 돌린 조합과 측정값 범위입니다.

| 조합 | 수 | 응답 속도 | Recall@10 | 스트리밍 | 복제 지연 |
|---|---|---|---|---|---|
| Docker 장비 1대 (bridge, host × 두 장비) | 4 | 1.10~1.30 ms | 97.70~97.86 % | 2,117~2,372 QPS | 0.003~0.007 초 |
| Docker 구성 B (bridge, host × 이중화 1대·2대 × 양방향) | 8 | 1.57~1.67 ms | 97.59~97.91 % | 2,260~2,393 QPS | 0.005~0.009 초 |
| Docker 구성 C, Windows PC 에서 ssh 로 조작 (같은 조합) | 8 | 1.57~1.67 ms | 97.60~98.01 % | 2,269~2,439 QPS | 0.004~0.009 초 |
| 수동 설치 (1대 × 두 장비, 2대와 이중화 2대 × 양방향) | 6 | 1.10~1.63 ms | 97.72~97.77 % | 2,157~2,394 QPS | 0.006~0.011 초 |

- Failover 후 일치율은 모든 시나리오에서 100 % 였습니다.
- 구성 B 에서 이중화 2대는 대기 서버에서 `LOCAL_ROLE=standby` 로 따로 띄웠고, 구성 C 에서는 `STANDBY_DOCKER_HOST=ssh://…` 를 썼습니다.
- 이중화 2대 조합의 검색·스트리밍 값은 같은 방향의 이중화 1대 조합 결과를 그대로 쓰고, 이중화 테스트와 `report` 만 다시 돌렸습니다.
- 서버 → 클라이언트 결과 복사는 안내서의 `scp` 대신 조작용 PC 를 거쳐 했습니다 (두 장비 사이에 ssh 키가 없음).
- Windows 실행기 `avtest.cmd` 로는 `status`, `test repl-lag`, 파이프 입력 `sql db`, `report` 를 확인했습니다 (1차).
- firewalld 가 켜진 장비에서는 host 방식과 수동 설치에 쓰는 포트(21121, 31121, 21132, 31132/tcp)를 열어야 했습니다 (안내서 2.3절).

### 참고: 소규모 확인 때의 결과표 (공식 수치 아님)

데이터셋 OpenAI 50K(1536차원), 반복 2회(스트리밍 1회, 초당 100 row), Windows Docker Desktop 에서 서버와 클라이언트를 한 PC 에 띄운 결과입니다.
흐름이 끝까지 도는지 본 것이며 **평가지표 달성의 근거로 쓸 수 없습니다.**

| 지표 | 측정값 | 유효 수행 횟수 |
|---|---|---|
| 1. Latency (직렬 검색 평균) | 4.15 ms | 2/2 |
| 2. Recall@10 | 99.47 % | 2/2 |
| 3. 스트리밍 QPS (삽입 중 최솟값) | 1,263.4 QPS | 1/1 |
| 4. Failover 후 일치율 | 100 % (2,900 row / 3,700 row) | 2/2 |
| 5. 복제 지연 | 0.008 초 | 2/2 |

### 이 PC 에 남겨 둔 것

| 항목 | 상태 |
|---|---|
| `config\test.env` | 소규모 확인용 값으로 되어 있음 (`ALTIVECTOR_IMAGE=altivector:release`, `REPEAT=2`, OpenAI 50K 등). git 에는 올라가지 않음. 공식 값으로 쓰려면 `Copy-Item config\test.env.example config\test.env -Force` |
| `results\` | 위 소규모 확인의 결과와 원천자료. git 에는 올라가지 않음 |
| `dist\altivector-linux-x86_64.tar.gz` | `altivector:release` 에서 꺼낸 패키지 (4단계에서 사용) |
| Docker 이미지 `altivector-test-bench:local` | 벤치 이미지 (약 3.6 GB) |
| Docker 볼륨 `avtest_avt_dataset` 등 | 내려받은 데이터셋(약 450 MB), DB 데이터, 결과. 지우려면 `.\avtest.cmd clean --all` |
| 컨테이너 | 모두 종료·삭제함 (`avt-db`, `avt-repl`, `avt-bench`, 수동 설치 확인용 컨테이너) |
