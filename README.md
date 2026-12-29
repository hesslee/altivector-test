# altivector-test

**altivector** (Altibase + VECTOR 자료형 + HNSW 벡터 인덱스)의 성능을 외부 심사기관이 직접 재현·검증할 수 있도록 만든 테스트 키트입니다.

- 이 저장소를 `git clone` 한 뒤 명령 몇 개로 **전체 테스트 실행 → 종합 결과표 확인**까지 할 수 있습니다.
- 정식 테스트는 **Linux 장비 2대**(Ubuntu 또는 Rocky Linux, x86_64)로 합니다. 검색·스트리밍 테스트에서는 서버와 클라이언트,
  이중화 테스트에서는 마스터 서버와 대기 서버 역할을 맡습니다.
- altivector 서버와 테스트 프로그램(VectorDBBench)은 Docker 컨테이너로 띄우거나 장비에 직접 설치합니다.
  Docker 방식에서는 장비의 OS 와 관계없이 컨테이너 안이 Ubuntu 22.04 입니다.
- altivector 서버는 **AVX2 와 FMA 명령을 지원하는 x86_64 CPU** 에서만 시작합니다.
- 테스트 프로그램은 공개 저장소 [hesslee/VectorDBBench](https://github.com/hesslee/VectorDBBench)
  ([zilliztech/VectorDBBench](https://github.com/zilliztech/VectorDBBench) 에 Altibase 를 추가한 것)를 수정 없이 그대로 사용합니다.

## 문서

| 문서 | 내용 |
|---|---|
| [docs/TEST_GUIDE_DOCKER.md](docs/TEST_GUIDE_DOCKER.md) | **Docker 로 테스트하기** (권장). Linux 장비 2대. 준비 사항, 설정, 전체/개별 테스트, 결과와 원천자료 확인 방법 |
| [docs/TEST_GUIDE_MANUAL.md](docs/TEST_GUIDE_MANUAL.md) | **Docker 없이 직접 설치해서 테스트하기**. Linux 장비 2대 |
| [docs/TEST_GUIDE_ETC.md](docs/TEST_GUIDE_ETC.md) | 그 밖의 방법: 장비 1대로 동작 확인, Windows 에서 실행, 제3의 장비에서 ssh 로 조작 등 (공식 측정 조건 아님) |
| [docs/RESULTS_GUIDE.md](docs/RESULTS_GUIDE.md) | 결과표 읽는 법, 지표별 계산 방법, 원천자료 파일 설명, 직접 검증하는 방법 |
| [docs/VECTOR_USER_MANUAL.md](docs/VECTOR_USER_MANUAL.md) | altivector 사용자 매뉴얼: VECTOR 자료형, 벡터 함수, HNSW 인덱스, KNN 질의, 튜닝, 이중화, 제약 사항 |

---

## 1. 평가지표

| 평가지표 | 단위 | 세계 최고수준 보유국 / 보유기관 / 성능수준 | 연구개발 목표치 |
|---|---|---|---|
| 벡터 검색 응답 속도 (Latency) | ms | 미국 / Milvus<br>100만 건 기준 P99 Latency 3ms<br>Milvus v2.2.12<br>https://zilliz.com/benchmark | 평균 Latency 10ms 이하<br>(10회 반복수행 평균) |
| 벡터 검색 정확도 (Recall@10) | % | 미국 / Milvus<br>96.2%<br>Milvus v2.2.12<br>https://zilliz.com/benchmark | 95% 이상<br>(10회 반복수행 평균) |
| 스트리밍 벡터 검색처리량 (Throughput) | QPS | 미국 / Milvus<br>306QPS<br>Milvus v2.2.12<br>https://zilliz.com/benchmark | 지속적으로 초당 500row 삽입작업 상황에서 306QPS 이상<br>(10회 반복수행 평균) |
| Failover 후 마스터-대기 노드 간 벡터 데이터 정합성 (일치율) | % | 비교자료 없음 | 동기 복제모드에서 지속적으로 초당 500row 삽입작업 상황에서 마스터노드 altibase database 프로세스를 kill 한 후 대기노드의 데이터 확인하고, 마스터노드를 다시 띄워서 데이터를 확인 시 노드간 일치율 100%<br>(10회 반복수행 평균) |
| 벡터 데이터 복제 지연 시간 | 초 | 비교자료 없음 | 비동기 복제모드에서 1,000row 삽입 후 대기노드에 반영 1초 이내<br>(10회 반복수행 평균) |

## 2. 측정방법 (TTA)

| 순번 | 평가지표 | 객관적 측정방법 |
|---|---|---|
| 1 | 벡터 검색 응답 속도 (Latency) | > Dataset : "Cohere Medium"<br>- s3://assets.zilliz.com/benchmark/cohere_medium_1m/<br>- 1M size * 768 dimension float dense vectors (cosine)<br>> OS : Linux<br>> CPU : 16 core<br>- Intel(R) Xeon(R) Platinum 8375C CPU @ 2.90GHz<br>> Memory : 64GB<br>> Disk : SSD<br>> 테스트 클라이언트와 서버는 동일 스펙의 장비로 한다.<br>> 테스트 프로그램 : VectorDBBench<br>- https://github.com/hesslee/VectorDBBench<br>( github.com/zilliztech/VectorDBBench : Altibase 추가 ) |
| 2 | 벡터 검색 정확도 (Recall) | > 상동 |
| 3 | 스트리밍 벡터 검색처리량 (Throughput) | > 상동 |
| 4 | Failover 후 마스터-대기 노드 간 벡터 데이터 정합성 (일치율) | > 상동<br>> VectorDBBench에 Altibase 이중화 테스트 프로그램 추가 |
| 5 | 데이터 복제 지연 시간 | > 상동<br>> VectorDBBench에 Altibase 이중화 테스트 프로그램 추가 |

## 3. 평가지표와 테스트 명령

| 순번 | 평가지표 | 테스트 이름 | 실행하는 테스트 프로그램 | 실행 장비 |
|---|---|---|---|---|
| 1, 2 | 검색 응답 속도, 검색 정확도 | `search` | VectorDBBench `vectordbbench altibasehnsw --case-type Performance768D1M --k 10` | 클라이언트 → 서버 |
| 3 | 스트리밍 검색 처리량 | `streaming` | VectorDBBench `vectordbbench altibasehnsw --case-type StreamingPerformanceCase --streaming-preload-rows 900000` (90만 건 적재 후 초당 500 row 삽입) | 클라이언트 → 서버 |
| 4 | Failover 후 정합성 | `repl-sync` | VectorDBBench `tests/altibase_failback_sync.py` | 서버 |
| 5 | 복제 지연 시간 | `repl-lag` | VectorDBBench `tests/altibase_async_repl_timing.py` | 서버 |

각 테스트는 기본 10회 반복하며, 끝나면 5개 지표를 한 장에 모은 **종합 결과표**(`results/REPORT.md`, `results/REPORT.html`)가 만들어집니다.

---

## 4. 빠른 시작 (Docker, Linux 장비 2대)

장비 1(`192.168.0.11`)은 서버·이중화 마스터, 장비 2(`192.168.0.12`)는 클라이언트·이중화 대기입니다. 명령은 장비 2 에서 입력하고,
장비 1 의 컨테이너는 ssh 로 띄웁니다. 주소와 계정(`testuser`)은 실제 값으로 바꿉니다.

**1) 두 장비 모두**: git 과 Docker 설치 (Docker Engine 24.0 이상, Compose 플러그인 v2.20 이상)

| | Ubuntu 22.04 / 24.04 / 26.04 | Rocky Linux 9 |
|---|---|---|
| git | `sudo apt-get update && sudo apt-get install -y git` | `sudo dnf install -y git` |
| Docker (저장소 폴더에서) | `./tools/install_docker_ubuntu.sh` | `./tools/install_docker_rocky.sh` |

```bash
git clone https://github.com/hesslee/altivector-test.git
cd altivector-test
```

설치 스크립트를 실행한 뒤에는 로그아웃했다가 다시 로그인합니다. 방화벽이 켜져 있으면
[포트](docs/TEST_GUIDE_DOCKER.md#24-방화벽에서-열어야-하는-포트)를 엽니다.

**2) 장비 2**: 장비 1 로 비밀번호 없이 ssh 접속되게 하기

```bash
ssh-keygen -t ed25519
ssh-copy-id testuser@192.168.0.11
```

**3) 장비 2**: 설정 파일을 만들고 맨 위 항목을 다음과 같이 적기

```bash
cp config/test.env.example config/test.env
```

```
SERVER_DOCKER_HOST=ssh://testuser@192.168.0.11
REPL_MASTER_ADDR=192.168.0.11
REPL_STANDBY_ADDR=192.168.0.12
ALTIBASE_HOST=192.168.0.11
```

**4) 장비 2**: 점검, 이미지 준비, 전체 테스트

```bash
./avtest.sh doctor
./avtest.sh pull
./avtest.sh build
./avtest.sh test all
```

ssh 키 없이 장비마다 따로 실행하는 방법과 자세한 설명은 [docs/TEST_GUIDE_DOCKER.md](docs/TEST_GUIDE_DOCKER.md) 에 있습니다.

`test all` 이 끝나면 화면에 종합 결과표가 출력되고, 같은 내용과 모든 원천자료가 `results/` 폴더에 저장됩니다.

```
results/
  REPORT.md  REPORT.html  report.json     종합 결과표
  search/      지표 1,2 원천자료 (회차별 실행 명령, 로그, VectorDBBench 결과 JSON)
  streaming/   지표 3 원천자료
  repl_sync/   지표 4 원천자료 (회차별 대기노드/마스터노드 전체 row 덤프 포함)
  repl_lag/    지표 5 원천자료
  env/         테스트 장비 사양 기록
```

개별 테스트만 실행하려면 `test search`, `test streaming`, `test repl-sync`, `test repl-lag` 를 사용합니다.

> 전체 테스트는 공식 조건(Cohere 100만 건, 10회 반복)에서 **4~5시간**이 걸립니다.
> 동작만 빨리 확인하려면 [docs/TEST_GUIDE_DOCKER.md 의 "빠른 동작 확인"](docs/TEST_GUIDE_DOCKER.md#7-빠른-동작-확인-소규모-설정) 을 참고하세요.

## 5. 저장소 구성

```
avtest.sh                             실행기 (Linux)
avtest.ps1 / avtest.cmd               실행기 (Windows. docs/TEST_GUIDE_ETC.md)
config/test.env.example               설정 파일 견본 (장비 배치, 테스트 파라미터, 합격 기준)
docker/                               컨테이너 구성 (compose, 벤치 이미지 Dockerfile)
bench/                                컨테이너 안(또는 수동 설치 장비)에서 도는 테스트 스크립트
  run_search.py                         지표 1,2
  run_streaming.py                      지표 3
  run_repl.py                           지표 4,5
  make_report.py                        종합 결과표 생성
tools/install_docker_ubuntu.sh        Ubuntu 에 Docker Engine + Compose 플러그인 + git 설치
tools/install_docker_rocky.sh         Rocky Linux 에 같은 것을 설치
manual/                               Docker 없이 Linux 장비에 직접 설치할 때 쓰는 스크립트
docs/                                 테스트 가이드, 결과 가이드, altivector 사용자 매뉴얼
```

## 6. 구성 요소와 출처

| 구성 요소 | 출처 | 비고 |
|---|---|---|
| altivector 서버 | Docker Hub `hesslee/altivector` (공개 이미지) | Ubuntu 22.04 기반. Altibase 서버, isql, ODBC 드라이버 포함. 직접 설치용 패키지는 이 저장소의 Release 에 있음 |
| 테스트 프로그램 | https://github.com/hesslee/VectorDBBench (공개) | 벤치 이미지 빌드 시 내려받아 설치. 사용한 commit 은 `results/env/` 에 기록 |
| 데이터셋 | `s3://assets.zilliz.com/benchmark/cohere_medium_1m/` | VectorDBBench 가 첫 실행 때 자동으로 내려받음 |
