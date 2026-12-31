# 결과 확인 가이드

종합 결과표의 각 숫자가 **어떤 원천자료의 어떤 값에서, 어떤 계산으로** 나왔는지 설명합니다.
심사자가 결과표를 믿지 않고도 원천자료만으로 같은 값을 다시 계산해 볼 수 있도록 하는 것이 목적입니다.

## 1. 결과 폴더 구조

Docker 방식은 `report` 또는 `collect` 명령 뒤에, 수동 설치 방식은 테스트 직후에 저장소의 `results/` 폴더에 다음이 있습니다.

```
results/
├─ REPORT.html                종합 결과표 (웹 브라우저용)
├─ REPORT.md                  종합 결과표 (텍스트)
├─ report.json                종합 결과표 (기계 판독용, 아래 summary.json 들을 모두 포함)
├─ search/                    지표 1, 2
│   ├─ summary.json
│   └─ run_01/ … run_10/
│        ├─ command.txt             실제 실행한 명령과 시작 시각
│        ├─ console.log             VectorDBBench 화면 출력 전체
│        ├─ vectordb_bench.log      VectorDBBench 로그 파일
│        └─ vdbbench_result/Altibase/result_<날짜>_search_run_NN_altibase.json
├─ streaming/                 지표 3
│   ├─ summary.json
│   └─ run_01/ … run_10/      (search 와 같은 구성)
├─ repl_sync/                 지표 4
│   ├─ summary.json
│   ├─ command.txt            실행한 명령과 넘긴 환경변수
│   ├─ output.log             테스트 프로그램 출력 전체
│   └─ altibase_failback_out/
│        ├─ cycle_01_standby_before.tsv   마스터 kill 직후 대기노드 전체 row
│        ├─ cycle_01_master_after.tsv     재기동 후 마스터노드 전체 row
│        └─ …  (cycle_10 까지. 차이가 있으면 cycle_NN_diff.txt 도 생성)
├─ repl_lag/                  지표 5
│   ├─ summary.json
│   ├─ command.txt            실행한 명령과 넘긴 환경변수
│   └─ output.log             테스트 프로그램 출력 전체
├─ env/
│   ├─ client_sysinfo.txt     클라이언트 쪽 사양, 버전, 테스트 설정
│   └─ server_sysinfo.txt     서버 쪽 사양, 버전, 테스트 설정
└─ _archive/<날짜_시각>/      같은 테스트를 다시 실행했을 때 이전 결과가 옮겨지는 곳
```

`summary.json` 은 이 저장소의 스크립트가 원천자료에서 값을 뽑아 정리한 것이고,
그 밖의 파일은 모두 VectorDBBench 와 그 테스트 프로그램이 직접 만든 원천자료입니다.

## 2. 종합 결과표의 판정 규칙

| 판정 | 조건 |
|---|---|
| 합격 | 유효 수행 횟수 = 계획한 반복 횟수(기본 10) **이고** 평균 측정값이 목표치를 만족 |
| 불합격 | 반복 횟수는 채웠으나 평균 측정값이 목표치를 만족하지 못함 |
| 수행 미완료 | 일부 회차가 실패하여 유효 수행 횟수가 모자람 |
| 미수행 | 해당 테스트의 결과가 없음 |

목표치는 `config/test.env` 의 `TARGET_*` 값입니다 (기본값 = 연구개발 목표치).

## 3. 지표별 계산 방법

### 3.1 지표 1 — 벡터 검색 응답 속도 (Latency)

| 항목 | 내용 |
|---|---|
| 측정 방법 | VectorDBBench 의 직렬 검색(serial search): 접속 1개로 데이터셋의 테스트 질의 전체(Cohere 는 1,000개)를 하나씩 차례로 검색하며 질의마다 응답 시간을 잼 |
| 회차 값 | 그 회차 직렬 검색의 **평균 응답 시간** |
| 원천자료 | `results/search/run_NN/console.log` (및 `vectordb_bench.log`) 의 `search entire test_data: … avg_latency=0.0032 …` 줄. 단위는 초 |
| 결과표 값 | 10개 회차 값의 산술평균 × 1000 (ms) |
| 합격 기준 | 10 ms 이하 |
| 함께 표시 | P99 응답 시간 — `result_*.json` 의 `results[0].metrics.serial_latency_p99` (초) |

참고: VectorDBBench 의 결과 JSON 에는 직렬 검색의 P99, P95 만 들어 있고 평균은 로그에만 남습니다.
그래서 평균은 로그의 `avg_latency=` 값을 사용합니다 (VectorDBBench 가 소수 넷째 자리, 즉 0.1 ms 단위로 반올림하여 출력).

직접 확인:

```bash
grep -h "avg_latency=" results/search/run_*/console.log
```

### 3.2 지표 2 — 벡터 검색 정확도 (Recall@10)

| 항목 | 내용 |
|---|---|
| 측정 방법 | 위 직렬 검색에서 질의마다 상위 10개(k=10) 결과를 데이터셋에 포함된 정답(ground truth)의 상위 10개와 비교. Recall = 정답에 포함된 결과 수 ÷ 10, 전체 질의 평균 |
| 회차 값 | `result_*.json` 의 `results[0].metrics.recall` (0~1) |
| 결과표 값 | 10개 회차 값의 산술평균 × 100 (%) |
| 합격 기준 | 95 % 이상 |

같은 데이터·같은 인덱스에 같은 질의를 반복하므로 2회차 이후 Recall 은 보통 1회차와 같습니다
(매 회차 인덱스를 새로 만들게 하려면 `SEARCH_RELOAD_EACH_RUN=1`).

직접 확인:

```bash
grep -h '"recall"' results/search/run_*/vdbbench_result/Altibase/result_*.json
```

### 3.3 지표 3 — 스트리밍 벡터 검색 처리량 (Throughput)

| 항목 | 내용 |
|---|---|
| 측정 방법 | VectorDBBench 의 `StreamingPerformanceCase`. Cohere 100만 건 가운데 90만 건을 먼저 적재하고 인덱스를 만든 뒤, 별도 프로세스가 나머지 10만 건을 초당 500 row 의 일정한 속도로 계속 삽입하는 동안, 그 10만 건의 40 % 가 삽입된 시점(테이블에 94만 건)에 동시 접속 5개, 10개로 각각 검색을 수행하여 QPS 를 측정 |
| 단계 값 | 그 시점의 동시 접속 수별 QPS 가운데 최댓값 — `result_*.json` 의 `st_max_qps_list_list[i]` (`st_search_stage_list[i]` 가 40 인 항목) |
| 결과표 값 | 단계 `40` 의 10회 평균 (삽입 중 측정 단계를 여럿 두면 단계별 평균 가운데 낮은 쪽) |
| 합격 기준 | 306 QPS 이상 |
| 참고값 | 단계 `100` = 삽입이 모두 끝난 직후의 QPS. 삽입 중이 아니므로 판정에 쓰지 않음 |

삽입이 실제로 계속되고 있었는지 확인하는 방법:

- `console.log` 에서 `Insert 40% done` 줄과 그 직후의 검색 시작 로그의 시각
- `summary.json` 의 `insert_duration_s`(초당 삽입 구간의 실제 소요 시간) ≈ `ideal_insert_duration_s`(초당 삽입한 row 수 ÷ 500).
  10만 건이면 200초
- 먼저 적재한 건수와 소요 시간: `summary.json` 의 `preload_rows`, `preload_insert_duration_s`, `preload_optimize_duration_s`
  (`console.log` 의 `Preload insert done`, `Preload optimize done` 줄)

**삽입 중 단계의 Recall 이 낮게 나오는 이유**

`summary.json` 의 `stage_averages` 에는 단계별 Recall(`avg_recall`)도 들어 있는데, 삽입 중인 단계 `40` 의 값은 약 92 % 로
단계 `100`(약 97.6 %)이나 지표 2(검색 테스트)보다 낮습니다. 검색 품질이 떨어진 것이 아니라 측정 방식에서 나오는 값입니다.

- VectorDBBench 는 모든 단계에서 데이터셋의 정답 파일, 곧 **100만 건이 모두 들어 있을 때의 최근접 이웃**과 비교합니다. 단계별로 정답을 다시 구하지 않습니다.
- 단계 `40` 에서는 테이블에 94만 건만 있으므로, 정답 이웃의 약 6 % 는 아직 삽입되지 않은 row 입니다. 이 시점의 Recall 은 인덱스가 완벽해도 약 94 % 를 넘을 수 없습니다.
- 100만 건일 때의 Recall 97.6 % 에 0.94 를 곱하면 약 91.8 % 로, 실측값(약 92 %)과 맞습니다.

Recall 의 합격 여부는 지표 2 에서 100만 건을 모두 적재한 상태로 판정하며, 지표 3 의 판정에는 QPS 만 씁니다.

**실행하는 명령**

`bench/run_streaming.py` 는 VectorDBBench 의 표준 명령을 회차마다 한 번씩 실행합니다. 측정 조건은 모두 명령행 옵션입니다.

```
vectordbbench altibasehnsw --case-type StreamingPerformanceCase
    --dataset-with-size-type "Medium Cohere (768dim, 1M)"
    --streaming-insert-rate 500 --streaming-search-stages 0.4 --streaming-concurrencies 5,10
    --streaming-preload-rows 900000 --skip-create-index-before-load --create-index-after-load ...
```

`--streaming-preload-rows 900000` 은 데이터셋의 **앞쪽 90만 건을 속도 제한 없이 먼저 적재하고, 초당 삽입을 시작하기 전에
인덱스를 만들라**는 옵션입니다. 나머지 10만 건만 `--streaming-insert-rate` 의 속도로 삽입되고, `--streaming-search-stages` 는
그 10만 건에 대한 비율입니다. 삽입이 모두 끝나면 테이블은 Cohere 100만 건 데이터셋과 같은 상태가 됩니다.
`console.log` 에서 `Preload insert done`, `creating HNSW index`, `Preload optimize done` 줄이 차례로 나온 뒤에
초당 삽입이 시작되는 것을 볼 수 있습니다.

`STREAM_PRELOAD_ROWS=0` 으로 두면 이 옵션 없이 VectorDBBench 의 원래 방식(빈 테이블에 데이터셋 전체를 삽입)으로 실행하며,
이때는 아래의 `--create-index-before-load` 를 씁니다.

`--create-index-before-load` 는 테이블을 만든 직후, 삽입을 시작하기 전에 **빈 테이블에 HNSW 인덱스를 먼저 만들라**는 옵션입니다
(pgvector 등 다른 DB 클라이언트에도 같은 이름의 옵션이 있습니다). 이후 삽입되는 row 는 삽입과 동시에 인덱스에 반영되므로,
삽입 중의 검색도 인덱스를 사용합니다. 인덱스를 만든 시점은 `console.log` 에서 `creating HNSW index: CREATE INDEX …` 줄이
`Init runner` 줄보다 앞에 있는 것으로 확인할 수 있습니다.

삽입, 검색, QPS·Recall 계산은 모두 VectorDBBench 의 코드가 수행합니다. 키트는 명령을 반복 실행하고 결과 파일을 모을 뿐입니다.
실제 적용된 설정은 회차마다 `command.txt` 에 기록됩니다.

### 3.4 지표 4 — Failover 후 마스터-대기 노드 간 벡터 데이터 정합성

지표 4, 5 는 마스터 노드와 대기 노드 사이에서 측정합니다. 노드 하나는 Altibase 하나이고, 노드를 어디에 두었는지
(서버 2대 / 서버 1대의 컨테이너 2개 / 수동 설치 서버 1대의 인스턴스 2개)는 종합 결과표의 "노드 배치" 줄,
`summary.json` 의 `nodes`, `command.txt` 의 `ALTIBASE_MASTER_*`, `ALTIBASE_STANDBY_*` 값으로 확인할 수 있습니다.
`output.log` 첫머리에도 테스트 프로그램이 찍은 두 노드의 주소(`master s1: …`, `standby s2: …`)가 있습니다.

| 항목 | 내용 |
|---|---|
| 측정 방법 | `tests/altibase_failback_sync.py`. 동기(EAGER) 양방향 복제 상태에서 마스터에 초당 약 500 row 를 삽입하는 도중 마스터 Altibase 프로세스를 kill → 대기노드 전체 row 덤프 → 마스터 재기동 → 마스터 전체 row 덤프 → 비교 |
| 회차 값 | 일치율 = 두 덤프 파일에 **동일하게** 존재하는 row 수 ÷ 두 파일 중 row 수가 많은 쪽 × 100 |
| 원천자료 | `altibase_failback_out/cycle_NN_standby_before.tsv`, `cycle_NN_master_after.tsv`. 한 줄이 한 row (`id\|[벡터값…]`), id 순 정렬 |
| 결과표 값 | 10개 회차 일치율의 산술평균 |
| 합격 기준 | 100 % (모든 회차에서 두 파일이 완전히 동일) |

직접 확인 (출력이 없으면 두 파일이 동일):

```bash
for i in 01 02 03 04 05 06 07 08 09 10; do diff -q results/repl_sync/altibase_failback_out/cycle_${i}_standby_before.tsv results/repl_sync/altibase_failback_out/cycle_${i}_master_after.tsv; done
```

row 수 확인:

```bash
wc -l results/repl_sync/altibase_failback_out/*.tsv
```

삽입 속도는 `output.log` 의 `ran ~6.176s, ~2900 rows committed (~459 rows/sec total)` 줄에서 확인합니다.

### 3.5 지표 5 — 벡터 데이터 복제 지연 시간

| 항목 | 내용 |
|---|---|
| 측정 방법 | `tests/altibase_async_repl_timing.py`. 비동기(LAZY, Altibase 기본) 복제 상태에서 마스터에 1,000 row 를 한 번에 삽입(1 commit). 삽입이 끝난 시각부터 대기노드의 `COUNT(*)` 가 목표 row 수에 도달한 시각까지를 0.001초 간격으로 확인하여 측정 |
| 회차 값 | `output.log` 의 `cycle NN: insert …s \| replicate 0.010s \| total …s` 줄의 **replicate** 값 (초) |
| 결과표 값 | 10개 회차 값의 산술평균 |
| 합격 기준 | 1 초 이내 |

직접 확인:

```bash
grep "cycle" results/repl_lag/output.log
```

## 4. 테스트 환경 기록

`results/env/client_sysinfo.txt`, `server_sysinfo.txt` 에 다음이 기록됩니다.

- OS, 커널, CPU 모델과 코어 수(`lscpu`), 메모리(`free`), 디스크
- VectorDBBench 의 git commit (어느 버전의 테스트 프로그램으로 측정했는지)
- 사용한 서버 이미지 이름
- 테스트에 적용된 설정값 전체

Docker 방식에서는 컨테이너 안에서 본 값입니다. Linux 장비에서는 장비의 CPU·메모리가 그대로 보입니다.

`server_sysinfo.txt` 는 이중화 마스터 노드 컨테이너(`avt-repl1`)에서 기록한 것으로, 벤치마크 DB 컨테이너(`avt-db`)와 같은 장비입니다.

## 5. 결과를 제출용으로 묶기

```bash
tar czf altivector-test-results.tar.gz results
```
