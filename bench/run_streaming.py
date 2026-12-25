#!/usr/bin/env python3
"""지표 3(스트리밍 벡터 검색 처리량) 측정.

VectorDBBench 의 StreamingPerformanceCase 를 표준 명령(vectordbbench altibasehnsw)으로 실행한다.
데이터셋의 앞쪽 STREAM_PRELOAD_ROWS 건을 속도 제한 없이 먼저 적재하고 인덱스를 만든 뒤,
나머지를 초당 STREAM_INSERT_RATE row 로 계속 삽입하면서, 그 나머지의 STREAM_SEARCH_STAGES 비율만큼
삽입된 시점마다 동시 검색 QPS 를 측정한다. 이를 REPEAT 회 반복한다.
(공식 조건: Cohere 100만 건 가운데 90만 건을 먼저 적재하고 마지막 10만 건을 초당 500 row 로 삽입.
 STREAM_PRELOAD_ROWS=0 이면 VectorDBBench 의 원래 방식대로 빈 테이블에 데이터셋 전체를 삽입한다.)

데이터셋, 삽입 속도, 측정 시점, 동시 접속 수, 인덱스 생성 시점은 모두 VectorDBBench 의 명령행 옵션으로 넘긴다.
이 스크립트는 명령을 반복 실행하고 결과 파일을 모아 정리할 뿐, VectorDBBench 의 동작을 바꾸지 않는다.

원천자료 (results/streaming/run_NN/)
  command.txt, console.log, vectordb_bench.log, vdbbench_result/result_*.json
요약: results/streaming/summary.json
"""
import glob
import os
import shlex
import subprocess
import sys

import avt_common as c

# 이름(STREAM_DATASET 에 적는 값) -> VectorDBBench 의 --dataset-with-size-type 값
DATASETS = {
    "CohereSmall": "Small Cohere (768dim, 100K)",
    "CohereMedium": "Medium Cohere (768dim, 1M)",
    "CohereLarge": "Large Cohere (768dim, 10M)",
    "OpenAISmall": "Small OpenAI (1536dim, 50K)",
    "OpenAIMedium": "Medium OpenAI (1536dim, 500K)",
    "OpenAILarge": "Large OpenAI (1536dim, 5M)",
}
# 데이터셋의 row 수 (STREAM_PRELOAD_ROWS 검사용)
DATASET_ROWS = {
    "CohereSmall": 100_000, "CohereMedium": 1_000_000, "CohereLarge": 10_000_000,
    "OpenAISmall": 50_000, "OpenAIMedium": 500_000, "OpenAILarge": 5_000_000,
}


def stream_case_config():
    name = c.env("STREAM_DATASET", "CohereMedium")
    preload = c.env_int("STREAM_PRELOAD_ROWS", 900000)
    total = DATASET_ROWS.get(name)
    if preload < 0 or preload % 100 != 0 or (total is not None and preload >= total):
        sys.exit(f"[streaming] STREAM_PRELOAD_ROWS={preload} 가 맞지 않습니다. 0 이상이고 100 의 배수이며 "
                 f"데이터셋({name}"
                 + (f", {total:,} 건" if total else "") + ")의 건수보다 작아야 합니다.\n"
                 "            작은 데이터셋으로 동작만 확인할 때는 STREAM_PRELOAD_ROWS=0 으로 두세요.")
    return {
        "dataset_with_size_type": DATASETS.get(name, name),
        "dataset_rows": total,
        "preload_rows": preload,
        "insert_rate": c.env_int("STREAM_INSERT_RATE", 500),
        "search_stages": [float(x) for x in c.env("STREAM_SEARCH_STAGES", "0.5,0.8").split(",") if x.strip()],
        "concurrencies": [int(x) for x in c.env("STREAM_CONCURRENCIES", "5,10").split(",") if x.strip()],
        "optimize_after_write": c.env("STREAM_OPTIMIZE_AFTER_WRITE", "0") == "1",
        "read_dur_after_write": c.env_int("STREAM_READ_DUR_AFTER_WRITE", 30),
    }


def precreate_index():
    return c.env("STREAM_PRECREATE_INDEX", "1") == "1"


def build_cmd(run_no):
    conn = c.altibase_conn_info()
    cfg = stream_case_config()
    cmd = [
        sys.executable, "-m", "vectordb_bench.cli.vectordbbench", "altibasehnsw",
        "--host", conn["host"], "--port", str(conn["port"]),
        "--case-type", "StreamingPerformanceCase",
        "--dataset-with-size-type", cfg["dataset_with_size_type"],
        "--streaming-insert-rate", str(cfg["insert_rate"]),
        "--streaming-search-stages", ",".join(str(x) for x in cfg["search_stages"]),
        "--streaming-concurrencies", ",".join(str(x) for x in cfg["concurrencies"]),
        "--streaming-optimize-after-write" if cfg["optimize_after_write"] else "--skip-streaming-optimize-after-write",
        "--streaming-read-dur-after-write", str(cfg["read_dur_after_write"]),
        "--k", c.env("K", "10"),
        "--m", c.env("HNSW_M", "16"),
        "--ef-construction", c.env("HNSW_EF_CONSTRUCTION", "200"),
        "--ef-search", c.env("HNSW_EF_SEARCH", "100"),
        "--db-label", "altivector",
        "--task-label", f"streaming_run_{run_no:02d}",
    ]
    if cfg["preload_rows"] > 0:
        # 앞쪽 row 를 속도 제한 없이 적재하고, 그 직후(초당 삽입을 시작하기 전)에 HNSW 인덱스를 만든다
        cmd += ["--streaming-preload-rows", str(cfg["preload_rows"]),
                "--skip-create-index-before-load", "--create-index-after-load"]
    else:
        # 삽입 전에 빈 테이블에 HNSW 인덱스를 만든다 (삽입 중의 검색이 인덱스를 쓰도록)
        cmd += ["--create-index-before-load" if precreate_index() else "--skip-create-index-before-load"]
    if c.env("HNSW_PARALLEL"):
        cmd += ["--parallel", c.env("HNSW_PARALLEL")]
    if c.env("DB_TABLESPACE"):
        cmd += ["--tablespace", c.env("DB_TABLESPACE")]
    return cmd


def check_vdbbench_version():
    """스트리밍 옵션이 있는 VectorDBBench 인지 확인한다 (없으면 옛 버전)."""
    path = os.path.join(c.vdbbench_dir(), "vectordb_bench", "cli", "cli.py")
    need = "--streaming-preload-rows" if stream_case_config()["preload_rows"] > 0 else "--streaming-insert-rate"
    with open(path, encoding="utf-8") as f:
        if need in f.read():
            return
    sys.exit(f"[streaming] 설치된 VectorDBBench 가 옛 버전입니다 ({need} 옵션 없음).\n"
             "            Docker: 벤치 이미지를 다시 빌드하세요 (avtest build).\n"
             "            수동 설치: ./manual/04_install_vectordbbench.sh 를 다시 실행하세요.")


# --------------------------------------------------------------------------- #
# 부모 프로세스: 반복 실행 + 결과 정리
# --------------------------------------------------------------------------- #
def parse_run(run_no, run_dir, rc):
    out = {"run": run_no, "exit_code": rc, "ok": False, "dir": os.path.basename(run_dir)}
    files = sorted(glob.glob(os.path.join(run_dir, "vdbbench_result", "**", "result_*.json"), recursive=True))
    if not files:
        out["error"] = "VectorDBBench 결과 JSON 이 만들어지지 않았습니다 (console.log 확인)"
        return out
    out["result_file"] = os.path.relpath(files[-1], c.results_root()).replace(os.sep, "/")
    data = c.read_json(files[-1]) or {}
    results = data.get("results") or []
    if not results:
        out["error"] = "결과 JSON 에 results 항목이 없습니다"
        return out
    res = results[0]
    m = res.get("metrics", {})
    out["label"] = res.get("label")
    stages = []
    names = m.get("st_search_stage_list") or []
    for i, st in enumerate(names):
        def at(key, i=i):
            lst = m.get(key) or []
            return lst[i] if i < len(lst) else None
        stages.append({
            "stage": st,
            "max_qps": at("st_max_qps_list_list"),
            "recall": at("st_recall_list"),
            "serial_latency_p99_s": at("st_serial_latency_p99_list"),
            "conc_num_list": at("st_conc_num_list_list"),
            "conc_qps_list": at("st_conc_qps_list_list"),
            "conc_latency_avg_list_s": at("st_conc_latency_avg_list_list"),
            "conc_failed_rate": at("st_conc_failed_rate_list"),
            "elapsed_s": at("st_search_time_list"),
        })
    out["stages"] = stages
    out["insert_duration_s"] = m.get("insert_duration")
    out["preload_rows"] = m.get("st_preload_rows", 0)
    out["preload_insert_duration_s"] = m.get("st_preload_insert_duration")
    out["preload_optimize_duration_s"] = m.get("st_preload_optimize_duration")
    out["ideal_insert_duration_s"] = m.get("st_ideal_insert_duration")
    during = [s for s in stages if s["stage"] < 100]
    out["ok"] = out["label"] == ":)" and bool(during) and all((s["max_qps"] or 0) > 0 for s in during)
    if not out["ok"]:
        out["error"] = f"삽입 중 단계의 QPS 측정값이 없습니다 (label={out['label']!r}, console.log 확인)"
    return out


def summarize(runs, planned, finished):
    ok = [r for r in runs if r.get("ok")]
    stage_avgs = []
    stage_ids = sorted({s["stage"] for r in ok for s in r["stages"]})
    for st in stage_ids:
        qps = [s["max_qps"] for r in ok for s in r["stages"] if s["stage"] == st]
        rec = [s["recall"] for r in ok for s in r["stages"] if s["stage"] == st]
        stage_avgs.append({"stage": st, "during_insert": st < 100,
                           "avg_max_qps": c.mean(qps), "avg_recall": c.mean(rec), "runs": len(qps)})
    during = [s["avg_max_qps"] for s in stage_avgs if s["during_insert"] and s["avg_max_qps"] is not None]
    return {
        "test": "streaming",
        "finished": finished,
        "time": c.now(),
        "planned_runs": planned,
        "ok_runs": len(ok),
        "params": {**stream_case_config(), "k": c.env_int("K", 10),
                   "m": c.env("HNSW_M", "16"), "ef_construction": c.env("HNSW_EF_CONSTRUCTION", "200"),
                   "ef_search": c.env("HNSW_EF_SEARCH", "100"),
                   "precreate_index": precreate_index(),
                   "tablespace": c.env("DB_TABLESPACE") or "(기본 메모리 테이블스페이스)",
                   **c.altibase_conn_info()},
        "stage_averages": stage_avgs,
        # 판정값: 삽입이 진행 중인 측정 단계들 가운데 가장 낮은 평균 QPS
        "min_avg_qps_during_insert": min(during) if during else None,
        "avg_qps_during_insert": c.mean(during),
        "runs": runs,
    }


def main():
    check_vdbbench_version()
    n = c.repeat("STREAM_REPEAT")
    d = c.fresh_test_dir("streaming")
    cfg = stream_case_config()
    pre = f"{cfg['preload_rows']:,}건 사전 적재 후 " if cfg["preload_rows"] > 0 else ""
    c.banner(f"지표 3: 스트리밍 검색 처리량  ({cfg['dataset_with_size_type']}, "
             f"{pre}{cfg['insert_rate']} row/s 삽입, {n}회 반복)")
    runs = []
    for i in range(1, n + 1):
        run_dir = os.path.join(d, f"run_{i:02d}")
        os.makedirs(run_dir, exist_ok=True)
        child_env = dict(os.environ)
        child_env["RESULTS_LOCAL_DIR"] = os.path.join(run_dir, "vdbbench_result")
        child_env["LOG_FILE"] = os.path.join(run_dir, "vectordb_bench.log")
        child_env.setdefault("DATASET_LOCAL_DIR", "/tmp/vectordb_bench/dataset")
        cmd = build_cmd(i)
        with open(os.path.join(run_dir, "command.txt"), "w", encoding="utf-8") as f:
            f.write(f"# 실행 위치: {c.vdbbench_dir()}\n# 시작 시각: {c.now()}\n")
            f.write(shlex.join(cmd) + "\n")
        c.banner(f"[streaming] {i}/{n} 회차")
        with open(os.path.join(run_dir, "console.log"), "w", encoding="utf-8") as logf:
            proc = subprocess.Popen(cmd, cwd=c.vdbbench_dir(), env=child_env,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    text=True, errors="replace")
            for line in proc.stdout:
                sys.stdout.write(line)
                sys.stdout.flush()
                logf.write(line)
            rc = proc.wait()
        r = parse_run(i, run_dir, rc)
        runs.append(r)
        c.write_json(os.path.join(d, "summary.json"), summarize(runs, n, finished=False))
        if r["ok"]:
            txt = ", ".join(f"{s['stage']}%: {s['max_qps']:.1f} QPS" for s in r["stages"])
            print(f"[streaming] {i}회차: {txt}", flush=True)
        else:
            print(f"[streaming] {i}회차 실패: {r.get('error')}", flush=True)
            if i == 1:
                print("[streaming] 1회차가 실패하여 이후 회차를 중단합니다.", flush=True)
                break
    s = summarize(runs, n, finished=True)
    c.write_json(os.path.join(d, "summary.json"), s)
    print(f"\n[streaming] 요약: {os.path.join(d, 'summary.json')}")
    return 0 if s["ok_runs"] == n else 1


if __name__ == "__main__":
    sys.exit(main())
