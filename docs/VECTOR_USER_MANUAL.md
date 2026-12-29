# Altibase 벡터(VECTOR·HNSW) 사용자 매뉴얼

적용 버전: Altibase 7.2.0.0.0 (벡터 기능 포함) · 2026-12-29 개정

## 1. 소개

Altibase 벡터 기능은 임베딩 벡터를 `VECTOR` 타입 컬럼에 저장하고, HNSW 인덱스로 가장 가까운 K개 행을 빠르게 찾는 기능이다. 이 매뉴얼은 SQL 사용자와 DBA를 대상으로 한다.

| 기능 | 내용 |
| --- | --- |
| `VECTOR(n)` 데이터타입 | 1 \~ 8000차원의 단정밀도 실수 벡터 |
| 거리 함수 | `L2_DISTANCE`, `L1_DISTANCE`, `COSINE_DISTANCE`, `INNER_PRODUCT` |
| 보조 함수 | `VECTOR_DIMS`, `VECTOR_NORM` |
| HNSW 인덱스 | 근사 최근접 이웃(ANN) 탐색용 인덱스 |
| KNN 질의 | `ORDER BY 거리함수 LIMIT k` 형태의 질의를 인덱스로 처리 |
| 이중화 | VECTOR 컬럼의 LAZY·EAGER 이중화 |

HNSW 탐색은 근사 탐색이다. 정확한 최근접 이웃을 놓칠 수 있으며, 재현율은 7장의 `HNSW_EF_SEARCH`로 조절한다. 정확한 결과가 필요하면 `FULL SCAN` 힌트를 쓴다.

서버는 AVX2와 FMA 명령을 지원하는 x86-64 CPU에서만 시작한다. 지원하지 않는 CPU에서는 시작할 때 메시지를 내고 종료한다.

## 2. 빠른 시작

테이블을 만들고, 벡터를 넣고, 인덱스를 만든 뒤 KNN 질의를 실행하는 최소 예제다.

```sql
-- 1. VECTOR 컬럼이 있는 테이블
CREATE TABLE docs (
    id  INTEGER PRIMARY KEY,
    vec VECTOR(3)
);

-- 2. 벡터는 '[v1, v2, ...]' 문자열로 입력
INSERT INTO docs VALUES (1, '[1.0, 2.0, 3.0]');
INSERT INTO docs VALUES (2, '[4.0, 5.0, 6.0]');
INSERT INTO docs VALUES (3, '[7.0, 8.0, 9.0]');

-- 3. HNSW 인덱스 (DISTANCE는 필수)
CREATE INDEX idx_docs_vec ON docs (vec)
    INDEXTYPE IS HNSW WITH (DISTANCE='L2');

-- 4. 가장 가까운 2건
SELECT id, L2_DISTANCE(vec, '[3.0, 3.0, 3.0]') AS dist
  FROM docs
 ORDER BY dist
 LIMIT 2;
```

인덱스가 쓰였는지는 실행 계획으로 확인한다.

```sql
ALTER SESSION SET EXPLAIN PLAN = ON;
```

```
SCAN ( TABLE: SYS.DOCS, INDEX: SYS.IDX_DOCS_VEC, K-NN SCAN (K=2, ef_search=40), ... )
```

`SCAN` 줄에 `K-NN SCAN`이 보이면 HNSW 인덱스로 처리된 것이고, `FULL SCAN`이 보이면 전체 행을 읽어 정렬한 것이다. 그 위의 `SORT`나 `LIMIT-SORT` 줄은 두 경우 모두 나타나므로 판단 기준이 아니다.

## 3. VECTOR 데이터타입

`VECTOR(n)`은 4바이트 실수 n개를 저장하는 고정 길이 타입이다.

### 3.1 선언

```sql
CREATE TABLE items (
    id        INTEGER PRIMARY KEY,
    embedding VECTOR(768)
);
```

| 항목 | 값 |
| --- | --- |
| 차원 범위 | 1 \~ 8000 |
| 원소 타입 | 4바이트 단정밀도 실수 (유효숫자 약 7자리) |
| 행당 저장 크기 | 8 + 4 × n 바이트 (값이 NULL이어도 같은 공간 차지) |
| 차원 생략 (`VECTOR`) | `VECTOR(8000)`으로 선언됨. 행당 32,008바이트. 8000차원 이하의 어떤 차원의 값이든 받는다 |

차원은 되도록 명시한다. 생략하면 행마다 최대 크기를 차지하고, HNSW 인덱스를 만들 수 있는 차원 범위도 벗어나기 쉽다.

### 3.2 행 크기 한계

고정 길이 행은 한 페이지에 들어가야 한다. VECTOR 컬럼의 합이 한계를 넘으면 테이블 생성이 실패한다.

| 선언 | 결과 |
| --- | --- |
| `(id INTEGER, v VECTOR(8000))` | 성공 |
| `(v VECTOR(8001))` | ERR-2100E: Invalid data type precision |
| `(a VECTOR(8000), b VECTOR(8000))` | ERR-31233: The fixed record size exceeds the page size. |
| `(v VECTOR(8000), c CHAR(2000))` | ERR-31233 |
| `(a VECTOR(4000), b VECTOR(4000))` | 성공 |

### 3.3 벡터 리터럴

벡터 값은 대괄호로 감싼 숫자 목록을 문자열로 쓴다.

```sql
INSERT INTO items VALUES (1, '[0.12, -3.4, 5e-2]');
INSERT INTO items VALUES (2, NULL);
```

- `[`로 시작해 `]`로 끝나야 한다. 숫자와 쉼표 주위의 공백은 허용된다.
- 정수, 소수, 지수 표기(`1e-3`)를 쓸 수 있다.
- 형식 검사는 엄격하다. 마지막 쉼표(`[1,2,]`), `]` 뒤의 문자(`[1,2]x`), 잘못된 숫자(`1.2.3`), `NaN`·`Inf`·16진 표기는 오류다(Invalid literal).
- 단정밀도 범위를 넘는 원소(`1e39`)는 값 초과 오류다. 무한대로 저장되지 않는다.
- 원소가 없는 `[]`는 오류다. 값이 없으면 `NULL`을 쓴다.
- 원소 수는 컬럼 차원과 같아야 한다. 다르면 오류다(Invalid data type precision).
- `NaN`과 무한대는 바이너리 바인드 등 다른 입력 경로에서도 거부된다. 저장된 벡터의 원소는 항상 유한한 실수다.
- `::VECTOR` 같은 캐스트 구문은 없다. 문자열이 VECTOR 자리에 오면 자동 변환된다.
- 문자열 연결로 벡터를 만들 수 있다.

```sql
INSERT INTO items
SELECT LEVEL, '[' || LEVEL || ',' || LEVEL || ',' || LEVEL || ']'
  FROM DUAL CONNECT BY LEVEL <= 10000;
```

### 3.4 조회 시 표시

- VECTOR 컬럼은 `[1, 2, 3]` 형태의 문자열로 반환된다.
- 각 원소는 유효숫자 6자리로 표시된다. 저장된 값보다 정밀도가 낮게 보일 수 있다.
- 문자열 길이는 32,000자로 제한된다. 차원이 큰 벡터는 뒤가 `, ...]`로 잘린다.
- iSQL은 컬럼을 기본 200자 폭으로 보여준다. `SET COLSIZE`나 `COLUMN ... FORMAT aN`으로 넓힌다.
- 저장된 값을 그대로 받으려면 `VARBYTE`로 변환한다. 결과는 float32 원소를 이어 붙인 4 × 차원 바이트다.

```sql
SELECT id, CAST(vec AS VARBYTE(12)) FROM docs;   -- VECTOR(3): 4 × 3 = 12바이트
```

### 3.5 VECTOR 컬럼으로 할 수 없는 것

| 구문 | 결과 |
| --- | --- |
| `WHERE a = b`, `<`, `>`, `IN`, `BETWEEN` (VECTOR 간 비교) | 오류 |
| `ORDER BY vec`, `GROUP BY vec` | 오류 |
| `SELECT DISTINCT vec`, `UNION`, `INTERSECT`, `MINUS` | 오류 (`UNION ALL`은 가능) |
| 유니크 인덱스, 복합 HNSW 인덱스 | 지원하지 않음 |

`WHERE vec IS NULL`과 `ORDER BY 거리함수(vec, ...)`는 사용할 수 있다.

## 4. 벡터 함수

거리 함수 네 개와 보조 함수 두 개를 제공한다. `<->` 같은 거리 연산자는 없으므로 항상 함수로 쓴다.

| 함수 | 반환 | 의미 | 값의 해석 |
| --- | --- | --- | --- |
| `L2_DISTANCE(a, b)` | DOUBLE | 유클리드 거리 √Σ(aᵢ − bᵢ)² | 작을수록 가까움 |
| `L1_DISTANCE(a, b)` | DOUBLE | 맨해튼 거리 Σ\|aᵢ − bᵢ\| | 작을수록 가까움 |
| `COSINE_DISTANCE(a, b)` | DOUBLE | 1 − 코사인 유사도, 범위 0 \~ 2 | 작을수록 방향이 비슷함 |
| `INNER_PRODUCT(a, b)` | DOUBLE | 내적에 −1을 곱한 값 | 작을수록(더 음수일수록) 내적이 큼 |
| `VECTOR_DIMS(a)` | INTEGER | 차원 수 |  |
| `VECTOR_NORM(a)` | DOUBLE | 벡터 길이 √Σaᵢ² |  |

```sql
SELECT id,
       L2_DISTANCE(vec, '[9, 9, 9]')     AS l2,
       COSINE_DISTANCE(vec, '[9, 9, 9]') AS cos,
       VECTOR_DIMS(vec)                  AS dims
  FROM docs;
```

### 4.1 알아 둘 점

- `INNER_PRODUCT`는 부호가 반대다. 두 벡터의 내적이 14이면 −14를 반환한다. 오름차순 정렬로 내적이 큰 행을 먼저 얻기 위한 설계다. 실제 내적 값이 필요하면 `-INNER_PRODUCT(a, b)`로 쓴다.
- 인자가 NULL이면 결과는 NULL이다.
- `COSINE_DISTANCE`는 어느 한쪽이 영벡터이면 NULL을 반환한다. COSINE 인덱스에서 영벡터 행은 가장 먼 것으로 취급된다.
- `VECTOR_DIMS`는 값의 실제 차원을 돌려준다. 차원을 생략한 컬럼에서 행마다 차원을 확인할 때 쓴다.
- 두 벡터의 차원이 다르면 오류다 (Invalid data type precision).
- 문자열 리터럴을 인자로 바로 쓸 수 있다. 내부에서 VECTOR로 변환된다.
- 계산은 단정밀도로 누적한다. 차원이 크면 배정밀도 계산과 끝자리가 다를 수 있다.

## 5. HNSW 인덱스

HNSW 인덱스는 VECTOR 컬럼 하나에 만들며, 생성할 때 거리 메트릭을 반드시 지정한다.

### 5.1 구문

```sql
CREATE INDEX 인덱스명 ON 테이블명 (벡터컬럼)
    INDEXTYPE IS HNSW
    WITH (DISTANCE='메트릭' [, M=정수] [, EFCONSTRUCTION=정수])
    [PARALLEL 정수];
```

```sql
CREATE INDEX idx1 ON docs (vec) INDEXTYPE IS HNSW WITH (DISTANCE='L2');

CREATE INDEX idx2 ON docs (vec) INDEXTYPE IS HNSW
    WITH (DISTANCE='COSINE', M=16, EFCONSTRUCTION=64) PARALLEL 8;
```

### 5.2 옵션

| 옵션 | 필수 | 값 | 기본값 | 설명 |
| --- | --- | --- | --- | --- |
| `DISTANCE` | 예 | `'L2'`, `'L1'`, `'COSINE'`, `'INNER'` | 없음 | 인덱스가 사용할 거리 메트릭 |
| `M` | 아니오 | 2 \~ 128 | 16 | 노드당 최대 연결 수. 크면 재현율과 메모리 사용량이 함께 늘어남 |
| `EFCONSTRUCTION` | 아니오 | 4 \~ 1000 | 64 | 구축 시 후보 수. 크면 인덱스 품질이 좋아지고 생성이 느려짐 |
| `PARALLEL` | 아니오 | 정수 | `INDEX_BUILD_THREAD_COUNT` 프로퍼티 | 인덱스 생성 스레드 수 |

- `EFCONSTRUCTION`은 `EF_CONSTRUCTION`으로도 쓸 수 있다.
- `M`과 `EFCONSTRUCTION`은 표의 전 범위를 쓸 수 있다. 값이 클수록 생성 시간과 메모리 사용량이 늘어난다.
- `DISTANCE` 값은 대소문자를 가리지 않는다(`'l2'`, `'Cosine'`).
- 옵션의 순서는 자유롭다.
- 범위를 벗어난 값, 알 수 없는 옵션 이름, 알 수 없는 메트릭은 구문 오류다.
- `WITH` 절을 생략하면 “HNSW index requires DISTANCE parameter to be specified.” 오류가 난다.

### 5.3 메트릭과 거리 함수의 대응

인덱스는 자신의 메트릭과 같은 거리 함수를 쓰는 질의에만 사용된다.

| DISTANCE | 인덱스가 쓰이는 함수 |
| --- | --- |
| `'L2'` | `L2_DISTANCE` |
| `'L1'` | `L1_DISTANCE` |
| `'COSINE'` | `COSINE_DISTANCE` |
| `'INNER'` | `INNER_PRODUCT` |

여러 거리 함수로 검색하려면 같은 컬럼에 메트릭별 인덱스를 따로 만든다.

### 5.4 테이블 종류별 지원

| 테이블 | 지원 | 비고 |
| --- | --- | --- |
| 메모리 테이블 | 예 | 모든 메트릭과 옵션 지원. 서버 재시작 시 인덱스를 다시 만듦 |
| 디스크 테이블 | 예 | 모든 메트릭과 옵션 지원. 차원 한계가 있음(아래). 재시작 시 다시 만들지 않음 |
| 휘발성 테이블, 임시 테이블 | 아니오 | 인덱스 생성 실패 |

디스크 테이블의 인덱스는 노드 하나(벡터와 이웃 목록)가 8KB 페이지 하나에 들어가야 한다. 그래서 만들 수 있는 차원이 `M`에 따라 정해지고, 넘으면 인덱스 생성이 `ERR-111B5` 오류로 실패한다. 오류 메시지에 허용되는 최대 차원이 나온다.

| `M` | 최대 차원 |
| --- | --- |
| 16 (기본값) | 1978 |
| 64 | 1882 |

차원이 더 큰 벡터는 메모리 테이블에 둔다.

디스크 테이블의 인덱스는 디스크에 보존되므로 서버를 재시작해도 다시 만들지 않는다. 서버를 이 버전으로 올리기 전에 만든 디스크 HNSW 인덱스는 `ALTER INDEX 인덱스명 REBUILD`로 한 번 다시 만든다.

메모리 테이블의 인덱스는 `INDEX_REBUILD_AT_STARTUP` 프로퍼티가 1(기본 설정)일 때 서버 시작 과정에서 다시 만들어진다. 이 값을 0으로 두면 인덱스가 구축되지 않은 상태로 남고, KNN 검색은 `ERR-11110 : The index is inconsistent` 오류로 실패한다. `ALTER INDEX 인덱스명 REBUILD`를 실행하면 다시 쓸 수 있다.

### 5.5 인덱스와 데이터 변경

- 인덱스 생성 후의 INSERT, UPDATE, DELETE는 인덱스에 자동 반영된다.
- 롤백, 삭제, 갱신 뒤의 KNN 결과는 메모리·디스크 테이블 모두 트랜잭션이 보는 테이블 내용과 일치한다.
- 벡터가 NULL인 행은 인덱스에 들어가지 않으며 KNN 결과에 나오지 않는다.
- 병렬 생성은 행이 2000개 이상일 때만 적용된다. 워커 수는 메모리 테이블이 최대 8개, 디스크 테이블이 최대 64개이며, 워커 하나가 1000행 이상을 맡도록 줄어든다.
- 디스크 테이블에서 삭제되거나 갱신된 행, 롤백된 변경이 남긴 옛 노드는 그 변경이 커밋되고 진행 중인 다른 조회가 더 이상 옛 내용을 보지 않게 된 뒤, 검색이 발견해 두었다가 이후 INSERT 때 조금씩(INSERT 한 번에 최대 2개) 자동으로 제거되고, 그 자리는 INSERT가 다시 쓴다. 삭제·갱신 뒤 INSERT 없이 조회만 한다면 자동으로는 정리되지 않는다. `ALTER INDEX 인덱스명 AGING`은 이런 노드를 한 번에 모두 제거한다(디스크 테이블 인덱스만 가능하며, 메모리 테이블 인덱스에는 `ERR-311E6`이 난다). 옛 노드는 검색 결과에는 나오지 않지만 정리되기 전까지 공간을 차지하고 탐색을 느리게 한다. 한 행의 벡터를 다른 값으로 바꿨다가 원래 값으로 되돌린 경우에 생기는 중복 노드만은 `ALTER INDEX 인덱스명 REBUILD`로 정리한다.
- `ALTER INDEX 인덱스명 AGING`은 자동으로 실행되지 않는다. 필요할 때 직접 실행한다(자동으로 일어나는 정리는 INSERT 때의 소량 제거뿐이다). 실행하는 동안 테이블에 배타(X) 잠금을 잡으므로 그 테이블의 조회와 변경이 모두 기다린다. 소요 시간은 정리할 노드 수에 비례한다. 측정 예(64차원, 노드 약 14,000개): 정리할 것이 없으면 0.02초, 삭제된 행 1,400건 정리에 2.7초, 갱신된 행 2,000건의 옛 노드 정리에 2.7초(노드 하나에 1.3 ~ 1.9ms). 같은 인덱스의 `REBUILD`는 23초였다(역시 X 잠금). 죽은 노드가 전체의 일부일 때는 AGING이 훨씬 빠르고, 대부분이 죽었다면 REBUILD가 낫다. 변경이 커밋된 직후에는 아직 죽은 것으로 판정되지 않을 수 있다(진행 중인 조회보다 오래되어야 하며, 그 기준은 주기적으로 갱신된다).
- 메모리 테이블에서 삭제된 행이 쓰던 인덱스 메모리는 이후 INSERT가 다시 쓴다. 재사용은 삭제와 INSERT가 이어지는 동안 조금씩 진행되므로 바로 되지는 않는다. 운영체제로 반환되는 것은 인덱스를 삭제하거나 다시 만들 때이다. 메모리 테이블의 KNN 검색은 동시에 실행되는 INSERT·DELETE에 막히지 않는다.
- `ALTER INDEX ... REBUILD`, `TRUNCATE TABLE`, 컬럼 추가·삭제처럼 인덱스를 다시 만드는 명령은 `DISTANCE`, `M`, `EFCONSTRUCTION`을 그대로 유지한다.
- `INDEXTYPE IS HNSW`를 빼고 VECTOR 컬럼에 `CREATE INDEX`를 실행하면 B-tree 인덱스가 만들어진다. 이 인덱스는 KNN 검색에 쓰이지 않는다.

### 5.6 삭제

```sql
DROP INDEX idx1;
```

`IF EXISTS` 구문은 없다.

## 6. KNN 검색 질의

KNN(K-최근접 이웃) 검색은 질의 벡터에 가장 가까운 K개 행을 찾는다. 전용 구문은 없고, 옵티마이저가 `ORDER BY 거리함수 ... LIMIT K` 형태를 알아보고 HNSW 인덱스를 쓴다. `LIMIT`이 없으면 인덱스를 쓰지 않는다.

### 6.1 기본 형태

```sql
SELECT id, L2_DISTANCE(vec, '[9, 9, 9]') AS dist
  FROM docs
 ORDER BY dist
 LIMIT 5;
```

`ORDER BY`에는 별칭(`dist`)을 써도 되고 거리 함수 식을 그대로 써도 된다.

### 6.2 인덱스가 쓰이는 조건

다음을 모두 만족해야 HNSW 인덱스로 검색한다. 하나라도 어긋나면 전체 스캔 후 정렬로 처리되며, 결과는 정확하지만 느리다.

| 조건 | 어긋나는 예 |
| --- | --- |
| `ORDER BY ... LIMIT`이 그 테이블을 직접 읽는 SELECT 질의 블록에 있다 | `DELETE`, `UPDATE`, 집합 연산(`UNION` 등)으로 묶인 질의. 인라인 뷰나 서브쿼리는 그 안의 블록이 조건을 모두 만족하면 그 블록에 적용된다 |
| FROM에 테이블이 하나다 | 조인 |
| 집계나 중복 제거가 없다 | `GROUP BY`, 집계 함수, `DISTINCT`, 분석 함수, 계층 질의, `ROWNUM`, `TOP`, `FOR UPDATE` |
| 정렬 키가 거리 함수 하나뿐이다 | `ORDER BY dist, id` |
| 오름차순이다 | `ORDER BY dist DESC` |
| `LIMIT`이 상수이고 K가 1000 이하다 | `LIMIT` 없음, `LIMIT 5000`, `LIMIT ?` |
| 거리 함수의 인자 하나가 그 테이블의 벡터 컬럼이고 다른 하나가 질의 벡터다 | 두 인자가 모두 컬럼 |
| 그 컬럼에 HNSW 인덱스가 있고 메트릭이 거리 함수와 같다 | L2 인덱스에 `COSINE_DISTANCE`로 질의, 다른 벡터 컬럼의 인덱스 |

벡터 컬럼은 거리 함수의 어느 쪽 인자여도 된다. `L2_DISTANCE('[9,9,9]', vec)`도 인덱스를 쓴다.

`LIMIT`을 생략하면 전체 스캔으로 모든 행을 거리 순으로 돌려준다. 결과가 잘리지 않는다.

`LIMIT 시작, 개수` 형태에서는 K가 `시작 − 1 + 개수`가 된다. 이 값이 1000 이하이면 인덱스를 쓰고 올바른 구간을 돌려준다. 넘으면 전체 스캔이다.

조건을 모두 만족해도 옵티마이저가 비용을 비교해 전체 스캔을 고를 수 있다. 테이블이 작거나(통계상 1000행 미만) K가 행 수에 비해 클 때 그렇다. 실제 선택은 `EXPLAIN PLAN`의 `K-NN SCAN` 표시로 확인한다.

인덱스를 쓰지 않게 하려면 `/*+ FULL SCAN(테이블) */` 또는 `/*+ NO INDEX(테이블 인덱스명) */` 힌트를 쓴다.

질의 벡터의 차원이 컬럼과 다르면 오류다(Invalid data type precision). 질의 벡터가 NULL이면 거리가 모두 NULL이어서 순서가 정해지지 않으며, 임의의 K행이 나온다.

### 6.3 실행 계획 확인

```sql
ALTER SESSION SET EXPLAIN PLAN = ON;
```

HNSW 인덱스를 쓰면 `SCAN` 줄에 `K-NN SCAN (K=5, ef_search=40)`이 나타나고, 쓰지 않으면 `FULL SCAN`이 나타난다. `SORT`나 `LIMIT-SORT`는 두 경우 모두 나타난다.

### 6.4 WHERE 조건과 함께 쓰기

```sql
SELECT /*+ HNSW_EF_SEARCH(1000) HNSW_OVERSAMPLE_FACTOR(500) */
       id, age, L2_DISTANCE(vec, '[100, 100, 100]') AS dist
  FROM people
 WHERE age < 30
 ORDER BY dist
 LIMIT 2;
```

조건은 인덱스 탐색 뒤에 적용된다. 인덱스에서 후보를 가져와 조건으로 거른 뒤 K개를 돌려준다. 메모리 테이블과 디스크 테이블이 같은 방식으로 동작한다.

- WHERE 조건이 있으면 인덱스에 K × `HNSW_OVERSAMPLE_FACTOR`개(최대 1000)의 후보를 요청한다. 조건이 없으면 K개만 요청한다.
- 탐색 폭은 `HNSW_EF_SEARCH`와 요청한 후보 수 중 큰 값이다. 따라서 `HNSW_OVERSAMPLE_FACTOR`만 올려도 후보가 늘어난다.

그래서 다음을 알아 두어야 한다.

- 조건을 통과하는 행이 드물면 K개보다 적게 반환될 수 있다. 테이블에 조건을 만족하는 행이 더 있어도 그렇다. 인덱스는 요청받은 후보만 검사하고 다시 탐색하지 않기 때문이다. 예를 들어 메모리 테이블에서 전체의 10%가 통과하는 조건과 `LIMIT 10`(기본 배수 10)으로 12,000번 조회했을 때 10행을 모두 받은 것은 6,654번이었고 한 번은 0행이었다. 이때는 `HNSW_OVERSAMPLE_FACTOR`를 올리고, 반드시 K행이 필요하면 `FULL SCAN` 힌트를 쓴다.
- 후보는 어떤 설정에서도 1000개를 넘지 않는다.
- 조건이 매우 선택적이면 `/*+ FULL SCAN(테이블) */` 힌트로 정확 검색을 하는 편이 낫다.

### 6.5 근사 검색과 정확 검색

HNSW 검색은 근사 검색이다. 실제 최근접 행 일부가 빠질 수 있다. 정확한 결과가 필요하면 인덱스를 쓰지 않게 한다.

```sql
SELECT /*+ FULL SCAN(docs) */ id, L2_DISTANCE(vec, '[9, 9, 9]') AS dist
  FROM docs
 ORDER BY dist
 LIMIT 5;
```

재현율을 확인하려면 같은 질의를 힌트 유무로 두 번 실행해 결과를 비교한다.

## 7. 튜닝: 프로퍼티와 힌트

### 7.1 검색 파라미터

| 이름 | 기본값 | 범위 | 의미 |
| --- | --- | --- | --- |
| `HNSW_EF_SEARCH` | 40 | 1 \~ 1000 | 탐색 중 유지하는 후보 수. 크면 재현율이 오르고 느려짐 |
| `HNSW_OVERSAMPLE_FACTOR` | 10 | 1 \~ 1000 | WHERE 조건이 있을 때 K의 몇 배를 인덱스에 요청할지 |

실제 탐색 폭은 `HNSW_EF_SEARCH`와 인덱스에 요청하는 후보 수(WHERE 조건이 없으면 K, 있으면 K × `HNSW_OVERSAMPLE_FACTOR`) 중 큰 값이며 1000을 넘지 않는다.

### 7.2 설정 방법

세 가지 수준에서 설정하며, 좁은 범위가 우선한다: 힌트 > 세션 > 시스템. 세션은 접속할 때 시스템 값을 복사해 가지므로, `ALTER SYSTEM SET`은 그 뒤에 접속하는 세션부터 적용된다. 명령을 실행한 세션을 포함해 이미 접속한 세션은 `ALTER SESSION SET`으로 바꾼다.

```sql
-- 시스템 (이후 접속하는 세션부터)
ALTER SYSTEM SET HNSW_EF_SEARCH = 100;

-- 현재 세션
ALTER SESSION SET HNSW_EF_SEARCH = 200;
ALTER SESSION SET HNSW_OVERSAMPLE_FACTOR = 50;

-- 질의 하나
SELECT /*+ HNSW_EF_SEARCH(400) HNSW_OVERSAMPLE_FACTOR(20) */
       id, L2_DISTANCE(vec, '[9, 9, 9]') AS dist
  FROM docs ORDER BY dist LIMIT 10;
```

두 힌트 모두 값이 1000을 넘으면 1000으로 처리되고, 1 미만이면 무시된다.

### 7.3 증상별 조정

| 증상 | 조정 |
| --- | --- |
| 결과에 가까운 행이 빠진다 | `HNSW_EF_SEARCH`를 올린다. 부족하면 `M`, `EFCONSTRUCTION`을 키워 인덱스를 다시 만든다 |
| WHERE 조건이 있을 때 K개보다 적게 나온다 | `HNSW_OVERSAMPLE_FACTOR`를 올리거나 `FULL SCAN` 힌트를 쓴다 |
| 디스크 테이블에서 갱신·삭제 뒤 검색이 느려졌다 | `ALTER INDEX ... AGING`으로 옛 노드를 정리한다. 그래도 느리면 `ALTER INDEX ... REBUILD` |
| 검색이 느리다 | `HNSW_EF_SEARCH`를 내린다 |
| 인덱스 생성이 느리다 | `PARALLEL`을 지정하거나 `EFCONSTRUCTION`을 내린다. 참고 측정값(64차원, 기본 파라미터): 메모리 테이블 20,000행 0.7초, 디스크 테이블 5,000행 9초(`PARALLEL 4`는 4.5초), 디스크 테이블 20,000행 48초. 디스크 테이블의 단건 INSERT는 초당 약 370건이었다 |
| 메모리 사용량이 크다 | `M`을 내린다 |

`M`과 `EFCONSTRUCTION`은 인덱스를 만들 때 정해지므로, 바꾸려면 인덱스를 삭제하고 다시 만든다. `ALTER INDEX ... REBUILD`는 기존 값을 유지한다.

## 8. 이중화에서 VECTOR 사용

VECTOR 컬럼이 있는 테이블도 이중화할 수 있다. LAZY와 EAGER 모드를 모두 지원한다.

### 8.1 요구 사항

- 양쪽 서버가 모두 VECTOR를 지원하는 버전이어야 한다 (이중화 프로토콜 7.4.3 이상). VECTOR 컬럼이 있는 테이블은 이중화를 시작할 때 서버가 상대 버전을 검사하고, 맞지 않으면 시작이 실패한다.
- 양쪽 테이블의 VECTOR 컬럼은 선언한 차원이 같아야 한다. `VECTOR(3)`과 `VECTOR(4)`는 이중화되지 않는다.
- SQL 반영 모드는 VECTOR 컬럼에 쓸 수 없다. `REPLICATION_FORCE_SQL_APPLY_ENABLE`을 켜지 않는다.
- 차원을 생략한 `VECTOR` 컬럼도 이중화된다. 행마다 차원이 달라도 값 그대로 전달된다. 양쪽 모두 차원을 생략해 선언해야 한다.
- 사전 압축을 적용한 VECTOR 컬럼은 이중화할 수 없다.
- 전송 중 길이나 차원이 맞지 않는 VECTOR 값이 발견되면 이중화가 오류를 기록하고 멈춘다. 서버는 내려가지 않는다. 원인을 고친 뒤 이중화를 다시 시작한다.

### 8.2 HNSW 인덱스는 이중화되지 않는다

이중화는 벡터 값만 전달한다. HNSW 인덱스는 서버마다 따로 만들어야 하며, 각 서버가 전달받은 행을 자기 인덱스에 반영한다.

```sql
-- 양쪽 서버에서 각각 실행
CREATE TABLE docs (id INTEGER PRIMARY KEY, vec VECTOR(3));
CREATE INDEX docs_vec_idx ON docs (vec) INDEXTYPE IS HNSW WITH (DISTANCE='L2');

-- 양쪽 서버에서 각각 실행 (상대 서버의 주소와 이중화 포트 지정)
CREATE REPLICATION rep1 WITH '상대 서버 주소', 31122
    FROM sys.docs TO sys.docs;

-- 데이터를 보내는 서버에서
ALTER REPLICATION rep1 START;
```

이 때문에 두 서버의 KNN 결과가 조금 다를 수 있다. 데이터는 같지만 그래프는 삽입 순서와 난수에 따라 달라지고, 검색은 근사이기 때문이다. 인덱스 옵션(`M`, `DISTANCE` 등)을 서버마다 다르게 주는 것도 가능하다.

## 9. 클라이언트 프로그래밍

### 9.1 조회

VECTOR 컬럼은 클라이언트에 항상 문자열로 전달된다. 형식은 `[1, 2.5, 3]`이며 각 원소는 유효숫자 6자리로 표시된다. 문자열은 최대 32000자이고, 넘치면 `, ...]`로 끝난다. 원본 값이 그대로 필요하면 `CAST(vec AS VARBYTE(4 × 차원))`으로 조회한다. 리틀 엔디언 float32 배열이 바이너리로 온다.

isql은 기본으로 앞 200자만 보여 준다. 더 보려면 컬럼 폭을 늘린다.

### 9.2 입력과 바인드

질의 벡터와 저장할 벡터를 전달하는 방법은 세 가지다.

| 방법 | 바인드 타입 | 값 |
| --- | --- | --- |
| 문자열 | `SQL_CHAR` / `SQL_VARCHAR` | `'[1.0, 2.0, 3.0]'` |
| 바이너리 | `SQL_BINARY` | 리틀 엔디언 float32 배열 (4 × 차원 바이트) |
| 전용 타입 | `SQL_C_VECTOR` / `SQL_VECTOR` (20004) | float 배열 |

세 방법 모두 NULL 바인드, 여러 파라미터, 배열 바인드를 쓸 수 있다. 바이너리와 전용 타입은 길이가 4의 배수이고 컬럼 차원과 맞아야 하며, `NaN`이나 무한대 원소가 있으면 오류다.

호스트 변수(`?`)는 `ORDER BY`의 거리 함수와 SELECT 목록의 거리 함수에 모두 쓸 수 있다. 호스트 변수를 써도 HNSW 인덱스가 사용된다.

### 9.3 Python(pyodbc) 예

```python
import struct
import pyodbc

conn = pyodbc.connect("DSN=altibase")
cur = conn.cursor()

query = struct.pack("<3f", 9.0, 9.0, 9.0)      # float32 3개, 리틀 엔디언

cur.execute(
    "SELECT id, L2_DISTANCE(vec, ?) AS dist "
    "FROM docs ORDER BY L2_DISTANCE(vec, ?) LIMIT 5",
    query, query)

for row in cur.fetchall():
    print(row.id, row.dist)
```

문자열로 바인드하려면 `query = "[9, 9, 9]"`로 바꾸면 된다.

### 9.4 지원 범위

| 인터페이스 | VECTOR 사용 |
| --- | --- |
| ODBC/CLI (C 프로그램), isql | 지원. 9.2절의 세 가지 바인드 방법을 모두 쓸 수 있다 |
| pyodbc | 지원. 문자열 또는 바이트(float32 리틀 엔디언) 바인드로 벡터를 넣고 호스트 변수 질의 벡터로 검색한다 |
| iLoader, aexport | VECTOR 전용 형식이 없으므로 문자열(`'[1, 2, 3]'`)로 주고받는다 |
| JDBC | 지원 대상이 아니다 |

pyodbc로 `CAST(vec AS VARBYTE(n))`을 읽으려면 `conn.add_output_converter(20003, lambda raw: raw)`를 먼저 등록한다. 드라이버가 VARBYTE를 타입 번호 20003으로 알리기 때문이다.

## 10. 제약 사항과 다른 DBMS와의 차이

### 10.1 제약 사항

| 항목 | 제약 |
| --- | --- |
| 차원 | 1 \~ 8000. 생략하면 8000 |
| 저장 | 고정 길이. 행마다 8 + 4 × 차원 바이트를 차지하며 실제 벡터 길이와 무관 |
| 행 크기 | 메모리 테이블의 고정 레코드는 한 페이지(약 32KB)를 넘을 수 없다. `VECTOR(8000)` 컬럼 두 개는 한 테이블에 둘 수 없다 |
| 원소 타입 | 단정밀도 실수(float32)만 |
| 벡터 원소 | 유한한 실수만. `NaN`, 무한대 불가 |
| KNN의 K | 1000 이하. 넘거나 `LIMIT`이 없으면 전체 스캔 |
| KNN 적용 범위 | `ORDER BY 거리 LIMIT k`가 단일 테이블을 직접 읽는 SELECT 블록만. 조인·집계·집합 연산에서는 전체 스캔 (인라인 뷰는 뷰 안의 블록 기준) |
| WHERE 조건이 있는 KNN | 후보는 K × `HNSW_OVERSAMPLE_FACTOR`, 최대 1000개. K개보다 적게 반환될 수 있음 |
| NULL 벡터 행 | 인덱스에 없어 K-NN 스캔 결과에 나오지 않음 |
| 디스크 테이블 HNSW | 차원 한계가 `M`에 따라 정해짐(M=16에서 1978, M=64에서 1882). 삭제·갱신된 행의 옛 노드는 이후 INSERT 때 조금씩 또는 `ALTER INDEX ... AGING`으로 제거 |
| 휘발성·임시 테이블 | HNSW 인덱스 불가 |
| 메모리 테이블 HNSW | 서버 시작 때마다 다시 구축되므로 데이터가 많으면 시작이 느려짐(`INDEX_REBUILD_AT_STARTUP`이 0이면 구축되지 않아 KNN이 `ERR-11110`으로 실패). 삭제된 행이 쓰던 인덱스 메모리는 재사용되지만 운영체제로는 인덱스를 삭제하거나 다시 만들 때까지 반환되지 않음 |
| 인덱스 컬럼 | VECTOR 컬럼 하나. 복합 인덱스 불가 |
| 이중화 | HNSW 인덱스는 전달되지 않음. SQL 반영 모드 불가. 양쪽 프로토콜 7.4.3 이상 |
| 프로퍼티 | `ALTER SYSTEM SET HNSW_*`는 이후 접속하는 세션부터 적용 |
| CPU | AVX2와 FMA를 지원하는 x86-64 |

### 10.2 pgvector와의 차이

PostgreSQL pgvector에 익숙한 사용자가 자주 틀리는 부분이다.

| pgvector | Altibase |
| --- | --- |
| `'[1,2,3]'::vector` | `'[1,2,3]'` (캐스트 구문 없음) |
| `vec <-> '[...]'` | `L2_DISTANCE(vec, '[...]')` |
| `vec <=> '[...]'` | `COSINE_DISTANCE(vec, '[...]')` |
| `vec <#> '[...]'` | `INNER_PRODUCT(vec, '[...]')` (둘 다 음수 내적) |
| `vec <+> '[...]'` | `L1_DISTANCE(vec, '[...]')` |
| `CREATE INDEX ... USING hnsw (vec vector_l2_ops)` | `CREATE INDEX ... (vec) INDEXTYPE IS HNSW WITH (DISTANCE='L2')` |
| `WITH (m = 16, ef_construction = 64)` | `WITH (DISTANCE='L2', M=16, EFCONSTRUCTION=64)` |
| `SET hnsw.ef_search = 100` | `ALTER SESSION SET HNSW_EF_SEARCH = 100` |
| `DROP TABLE IF EXISTS t` | `DROP TABLE t` (`IF EXISTS` 없음) |
| 메트릭 생략 가능 | `DISTANCE` 필수 |

## 11. 오류 메시지와 문제 해결

### 11.1 오류 메시지

| 메시지 | 원인 | 조치 |
| --- | --- | --- |
| `ERR-2100E : Invalid data type precision` | 차원이 1 \~ 8000을 벗어났거나, 값의 차원이 컬럼 또는 상대 벡터와 다르다 | 차원을 맞춘다 |
| `ERR-31233 : The fixed record size exceeds the page size.` | 테이블의 고정 컬럼 크기 합이 한 페이지를 넘는다 | 차원을 줄이거나 벡터 컬럼을 다른 테이블로 나눈다 |
| Invalid literal (INSERT, 질의 벡터) | 벡터 리터럴의 형식이 틀렸다 | 3.3절의 규칙을 확인한다 |
| `ERR-111B5 : The dimension (n) of the vector column is too large for a disk HNSW index with M=m. The maximum dimension is k.` | 디스크 테이블 HNSW 인덱스의 노드가 한 페이지에 들어가지 않는다 | `M`을 줄이거나 차원을 줄이거나 메모리 테이블을 쓴다 |
| `ERR-11110 : The index is inconsistent` | 메모리 테이블 HNSW 인덱스가 서버 시작 때 구축되지 않았다(`INDEX_REBUILD_AT_STARTUP` = 0) | `ALTER INDEX 인덱스명 REBUILD`를 실행한다 |
| `HNSW index requires DISTANCE parameter to be specified.` | `INDEXTYPE IS HNSW`에 `WITH` 절이 없다 | `WITH (DISTANCE='L2')`처럼 메트릭을 지정한다 |
| 구문 오류 (CREATE INDEX) | `WITH` 절에 `DISTANCE`가 없거나, 옵션 이름·값 범위·메트릭 이름이 틀렸다 | 5.2절의 옵션 표를 확인한다 |
| 구문 오류 (`::`, `<->`, `IF EXISTS`) | Altibase에 없는 구문이다 | 10.2절의 대응 표를 따른다 |
| 지원하지 않는 인덱스 유형 오류 (CREATE INDEX) | 휘발성·임시 테이블에 HNSW 인덱스를 만들려 했다 | 메모리 또는 디스크 테이블을 쓴다 |
| 이중화 시작·반영 실패 | 양쪽 차원이 다르거나, 상대 서버가 VECTOR를 지원하지 않거나, SQL 반영 모드가 켜져 있거나, 잘못된 VECTOR 값이 발견되었다 | 8.1절의 요구 사항을 확인한다 |
| 서버가 시작하지 않고 AVX2 또는 FMA 관련 메시지를 낸다 | CPU가 필요한 명령을 지원하지 않는다 | AVX2·FMA를 지원하는 장비에서 실행한다 |

### 11.2 HNSW 인덱스가 쓰이지 않을 때

실행 계획에 `K-NN SCAN`이 없으면 순서대로 확인한다.

1. 인덱스를 `INDEXTYPE IS HNSW`로 만들었는가. 빼면 B-tree가 된다.
2. 질의의 거리 함수가 인덱스의 `DISTANCE`와 같고, 인덱스가 거리 함수에 쓴 바로 그 컬럼에 있는가.
3. `ORDER BY`의 키가 거리 함수 하나뿐이고 오름차순인가.
4. `LIMIT`이 있고 상수이며 K가 1000 이하인가. `LIMIT`이 없거나 `LIMIT ?`처럼 호스트 변수이면 쓰이지 않는다.
5. `ORDER BY ... LIMIT`이 단일 테이블을 직접 읽는 SELECT 블록에 있는가. 같은 블록에 조인, `GROUP BY`, 집계, `DISTINCT`, 집합 연산이 있으면 쓰이지 않는다.
6. `FULL SCAN`이나 `NO INDEX` 힌트가 남아 있지 않은가.
7. 통계를 수집한 테이블의 행 수가 1000개 미만이거나 K가 행 수에 비해 크면 옵티마이저가 전체 스캔을 고른다. 이 경우 전체 스캔이 더 빠르므로 문제가 아니다. 통계를 수집하지 않은 테이블은 행 수와 무관하게 인덱스가 선택될 수 있다.

### 11.3 결과가 기대와 다를 때

| 증상 | 원인과 조치 |
| --- | --- |
| 가장 가까운 행이 빠졌다 | 근사 검색의 특성이다. `HNSW_EF_SEARCH`를 올리거나 `FULL SCAN` 힌트로 비교한다 |
| K개보다 적게 나온다 | WHERE 조건이 후보를 걸러 냈다. `HNSW_OVERSAMPLE_FACTOR`를 올린다 |
| 서버 재시작 뒤 KNN이 `ERR-11110`으로 실패한다 | `INDEX_REBUILD_AT_STARTUP`이 0이면 메모리 테이블 인덱스가 구축되지 않는다. `ALTER INDEX ... REBUILD`를 실행하거나 값을 1로 두고 재시작한다 |
| 이전 버전에서 만든 디스크 테이블 인덱스의 결과에 행이 빠진다 | 옛 인덱스는 그래프 일부가 닿지 않을 수 있다. `ALTER INDEX ... REBUILD`를 한 번 실행한다 |
| 벡터가 NULL인 행이 안 나온다 | NULL 벡터는 인덱스에 없다. 전체 스캔에서는 거리가 NULL로 나온다 |
| 질의 벡터가 NULL일 때 결과가 임의의 행이다 | 거리가 모두 NULL이어서 순서가 없다. 질의 벡터를 확인한다 |
| `INNER_PRODUCT`가 음수다 | 정상이다. 내적에 −1을 곱한 값을 반환한다 |
| `COSINE_DISTANCE`가 NULL이다 | 영벡터가 포함되어 있다 |
| 조회한 벡터가 `, ...]`로 끝난다 | 문자열 32000자를 넘어 잘렸다 |
| 두 이중화 서버의 KNN 결과가 다르다 | 인덱스를 서버마다 따로 만들기 때문이다. 데이터 자체는 같다 |
