# 관리자(hesslee) 가 직접 해야 하는 작업

이 문서는 **심사기관용이 아니라 저장소 관리자용**입니다.
테스트 키트는 만들어져 있고 실제 장비에서 동작을 확인했습니다. 아래는 계정 권한이나 결정이 필요해서 직접 해야 하는 작업입니다.

- 상태는 2026-12-30 기준입니다. **꼭 해야 할 일은 남아 있지 않습니다.** 외부 테스트 직전에 볼 것은 아래 "외부 테스트 직전에" 를 참고하세요.
- 명령은 한 줄씩 복사해서 실행하면 되도록 적었습니다. `PowerShell` 이라고 적힌 것은 Windows PowerShell 에서 실행합니다.
- 끝난 항목은 `[ ]` 를 `[x]` 로 바꿔 가며 표시하세요.

| 단계 | 작업 | 필수 여부 | 상태 |
|---|---|---|---|
| [0](#0-새-소스로-다시-만든-이미지와-패키지로-교체-2026-12-29) | 새 소스로 다시 만든 이미지와 패키지로 교체 | **필수** | 완료 (2026-12-29. Docker Hub 의 두 태그와 Release 첨부 파일이 새것임을 확인) |
| [1](#1-altivector-docker-이미지를-docker-hub-에-올리기) | altivector Docker 이미지를 Docker Hub 에 public 으로 올리기 | **필수** | 완료 (0단계에서 새 이미지로 교체). 1.7절(버전 태그 고정)은 하지 않기로 함 |
| [2](#2-테스트-파라미터-확정) | 테스트 파라미터와 판정 방식 확정 (`config/test.env.example`) | **필수** (값 확인) | 완료 (2026-12-29 확정) |
| [3](#3-이-저장소-commit--push) | 이 저장소 commit / push, 공개 설정 | **필수** | 완료 |
| [4](#4-수동-설치용-패키지를-github-release-에-올리기) | 수동 설치용 패키지를 GitHub Release 에 올리기 | 권장 | 완료 (0단계에서 새 패키지로 교체) |
| [5](#5-vectordbbench-버전-고정) | VectorDBBench 버전 고정 (tag) | 선택 | 하지 않기로 함 (`main` 그대로 사용) |
| [6](#6-공식-사양-장비에서-전체-테스트-1회-수행) | 공식 사양 장비에서 전체 테스트 1회 수행 | 선택 | 12코어 장비의 결과로 갈음 (2026-12-29 결정) |
| [7](#7-vectordbbench-에서-발견한-문제-수정-완료) | VectorDBBench 에서 발견한 문제와 고친 내용 | 참고 | 수정 완료 |
| [8](#8-내가-확인한-것과-확인하지-못한-것) | 확인한 것 / 확인하지 못한 것 목록 | 참고 | |

### 외부 테스트 직전에

2026-12-29 에 다음과 같이 정했습니다. 외부 테스트 전까지 서버와 테스트 프로그램을 더 고칠 수 있어서, 버전을 지금 고정하지 않습니다.

- **이미지와 패키지는 계속 `1.0.0` 이름으로 덮어씁니다** (1.7절의 태그 고정은 하지 않음). 키트는 `hesslee/altivector:latest` 를 받습니다.
  이미지를 다시 올릴 때는 `1.0.0` 과 `latest` 를 **둘 다** push 하고, Release 의 패키지도 같은 이미지에서 꺼낸 것으로 함께 바꿉니다 (0단계의 명령 그대로).
- **VectorDBBench 는 `main` 을 그대로 씁니다** (5단계의 tag 는 붙이지 않음). 실제로 쓰인 commit 은 `results/env/*_sysinfo.txt` 에 남습니다.
- **공식 사양(16 core) 장비에서의 수행은 생략합니다** (6단계). 사양이 더 낮은 12코어 공유 장비에서 5개 지표가 모두 기준을 만족했기 때문입니다.

이렇게 두었을 때 외부 테스트 직전에 지킬 것:

- [ ] 마지막으로 이미지·패키지를 올린 뒤에는 **외부 테스트가 끝날 때까지 Docker Hub 의 이미지, Release 의 패키지, VectorDBBench `main` 을 바꾸지 않습니다.**
  테스트 도중에 바뀌면 장비마다, 날짜마다 다른 것을 받게 됩니다.
- [ ] 마지막으로 올린 것으로 전체 테스트를 한 번 돌려 봅니다 (지금 올라가 있는 새 이미지로는 소규모 전체 테스트와 이중화 10회만 했고, 공식 조건 전체 수행은 예전 이미지로 한 것입니다. 8장).
- [ ] 예전 이미지를 받아 둔 장비에서는 `./avtest.sh pull`, `./avtest.sh build` 를 다시 실행합니다.

---

## 0. 새 소스로 다시 만든 이미지와 패키지로 교체 (2026-12-29)

Docker Hub 와 Release 에 올라가 있는 1.0.0 은 altivector `a5895da`(2026-10-04) 소스로 만든 것입니다.
그 뒤 결함 수정(`9602578`)과 사용자 매뉴얼 정리(`4c8585e`)가 들어갔고, [VECTOR_USER_MANUAL.md](VECTOR_USER_MANUAL.md) 는 새 소스 기준입니다.
예를 들어 AVX2·FMA 를 지원하지 않는 CPU 에서 메시지를 내고 종료하는 검사는 `9602578` 에서 들어갔습니다.
그래서 **같은 버전 이름(1.0.0)으로** 이미지와 패키지를 새 소스(`4c8585e`)로 다시 만들어 두었습니다. 올리는 일만 남았습니다.

| 만든 것 | 위치 (이 PC) | 내용 |
|---|---|---|
| Docker 이미지 | `hesslee/altivector:1.0.0`, `hesslee/altivector:latest`, `altivector:release` (셋 다 이미지 ID `7839e097565a`, 465 MB) | `altibase -v` 의 빌드 시각 `Dec 29 2026 01:50:03` (UTC), `...-release-GCC11.4.0` |
| 수동 설치용 패키지 | `dist\altivector-linux-x86_64.tar.gz` (71,525,672 bytes) | 위 이미지에서 꺼낸 것. sha256 `61ee1592021b9e97279bac7fd5e3b472944457269854679a24809945d3d641ae` |

- 예전 1.0.0 이미지(ID `4d6a7c7b81b8`)의 태그 세 개는 이 PC 에서 지웠습니다.
- 빌드 방법: `git archive` 로 꺼낸 `4c8585e` 소스를 `docker/Dockerfile` 로 빌드해 `altivector:dev-4c8585e` 를 만들고,
  `docker build --build-arg PACKAGE_IMAGE=altivector:dev-4c8585e -f docker/Dockerfile.release -t altivector:release docker` 로 배포용 이미지를 만들었습니다.
  **`altivector:dev` (2026-10-04 빌드)는 건드리지 않았습니다.**
- 새 이미지에서 확인한 것: 서버 기동, HNSW 인덱스와 KNN 검색, `CAST(vec AS VARBYTE(n))`, 디스크 테이블 인덱스의 `ALTER INDEX ... AGING`.
  CPU 검사 메시지는 AVX2·FMA 가 없는 장비가 없어서 직접 보지 못했습니다.

### 0.1 Docker Hub 의 이미지 교체

- [x] (선택) https://hub.docker.com/repository/docker/hesslee/altivector/tags 에서 예전 `1.0.0`, `latest` 태그 삭제.
  지우지 않고 push 해도 같은 태그가 새 이미지를 가리키게 됩니다.
- [x] PowerShell:

```powershell
docker login -u hesslee
```

```powershell
docker push hesslee/altivector:1.0.0
```

```powershell
docker push hesslee/altivector:latest
```

- [x] 확인 (digest 가 바뀌고, 받은 이미지의 빌드 시각이 `Dec 29 2026` 이면 됨). PowerShell:

```powershell
docker run --rm --entrypoint altibase hesslee/altivector:1.0.0 -v
```

### 0.2 Release 의 패키지 교체

- [x] `gh` 가 있으면 PowerShell (같은 이름의 첨부 파일을 덮어씀):

```powershell
gh release upload v1.0.0 dist/altivector-linux-x86_64.tar.gz --repo hesslee/altivector-test --clobber
```

  `gh` 가 없으면 https://github.com/hesslee/altivector-test/releases/tag/v1.0.0 의 **Edit** 에서 예전 파일을 지우고
  `dist\altivector-linux-x86_64.tar.gz` 를 끌어다 놓은 뒤 **Update release**.
- [x] 확인 (크기가 71525672 로 나오면 됨). PowerShell:

```powershell
curl.exe -sIL https://github.com/hesslee/altivector-test/releases/download/v1.0.0/altivector-linux-x86_64.tar.gz | findstr /i "HTTP content-length"
```

### 0.3 교체한 뒤에 할 일

- [ ] 예전 이미지를 받아 둔 장비에서는 `./avtest.sh pull` 과 `./avtest.sh build` 를 다시 실행해야 새 이미지가 쓰입니다.
  수동 설치 장비는 `$HOME/altivector` 를 지우고 `02_get_package.sh`, `03_install_server.sh` 를 다시 실행합니다.
- [ ] 8장의 측정값(2차 검증, 공식 조건 1회 수행)은 모두 **예전 이미지**로 잰 것입니다. 새 이미지로는 소규모 전체 테스트만 했습니다 (8장).
  공식 조건 수행(6단계)은 새 이미지로 다시 해야 합니다.
- [x] 사용자 매뉴얼은 바이너리 패키지에 넣지 않고 이 저장소의 `docs/VECTOR_USER_MANUAL.md` 에만 둡니다 (2026-12-29 결정).
  altivector 저장소에서 매뉴얼이 바뀌면 이 파일을 다시 복사해야 합니다.

---

## 1. altivector Docker 이미지를 Docker Hub 에 올리기

심사기관은 비공개 저장소(`hesslee/altivector`)에 접근할 수 없으므로, 빌드된 이미지를 Docker Hub 에 public 으로 올려야 합니다.
이 테스트 키트는 `hesslee/altivector:latest` 를 내려받도록 되어 있습니다.

**상태: 1.2 ~ 1.6 완료.** `hesslee/altivector:latest` 와 `:1.0.0` 이 Docker Hub 에 올라가 있고, 실제 장비 두 대에서 로그인 없이 `pull` 되는 것을 확인했습니다 (2026-12-24~25).
아래 절차는 이미지를 다시 올릴 때를 위해 남겨 둡니다. 남은 것은 1.7절입니다.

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

- [x] PowerShell (브라우저 인증 또는 계정/토큰 입력):

```powershell
docker login -u hesslee
```

### 1.3 태그 붙이기

버전 태그(`1.0.0`)와 `latest` 두 개를 붙입니다. 버전 태그는 "심사 때 쓴 이미지"를 나중에도 정확히 가리킬 수 있게 하기 위함입니다.

- [x] PowerShell:

```powershell
docker tag altivector:release hesslee/altivector:1.0.0
```

```powershell
docker tag altivector:release hesslee/altivector:latest
```

### 1.4 올리기

- [x] PowerShell:

```powershell
docker push hesslee/altivector:1.0.0
```

```powershell
docker push hesslee/altivector:latest
```

### 1.5 public 으로 설정

Docker Hub 는 처음 push 한 저장소를 계정 기본 설정에 따라 private 으로 만들 수 있습니다.

- [x] 웹 브라우저에서 https://hub.docker.com/repository/docker/hesslee/altivector/settings 를 열고
  **Visibility settings → Make public** 을 눌러 public 으로 바꿉니다.

### 1.6 로그인하지 않은 상태에서 받아지는지 확인

- [x] PowerShell:

```powershell
docker logout
```

```powershell
docker pull hesslee/altivector:1.0.0
```

`Status: Image is up to date` 또는 `Downloaded newer image` 가 나오면 됩니다. `pull access denied` 가 나오면 1.5 가 안 된 것입니다.

### 1.7 (권장) 테스트 키트가 버전 태그를 쓰도록 고정

**2026-12-29 결정: 하지 않습니다.** 외부 테스트 전까지 이미지를 `1.0.0` 이름으로 계속 덮어쓸 것이므로 태그를 바꿔도 고정되지 않습니다 (맨 위 "외부 테스트 직전에" 참고). 아래는 참고용입니다.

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

**상태: 확정 (2026-12-29).** 아래 값과 판정 방식을 그대로 쓰기로 했습니다. 공식 사양보다 낮은 12코어 장비에서도 5개 지표가 모두 기준을 만족했습니다.
이중화 테스트의 벡터 차원만 128 에서 768 로 바꿨습니다. 아래 표는 값을 다시 볼 때를 위해 남겨 둡니다.

| 항목 | 현재 기본값 | 확인할 점 |
|---|---|---|
| `HNSW_M`, `HNSW_EF_CONSTRUCTION`, `HNSW_EF_SEARCH` | `16`, `200`, `100` | 그동안 써 온 값과 같은지 확인. 이 값으로 Cohere 1M 에서 Recall@10 97.98 %, 평균 1.67 ms 가 나왔습니다 (8장 "공식 조건 1회 수행") |
| `HNSW_PARALLEL` | (비어 있음) | 인덱스 생성 병렬도를 지정해 왔다면 그 값 |
| `DB_MEM_MAX_DB_SIZE`, `DB_BUFFER_AREA_SIZE` | `20G`, `2G` | 정리해 주신 수동 설치 메모의 값을 그대로 썼습니다 |
| `SEARCH_NUM_CONCURRENCY` | `1,5,10,20,30,40,60,80` | VectorDBBench 기본값. 지표 판정에는 쓰이지 않고(직렬 검색 값 사용) 참고용 최대 QPS 에만 영향. 줄이면 회차당 시간이 줄어듦 |
| `STREAM_CONCURRENCIES` | `5,10` | VectorDBBench 스트리밍 케이스 기본값. QPS 는 이 중 최댓값. **확인 완료 (2026-12-29): 기본값 그대로 사용** |
| `STREAM_DATASET`, `STREAM_PRELOAD_ROWS` | `CohereMedium`, `900000` | Cohere 100만 건 중 90만 건을 먼저 적재하고 마지막 10만 건을 초당 500 row 로 삽입 (2026-12-25 결정, 7.5절) |
| `STREAM_SEARCH_STAGES` | `0.4` | 초당 삽입하는 10만 건에 대한 비율 (94만 건 시점 한 번). VectorDBBench 기본값 `0.5,0.8` 에서 바꿈 (2026-12-30 결정, 경위는 7.5절) |
| `STREAM_PRECREATE_INDEX` | `1` | `STREAM_PRELOAD_ROWS=0` 일 때만 쓰임. 삽입 전에 빈 HNSW 인덱스를 만들어 둠. 사전 적재를 쓰면 적재 직후에 인덱스를 만듦 |
| `STREAM_OPTIMIZE_AFTER_WRITE` | `0` | 삽입 완료 후 인덱스 재생성 + 재측정 생략(시간 절약). 지표는 "삽입 중" QPS 이므로 판정과 무관 |
| `REPL_LAG_DIM`, `REPL_SYNC_DIM` | `768`, `768` | 검색·스트리밍과 같은 차원으로 맞춤 (2026-12-29 결정. 테스트 프로그램의 기본값은 128). 768 로 10회 수행: 일치율 100 %, 복제 지연 0.016 초 (8장) |
| `REPL_SYNC_LOADERS` × `REPL_SYNC_RATE_PER_LOADER` | `10` × `50` = 500 row/s | 테스트 프로그램 기본값은 10 × 500 (스레드당 500) 입니다. 평가지표 문구("초당 500row")에 맞춰 합계 500 으로 낮췄습니다. 로컬 확인 시 실제 약 460 row/s |

판정 방식도 제가 정한 것이니 확인해 주세요 (자세한 설명은 [RESULTS_GUIDE.md](RESULTS_GUIDE.md)).

| 지표 | 제가 정한 판정값 | 다른 선택지 |
|---|---|---|
| 1. Latency | 직렬(단일 접속) 검색의 **평균** 응답 시간의 10회 평균 | P99 를 쓸 수도 있음 (결과표에 함께 표시됨) |
| 3. 스트리밍 QPS | 삽입 중 측정 단계(40 %)의 10회 평균 (단계를 여럿 두면 단계별 평균 가운데 **낮은 쪽**) | 두 단계의 평균 (`summary.json` 의 `avg_qps_during_insert` 에 계산되어 있음) |
| 4. 일치율 | 두 덤프 파일에 동일하게 있는 row 수 ÷ 큰 쪽 row 수, 10회 평균. 합격은 모든 회차 100 % | |

- [ ] 값을 고쳤다면 `config/test.env.example` 저장 후 commit / push
- [ ] 값이나 판정 방식을 바꾸고 싶은데 스크립트 수정이 필요하면 저에게 알려 주세요.

---

## 3. 이 저장소 commit / push

**상태: 완료.** 키트는 `main` 에 push 되어 있고, 저장소는 로그인 없이 열립니다 (public). 실행 권한 비트도 기록되어 있습니다.

- [x] 저장소 public 설정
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

**상태: 완료.** Release `v1.0.0` 에 `altivector-linux-x86_64.tar.gz` 가 올라가 있고, 실제 장비 두 대에서 `manual/02_get_package.sh` 가 이 파일을 내려받는 것을 확인했습니다 (2026-12-25).
아래 절차는 패키지를 다시 올릴 때를 위해 남겨 둡니다.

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

- [x] 

```powershell
gh release create v1.0.0 dist/altivector-linux-x86_64.tar.gz --repo hesslee/altivector-test --title "altivector 1.0.0 (Linux x86_64)" --notes "수동 설치용 Altibase(altivector) 패키지. docs/TEST_GUIDE_MANUAL.md 참고."
```

`gh` 가 없으면 웹에서:

- [x] https://github.com/hesslee/altivector-test/releases/new 열기
- [x] **Choose a tag** 에 `v1.0.0` 입력 → *Create new tag* 선택
- [x] 아래쪽 파일 첨부 영역에 `dist\altivector-linux-x86_64.tar.gz` 끌어다 놓기
- [x] **Publish release**

> 태그 이름(`v1.0.0`)과 파일 이름(`altivector-linux-x86_64.tar.gz`)은 `config/test.env.example` 의
> `ALTIVECTOR_PACKAGE_URL` 과 일치해야 합니다. 다르게 올렸다면 그 값을 고쳐 주세요.

### 4.3 확인

- [x] PowerShell (크기가 약 71 MB 로 나오면 정상):

```powershell
curl.exe -sIL https://github.com/hesslee/altivector-test/releases/download/v1.0.0/altivector-linux-x86_64.tar.gz | findstr /i "HTTP content-length"
```

---

## 5. VectorDBBench 버전 고정

**2026-12-29 결정: 하지 않고 `main` 을 그대로 씁니다** (맨 위 "외부 테스트 직전에" 참고). 아래는 참고용입니다.

벤치 이미지는 빌드할 때마다 `VDBBENCH_REF` (기본 `main`) 가 가리키는 최신 commit 을 받습니다 (수동 설치의 4단계 스크립트도 같음). `main` 에 commit 이 더 쌓이면 심사 시점마다 테스트 프로그램이 달라질 수 있으므로,
심사용 버전에 tag 를 붙이고 그 tag 를 쓰게 하는 것을 권합니다. (사용된 commit 은 어느 경우든 `results/env/*_sysinfo.txt` 에 기록됩니다.)

현재 `main` 의 마지막 commit 은 `b8c89bc` 입니다. **키트는 이 commit 이후의 VectorDBBench 가 필요합니다**
(스트리밍 옵션은 `f15dfb9`, 이중화 노드별 주소는 `33503f2`, 스트리밍 사전 적재 옵션은 `b8c89bc` 에서 추가. 7장 참고).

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

공식 조건(Cohere 1M, 10회 반복)의 전체 수행은 12코어 공유 장비 2대(30 GB, 46 GB)에서 한 번 해 보았습니다 (8장 "공식 조건 1회 수행").
**2026-12-29 결정: 공식 사양(16 core / 64 GB 장비 2대)에서의 수행은 생략하고 12코어 장비의 결과로 갈음합니다.** 아래는 공식 사양 장비에서 돌려 볼 일이 생길 때를 위해 남겨 둡니다.

- [ ] Linux 장비 2대(Ubuntu 또는 Rocky Linux, Docker 설치)를 준비하고 [TEST_GUIDE_DOCKER.md](TEST_GUIDE_DOCKER.md) 대로 진행
- [ ] 방법 1 (한 장비에서 ssh 로 조작) 또는 방법 2 (장비마다 따로 실행) 가운데 심사 때 쓸 방식으로 수행
- [ ] `NETWORK_MODE` 는 심사 때 쓸 값으로 수행 (`bridge`, `host` 모두 실제 장비에서 확인했습니다. 공식 조건 10회는 `bridge` 로 수행)
- [ ] 수동 설치 방식([TEST_GUIDE_MANUAL.md](TEST_GUIDE_MANUAL.md))도 실제 Ubuntu 장비에서 한 번 수행
- [ ] 수행 후 확인할 것
  - 5개 지표가 모두 `합격` 으로 나오는가
  - `TEST_GUIDE_DOCKER.md` 6장의 **소요 시간 표** — 지금 값은 12코어 공유 장비에서 잰 것입니다. 공식 사양 장비에서 많이 다르면 고쳐 주세요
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
- 306 QPS 측정 방식은 확인을 마쳤습니다 (2026-12-29). 데이터는 90만 건 사전 적재 후 마지막 10만 건 삽입(7.5절), 동시 접속 수는 VectorDBBench 기본값 `5,10` 을 그대로 씁니다.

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
- 공식 조건(10회 반복) 측정은 8장 "공식 조건 1회 수행" 참고.

### 7.5 스트리밍 테스트: 90만 건을 먼저 적재하고 마지막 10만 건을 삽입 (2026-12-25)

- 배경: VectorDBBench 의 스트리밍 케이스는 빈 테이블에 데이터셋 전체를 초당 500 row 로 넣으면서 50 %, 80 % 시점에 측정합니다.
  원래 기본 데이터셋(Cohere 10만 건)에서는 200초면 끝나지만, 100만 건으로 올리면 회차마다 삽입에만 약 34분(10회에 7시간 가까이)이 걸리고,
  측정도 50만 건·80만 건 시점에서 하게 되어 "100만 건 규모에서 삽입 중의 검색 성능"이라는 취지와 맞지 않았습니다.
- 바꾼 것: VectorDBBench 에 `--streaming-preload-rows N` 옵션을 추가했습니다 (commit `b8c89bc`, `main` 에 push 됨. 모든 DB 공통, 기본 0 이면 예전과 똑같이 동작).
  앞쪽 N건을 속도 제한 없이 적재하고 `optimize()`(Altibase 는 HNSW 인덱스 생성)를 부른 뒤, 나머지만 초당 삽입합니다.
  측정 시점(`--streaming-search-stages`)은 그 나머지에 대한 비율입니다.
- 키트: `STREAM_PRELOAD_ROWS` (기본 `900000`), `STREAM_DATASET` 기본은 `CohereMedium`.
  따라서 공식 조건은 "90만 건 적재 → 마지막 10만 건을 초당 500 row 로 삽입 → 95만 건·98만 건 시점에 측정 → 100만 건에서 참고 측정"입니다.
  삽입이 끝나면 테이블은 Cohere 100만 건 데이터셋과 같은 상태가 되어, 마지막 시점의 Recall 은 정답 데이터와 그대로 비교됩니다.
- 100만 건 뒤에 10만 건을 "더" 넣는 방식은 쓰지 않았습니다. Cohere 100만 건 데이터셋에는 여분의 벡터가 없어
  같은 벡터를 중복으로 넣어야 하기 때문입니다.
- **README 의 평가지표 환경 표는 지표 3 의 데이터셋을 "상동"(Cohere Medium 100만 건)으로 적고 있습니다. 새 방식도 같은 데이터셋을 쓰므로 표와 어긋나지 않습니다.**
- 알아 둘 점: 로그에 `Results might be inaccurate, duration … too short` 경고가 두 시점 모두 나옵니다.
  VectorDBBench 는 동시 접속 단계별 측정 시간이 30초 미만이면 경고하는데, 10만 건을 초당 500 row 로 넣으면 다음 시점까지 60초·40초뿐이라
  단계별 20.6초·10.3초가 됩니다. VectorDBBench 의 원래 기본 설정(Cohere 10만 건)에서도 똑같이 나는 경고이며 검색 속도와는 무관합니다.
  또 80 % 시점의 동시 접속 10 측정은 삽입이 끝난 뒤 약 5초까지 이어집니다 (측정 시작 전 고정 대기 5초·10초 때문).
  결과표의 판정값은 두 시점 평균 가운데 낮은 쪽인 50 % 시점이고, 이 시점은 전 구간이 삽입 중입니다.
- **측정 시점을 `0.5,0.8` 에서 `0.4,0.7` 로 바꿨습니다 (2026-12-30).** 위 설명은 `0.5,0.8` 일 때의 것입니다.
  VectorDBBench 는 한 시점에서 (다음 시점까지 남은 시간 − 직렬 검색 시간 − 준비 몫 15초) ÷ 동시 접속 종류 수 만큼 동시 검색을 하고,
  이 값이 10초 이하이면 동시 검색을 건너뜁니다. 80 % 시점은 남은 시간이 39초라 (39 − 3.6 − 15) ÷ 2 = 10.2초로 하한에 걸려 있었습니다.
  2026-12-29 공식 조건 수행(Docker)의 스트리밍 2회차에서 직렬 검색이 4.3초 걸려 9.85초가 되면서 건너뛰었고, 그 회차가 실패 처리되었습니다 (9/10).
  `0.4,0.7` 은 두 시점 모두 뒤에 60초가 남아 동시 접속 수마다 약 20.7초씩 측정합니다
  (직접 설치 방식 9회에서 20.5~21.0초로 확인, 건너뛴 측정 없음, 40 % 시점 2,013~2,062 QPS, 70 % 시점 2,241~2,308 QPS).
- **같은 날 `0.2,0.6` 을 거쳐 `0.4` 한 시점으로 정했습니다.** "Results might be inaccurate … too short" 경고는
  동시 접속 수 하나당 측정 시간이 30초 미만이면 나옵니다. 결과에는 영향이 없지만 외부에서 로그를 볼 때 오해할 수 있어 없애기로 했습니다.
  `0.2,0.6` 은 시점 뒤에 80초가 남아도 (80 − 3 − 30) ÷ 2 = 23.5초라 경고가 그대로 나왔습니다
  (직접 설치 방식 4회에서 확인, 건너뛴 측정 없음, 20 % 시점 2,023~2,035 QPS, 60 % 시점 2,011~2,057 QPS).
  커밋 `a91adb6` 의 메시지에 "경고가 나오지 않습니다"라고 적은 것은 틀린 설명입니다.
  30초를 넘기려면 한 시점 뒤에 약 94초(간격 47 %) 이상이 필요해, 시점을 둘 두면 사실상 맞출 수 없습니다.
  `0.4` 하나만 두면 뒤에 120초가 남아 (120 − 3 − 30) ÷ 2 = 약 43.5초씩 측정합니다 (계산값). 삽입 중 측정은 회차당 한 번이고 10회 평균을 냅니다.
- 80만 건 적재 + 20만 건 삽입으로 바꾸면(`STREAM_PRELOAD_ROWS=800000`) 80 % 시점도 삽입 종료 전에 끝나지만(계산값, 미수행),
  90만 + 10만을 공식 조건으로 두기로 했습니다 (2026-12-25).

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
| 공식 사양 장비(16 core / 64 GB 2대)에서의 수행 | 공식 조건(10회 반복)은 12코어 공유 장비에서 1회 수행함 (아래 "공식 조건 1회 수행"). 공식 사양 장비의 수치는 아님 |
| 실제 Ubuntu 장비(22.04 / 24.04 / 26.04)에서의 수행 | 실제 장비는 Rocky Linux 9.7 만 확인. Ubuntu 는 컨테이너에서 설치 스크립트와 수동 설치만 확인 |
### 실제 장비에서 확인한 것 (2026-12-24~25, Rocky Linux 9.7, 12코어)

> 아래 기록의 "구성 A / B / C" 는 당시 안내서의 이름입니다. 구성 A 는 장비 1대, 구성 B 는 지금의 방법 2(장비마다 따로 실행),
> 구성 C 는 ssh 로 조작하는 방식(지금의 방법 1, 또는 제3의 장비에서 조작)입니다.

저장소 받기부터 Docker 설치(`tools/install_docker_rocky.sh`), `doctor`, `pull`, `build`, 테스트, `report`, 정리까지 안내서 순서대로 수행했습니다.
모든 시나리오에서 5개 지표가 `합격` 으로 나왔습니다. 장비는 다른 사용자의 Altibase 가 함께 떠 있는 공유 장비입니다.

| 회차 | 장비 | 조건 | 시나리오 수 |
|---|---|---|---|
| 1차 | 메모리 30 GB + 15 GB (대기 쪽은 firewalld 켜짐) | OpenAI 5만 건, 2회, 스트리밍 초당 100 row | 11 |
| 2차 | 메모리 30 GB + 46 GB, 역할을 바꿔 양방향 | 검색 Cohere 100만 건 3회, 스트리밍 Cohere 10만 건·초당 500 row 1회 (사전 적재 없는 예전 방식) | 26 |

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
- 서버 → 클라이언트 결과 복사는 2차 때 안내서의 `scp` 대신 조작용 PC 를 거쳐 했습니다 (당시 두 장비 사이에 ssh 키가 없었음). 안내서의 `scp` 명령은 아래 "Linux 장비 두 대만으로 수행" 에서 확인했습니다.
- Windows 실행기 `avtest.cmd` 로는 `status`, `test repl-lag`, 파이프 입력 `sql db`, `report` 를 확인했습니다 (1차).
- firewalld 가 켜진 장비에서는 host 방식과 수동 설치에 쓰는 포트(21121, 31121, 21132, 31132/tcp)를 열어야 했습니다 (안내서 2.3절).

### 공식 조건 1회 수행 (2026-12-25)

구성 C (이 PC 에서 ssh 로 조작), `NETWORK_MODE=bridge`, 서버·마스터 46 GB 장비, 클라이언트·대기 30 GB 장비, `REPEAT=10`, `DB_MEM_MAX_DB_SIZE=20G`.
장비는 Rocky Linux 9.7, 12코어 공유 장비로 **공식 사양(16 core / 64 GB)은 아닙니다.**

| 지표 | 측정값 (10회 평균) | 유효 수행 횟수 | 판정 |
|---|---|---|---|
| 1. Latency (직렬 검색 평균) | 1.67 ms | 10/10 | 합격 |
| 2. Recall@10 | 97.98 % | 10/10 | 합격 |
| 3. 스트리밍 QPS (삽입 중 최솟값) | 1,898.6 QPS | 10/10 | 합격 |
| 4. Failover 후 일치율 | 100 % | 10/10 | 합격 |
| 5. 복제 지연 | 0.008 초 | 10/10 | 합격 |

- 스트리밍 단계별 10회 평균: 50 % 시점(95만 건) 1,898.6 QPS (1,789~1,927), 80 % 시점(98만 건) 2,538.0 QPS, 삽입 완료 후(100만 건) 3,187.7 QPS.
  삽입 구간은 매회 200초로 초당 500 row 가 지켜졌습니다.
- 소요 시간: 검색 약 25분(적재 134초 + 인덱스 810초 포함), 스트리밍 약 3시간 10분(회차당 19분: 90만 건 적재 83초 + 인덱스 약 756초 + 삽입 200초 + 삽입 후 측정),
  Failover 일치율 11분, 복제 지연 1분 미만.
- 공식 조건 10회의 스트리밍은 고친 파일을 클라이언트 컨테이너에 직접 넣어 돌렸습니다 (내용은 VectorDBBench `b8c89bc` 와 같음).
  push 뒤에 정상 경로로 1회씩 다시 확인했습니다: Docker 는 벤치 이미지를 새로 빌드해 `test streaming` (95만 건 시점 1,871.8 QPS),
  수동 설치는 `04_install_vectordbbench.sh` 를 다시 실행한 뒤 `./manual/avt.sh run streaming` (1,874.2 QPS). 두 경로 모두 `b8c89bc` 가 설치됐습니다.
- 비교: 예전 방식(빈 테이블에 Cohere 10만 건 전체를 초당 500 row 로 삽입)으로도 10회 돌렸고 2,415.7 QPS 였습니다 (50 % 시점 = 5만 건).
  새 방식은 95만 건이 들어 있는 상태에서 재므로 값이 더 낮습니다.

### Linux 장비 두 대만으로 수행 (2026-12-28)

Windows PC 를 거치지 않고, 두 Linux 장비 사이의 ssh 키 로그인만으로 돌렸습니다. 서버·마스터 46 GB 장비, 클라이언트·대기 30 GB 장비.

| 시나리오 | 조건 | 결과 |
|---|---|---|
| Docker 구성 C: 클라이언트 장비에서 `SERVER_DOCKER_HOST=ssh://…` 로 서버를 조작, `doctor` → `pull` → `build` → `test all` | 공식 데이터셋, `REPEAT=3`, 스트리밍 1회(90만 건 사전 적재) | 5개 지표 합격. 1.70 ms, 97.76 %, 1,801.6 QPS, 100 %, 0.008 초. `test all` 56분 |
| 위 구성에 이중화 2대 (`REPL_MASTER_ADDR`, `REPL_STANDBY_ADDR`, `STANDBY_DOCKER_HOST` 는 비움 = 대기 노드는 조작하는 장비) | 이중화 테스트와 `report` 만 다시 수행 | 일치율 100 %, 복제 지연 0.005 초. 결과표의 노드 배치에 두 장비 주소가 찍힘 |
| Docker 구성 B: 서버 장비에서 안내서 8장의 `scp -r results/repl_lag results/repl_sync results/env …` 로 클라이언트에 복사한 뒤 클라이언트에서 `report` | OpenAI 5만 건, 2회 | 복사와 `report` 정상. 검색·이중화 지표가 한 결과표에 모임 |
| 수동 설치 2대: 서버에서 `avt.sh run server-all` 뒤 같은 `scp`, 클라이언트에서 `./manual/avt.sh report` | OpenAI 5만 건, 2회 | 복사와 `report` 정상 |

- 구성 C 를 반대 방향(서버 46 GB 장비가 조작)으로는 돌리지 않았습니다.
- 구성 B 와 수동 설치의 스트리밍은 **결과가 없습니다 (미수행으로 표시).** 5만 건 데이터셋을 사전 적재 없이 초당 500 row 로 넣으면 삽입이 100초에 끝나
  VectorDBBench 가 삽입 중 동시 검색을 건너뜁니다 (단계당 10초 미만). 키트는 "삽입 중 단계의 QPS 측정값이 없습니다" 로 실패 처리합니다.
  소규모로 스트리밍까지 보려면 `STREAM_INSERT_RATE` 를 100 정도로 낮춰야 합니다.
- 끝난 뒤 두 장비의 키트 컨테이너와 수동 설치 인스턴스는 내렸고, 데이터셋 볼륨 `avtest_avt_dataset` 만 남겼습니다.

### 새 이미지(2026-12-29 빌드)로 소규모 전체 테스트 (2026-12-29)

새로 만든 `hesslee/altivector:1.0.0`(이미지 ID `7839e097565a`)을 두 Linux 장비에 직접 옮겨 넣고(`docker save` / `docker load`, Docker Hub 를 거치지 않음),
안내서의 방법 1 설정 그대로 돌렸습니다: 클라이언트 장비에서 `SERVER_DOCKER_HOST=ssh://…`, `CLIENT_DOCKER_HOST`·`STANDBY_DOCKER_HOST` 는 비움,
`REPL_MASTER_ADDR`·`REPL_STANDBY_ADDR` 설정, `NETWORK_MODE=host`, 안내서 7장의 소규모 설정. `doctor` → `build` → `test all`.

| 지표 | 측정값 | 유효 수행 횟수 | 판정 |
|---|---|---|---|
| 1. Latency (직렬 검색 평균) | 1.85 ms | 2/2 | 합격 |
| 2. Recall@10 | 99.42 % | 2/2 | 합격 |
| 3. 스트리밍 QPS (초당 100 row 삽입 중 최솟값) | 1,916.2 QPS | 1/1 | 합격 |
| 4. Failover 후 일치율 | 100 % (2,840 row / 2,550 row) | 2/2 | 합격 |
| 5. 복제 지연 | 0.008 초 | 2/2 | 합격 |

- `test all` 한 번으로 끝까지 돌았고 19분 걸렸습니다. 결과표의 노드 배치에 두 장비의 주소가 찍혔습니다.
- `avt-db` 와 `avt-bench` 안의 `altibase -v` 가 모두 `Dec 29 2026 01:50:03` 빌드로 나왔습니다 (벤치 이미지가 새 서버 이미지 위에 빌드됨).
- `doctor` 의 새 점검 항목이 세 곳(서버, 대기 서버, 클라이언트) 모두 `[정상] CPU 명령어: AVX2, FMA 지원` 으로 나왔습니다.
- OpenAI 5만 건 소규모 설정이므로 **공식 수치가 아닙니다.** 새 이미지로 공식 조건(Cohere 100만 건, 10회)은 아직 돌리지 않았습니다.
- `pull` 은 실행하지 않았습니다 (Docker Hub 에는 아직 예전 이미지가 있어서 받으면 예전 것으로 바뀜).
  두 장비에는 새 이미지가 `hesslee/altivector:1.0.0`, `:latest` 로 들어 있습니다.
- 수동 설치 경로는 새 패키지로 다시 돌리지 않았습니다.

### 이중화 테스트를 768차원으로 수행 (2026-12-29)

`REPL_LAG_DIM`, `REPL_SYNC_DIM` 기본값을 768 로 바꾼 뒤, 새 이미지와 안내서의 방법 1 설정(`NETWORK_MODE=host`, 마스터 46 GB 장비, 대기 30 GB 장비)으로
`test repl-lag`, `test repl-sync` 를 공식 횟수(10회)로 돌렸습니다.

| 지표 | 768차원 (10회) | 참고: 128차원 때 |
|---|---|---|
| 4. Failover 후 일치율 | 100 % (10/10, 회차당 2,550 ~ 4,350 row) | 100 % |
| 5. 복제 지연 | 0.016 초 (10/10, 회차별 0.012 ~ 0.021 초) | 0.005 ~ 0.008 초 |

- 1,000 row 삽입 시간은 평균 0.072 초였습니다. 복제 지연은 128차원 때의 2~3배지만 기준(1초)에는 여유가 큽니다.
- 검색·스트리밍은 이 수행에 포함하지 않았습니다.

### 최종 구성으로 공식 조건 전체 수행: Docker 와 직접 설치 (2026-12-30)

Docker Hub 의 새 이미지(`hesslee/altivector:latest`, 2026-12-29 빌드)와 Release 의 새 패키지로, 외부 사용자가 안내서를 보고 따라 하는 순서 그대로
Linux 장비 두 대(Rocky Linux 9.7, 12코어, 장비 1 = 46 GB, 장비 2 = 30 GB)에서 두 방식을 각각 처음부터 수행했습니다.
저장소는 새로 받았고(`63ce006`), 설정은 `test.env.example` 에서 안내서가 말하는 항목만 바꿨습니다. Cohere 100만 건, 10회 반복, 측정 시점 `0.4`.

| 지표 | 목표 | Docker (방법 1, `NETWORK_MODE=host`) | 직접 설치 |
|---|---|---|---|
| 1. 검색 응답 속도 | 10 ms 이하 | 1.63 ms (10/10) | 1.70 ms (10/10) |
| 2. Recall@10 | 95 % 이상 | 97.65 % (10/10) | 97.63 % (10/10) |
| 3. 스트리밍 QPS (삽입 중) | 306 QPS 이상 | 1,943.8 QPS (10/10, 회차별 1,914.0 ~ 1,961.7) | 2,022.4 QPS (10/10, 회차별 2,011.6 ~ 2,037.6) |
| 4. Failover 후 일치율 | 100 % | 100 % (10/10) | 100 % (10/10, 회차당 2,350 ~ 4,200 row) |
| 5. 복제 지연 | 1 초 이내 | 0.015 초 (10/10, 최대 0.019 초) | 0.017 초 (10/10, 최대 0.022 초) |
| 결과표 | | 5 / 5 합격 | 5 / 5 합격 |

- **Docker**: 장비 2 에서 `config` → `doctor`(실패 없음, 주의 0건) → `pull` → `build` → `nohup ./avtest.sh test all` → `clean`. 모두 종료 코드 0.
  `test all` 은 4시간 31분 걸렸습니다 (검색 1시간 13분, 스트리밍 3시간 6분, 복제 지연 1분, Failover 11분).
  결과표의 노드 배치는 마스터가 장비 1, 대기가 장비 2 로 나왔습니다.
- **직접 설치**: 장비 1 에서 `01`~`04` 스크립트와 `check`, 장비 2 에서 `01`, `02`, `04` 와 `check` → 장비 2 `run client-all` →
  장비 2 `03_install_server.sh` → 장비 1 `run server-all` → `scp` 로 결과 복사 → 장비 2 `report`. 패키지는 Release 에서 받았고 sha256 이 일치했습니다.
  직접 설치의 스트리밍은 측정 시점을 바꾸는 과정에서 `run streaming` 으로 따로 다시 돌린 것입니다 (검색 결과는 `run client-all` 때의 것).
- **스트리밍 경고**: 측정 시점 `0.4` 에서는 두 방식 모두 `too short`, `Skip concurrent tests` 경고가 한 줄도 없었습니다.
  삽입 완료 후 참고값은 Docker 3,211.9 QPS, 직접 설치 3,283.3 QPS. 삽입 중(40 % 시점) 측정의 Recall 은 평균 92.1 % 로,
  삽입이 끝난 뒤(97.6 %)보다 낮습니다. 지표 2 는 검색 테스트의 값으로 판정하므로 합격 여부와는 무관합니다.
- **하루 전 같은 조건의 Docker 수행(2026-12-29, 측정 시점 `0.5,0.8`)**: 지표 1, 2, 4, 5 는 합격(1.77 ms, 97.74 %, 100 %, 0.016 초)이었고,
  스트리밍은 2회차가 측정 시간 부족으로 실패해 9/10 이었습니다 (7.5절). 이 일로 측정 시점을 바꿨습니다.
- **알아 둘 점**: 스트리밍을 도중에 강제로 끊고 바로 다시 시작하면, 서버가 끊긴 회차의 인덱스 생성을 마칠 때까지(최대 약 17분)
  테이블 생성이 "이미 있는 이름" 오류로 실패합니다. 기다렸다가 다시 실행하면 됩니다. 정상 수행에서는 생기지 않습니다.
- 확인하지 못한 것: 방법 2(장비마다 따로 실행)는 이번에 다시 돌리지 않았습니다. CPU 요구 사항 점검의 실패 메시지는 AVX2 가 없는 장비가 없어 보지 못했습니다.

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
| `config\test.env` | 공식 조건 값에 검증에 쓴 두 장비의 주소(구성 C)를 넣은 상태. git 에는 올라가지 않음 |
| `results\`, `results.official-preload\` | 공식 조건 1회 수행(90만 건 사전 적재 방식)의 결과표와 원천자료. git 에는 올라가지 않음 |
| `results.official-oldstream\` | 같은 수행에서 스트리밍만 예전 방식(Cohere 10만 건)으로 잰 결과. 비교용 |
| `dist\altivector-linux-x86_64.tar.gz` | 새 `altivector:release`(2026-12-29) 에서 꺼낸 패키지 (0단계에서 사용) |
| Docker 이미지 `altivector:dev-4c8585e` | 새 소스로 빌드한 개발용 이미지 (751 MB). 배포용 이미지를 다시 만들 때의 바탕. `altivector:dev` 는 예전 그대로 |
| Docker 이미지 `altivector-test-bench:local` | 벤치 이미지 (약 3.6 GB) |
| Docker 볼륨 `avtest_avt_dataset` 등 | 내려받은 데이터셋(약 450 MB), DB 데이터, 결과. 지우려면 `.\avtest.cmd clean --all` |
| 컨테이너 | 이 PC 와 두 장비 모두 키트 컨테이너는 종료·삭제함. 두 장비에는 데이터셋 볼륨(`avtest_avt_dataset`)과 수동 설치 폴더가 남아 있음 |
