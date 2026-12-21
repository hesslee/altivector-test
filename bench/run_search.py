#!/usr/bin/env python3
"""지표 1(검색 응답 속도), 지표 2(검색 정확도 Recall@10) 측정.

VectorDBBench 의 표준 명령(vectordbbench altibasehnsw ...)을 REPEAT 회 실행한다.
  - 1회차      : 기존 테이블 삭제 -> 데이터 적재 -> HNSW 인덱스 생성 -> 검색
  - 2회차 이후 : 검색만 반복 (SEARCH_RELOAD_EACH_RUN=1 이면 매번 다시 적재)

원천자료 (results/search/run_NN/)
  command.txt              실제로 실행한 명령
  console.log              VectorDBBench 화면 출력 전체
  vectordb_bench.log       VectorDBBench 로그 파일
  vdbbench_result/         VectorDBBench 가 만든 결과 JSON (result_*.json)
요약: results/search/summary.json
"""
import glob
import os
import re
import shlex
import subprocess
import sys

import avt_common as c

AVG_LAT = re.compile(r"avg_latency=([0-9.eE+-]+)")


def build_cmd(run_no, reload_each):
    conn = c.altibase_conn_info()
    cmd = [
        sys.executable, "-m", "vectordb_bench.cli.vectordbbench", "altibasehnsw",
        "--host", conn["host"], "--port", str(conn["port"]),
        "--case-type", c.env("SEARCH_CASE_TYPE", "Performance768D1M"),
        "--k", c.env("K", "10"),
        "--m", c.env("HNSW_M", "16"),
        "--ef-construction", c.env("HNSW_EF_CONSTRUCTION", "200"),
        "--ef-search", c.env("HNSW_EF_SEARCH", "100"),
        "--num-concurrency", c.env("SEARCH_NUM_CONCURRENCY", "1,5,10,20,30,40,60,80"),
        "--concurrency-duration", c.env("SEARCH_CONCURRENCY_DURATION", "30"),
        "--load-concurrency", c.env("LOAD_CONCURRENCY", "0"),
        "--db-label", "altivector",
        "--task-label", f"search_run_{run_no:02d}",
    ]
    if c.env("HNSW_PARALLEL"):
        cmd += ["--parallel", c.env("HNSW_PARALLEL")]
    if c.env("DB_TABLESPACE", "SYS_TBS_MEM_DATA"):
        cmd += ["--tablespace", c.env("DB_TABLESPACE", "SYS_TBS_MEM_DATA")]
    if run_no > 1 and not reload_each:
        cmd += ["--skip-drop-old", "--skip-load"]
    return cmd


def run_once(run_no, run_dir, cmd):
    os.makedirs(run_dir, exist_ok=True)
    child_env = dict(os.environ)
    child_env["RESULTS_LOCAL_DIR"] = os.path.join(run_dir, "vdbbench_result")
    child_env["LOG_FILE"] = os.path.join(run_dir, "vectordb_bench.log")
    child_env.setdefault("DATASET_LOCAL_DIR", "/tmp/vectordb_bench/dataset")
    with open(os.path.join(run_dir, "command.txt"), "w", encoding="utf-8") as f:
        f.write(f"# 실행 위치: {c.vdbbench_dir()}\n# 시작 시각: {c.now()}\n")
        f.write(shlex.join(cmd) + "\n")
    console = os.path.join(run_dir, "console.log")
    with open(console, "w", encoding="utf-8") as logf:
        proc = subprocess.Popen(cmd, cwd=c.vdbbench_dir(), env=child_env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, errors="replace")
        for line in proc.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()
            logf.write(line)
        rc = proc.wait()
    return rc, console


def parse_run(run_no, run_dir, console, rc):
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
    out["recall"] = m.get("recall")
    out["serial_latency_p99_s"] = m.get("serial_latency_p99")
    out["serial_latency_p95_s"] = m.get("serial_latency_p95")
    out["max_qps"] = m.get("qps")
    out["conc_num_list"] = m.get("conc_num_list")
    out["conc_qps_list"] = m.get("conc_qps_list")
    out["conc_latency_avg_list_s"] = m.get("conc_latency_avg_list")
    out["conc_latency_p99_list_s"] = m.get("conc_latency_p99_list")
    out["insert_duration_s"] = m.get("insert_duration")
    out["optimize_duration_s"] = m.get("optimize_duration")
    out["load_duration_s"] = m.get("load_duration")
    # 직렬(단일 접속) 검색의 평균 응답 시간은 결과 JSON 에 없고 로그에만 남는다.
    avg = None
    try:
        with open(console, encoding="utf-8", errors="replace") as f:
            hits = AVG_LAT.findall(f.read())
        if hits:
            avg = float(hits[-1])
    except OSError:
        pass
    out["serial_latency_avg_s"] = avg
    out["serial_latency_avg_source"] = "console.log 의 'avg_latency=' (직렬 검색 전체 질의 평균)"
    out["ok"] = out["label"] == ":)" and out["recall"] is not None and (out["recall"] or 0) > 0
    if not out["ok"] and "error" not in out:
        out["error"] = f"VectorDBBench 결과 표시(label)={out['label']!r}"
    return out


def main():
    n = c.repeat("SEARCH_REPEAT")
    reload_each = c.env("SEARCH_RELOAD_EACH_RUN", "0") == "1"
    d = c.fresh_test_dir("search")
    c.banner(f"지표 1,2: 검색 응답 속도 / 정확도  ({c.env('SEARCH_CASE_TYPE', 'Performance768D1M')}, "
             f"k={c.env('K', '10')}, {n}회 반복)")
    runs = []
    for i in range(1, n + 1):
        run_dir = os.path.join(d, f"run_{i:02d}")
        cmd = build_cmd(i, reload_each)
        c.banner(f"[search] {i}/{n} 회차" + ("  (적재 + 인덱스 생성 + 검색)" if (i == 1 or reload_each) else "  (검색만)"))
        print("$ " + shlex.join(cmd), flush=True)
        rc, console = run_once(i, run_dir, cmd)
        r = parse_run(i, run_dir, console, rc)
        runs.append(r)
        c.write_json(os.path.join(d, "summary.json"), summarize(runs, n, reload_each, finished=False))
        if r["ok"]:
            avg = r["serial_latency_avg_s"]
            print(f"[search] {i}회차: recall={r['recall']:.4f}  "
                  f"avg_latency={'-' if avg is None else f'{avg * 1000:.2f}ms'}  "
                  f"p99={r['serial_latency_p99_s'] * 1000:.2f}ms  max_qps={r['max_qps']:.1f}", flush=True)
        else:
            print(f"[search] {i}회차 실패: {r.get('error')}", flush=True)
            if i == 1:
                print("[search] 1회차(적재)가 실패하여 이후 회차를 중단합니다.", flush=True)
                break
    s = summarize(runs, n, reload_each, finished=True)
    c.write_json(os.path.join(d, "summary.json"), s)
    print(f"\n[search] 요약: {os.path.join(d, 'summary.json')}")
    return 0 if s["ok_runs"] == n else 1


def summarize(runs, planned, reload_each, finished):
    ok = [r for r in runs if r.get("ok")]
    return {
        "test": "search",
        "finished": finished,
        "time": c.now(),
        "planned_runs": planned,
        "ok_runs": len(ok),
        "params": {
            "case_type": c.env("SEARCH_CASE_TYPE", "Performance768D1M"),
            "k": c.env_int("K", 10),
            "m": c.env("HNSW_M", "16"),
            "ef_construction": c.env("HNSW_EF_CONSTRUCTION", "200"),
            "ef_search": c.env("HNSW_EF_SEARCH", "100"),
            "num_concurrency": c.env("SEARCH_NUM_CONCURRENCY", "1,5,10,20,30,40,60,80"),
            "tablespace": c.env("DB_TABLESPACE", "SYS_TBS_MEM_DATA"),
            "reload_each_run": reload_each,
            **c.altibase_conn_info(),
        },
        "avg_recall": c.mean([r.get("recall") for r in ok]),
        "avg_serial_latency_avg_s": c.mean([r.get("serial_latency_avg_s") for r in ok]),
        "avg_serial_latency_p99_s": c.mean([r.get("serial_latency_p99_s") for r in ok]),
        "avg_max_qps": c.mean([r.get("max_qps") for r in ok]),
        "runs": runs,
    }


if __name__ == "__main__":
    sys.exit(main())
