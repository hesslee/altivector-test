#!/usr/bin/env python3
"""지표 3(스트리밍 벡터 검색 처리량) 측정.

VectorDBBench 의 StreamingPerformanceCase 를 표준 명령(vectordbbench altibasehnsw)으로 실행한다.
초당 STREAM_INSERT_RATE row 를 계속 삽입하면서, 전체의 STREAM_SEARCH_STAGES 비율만큼
삽입된 시점마다 동시 검색 QPS 를 측정한다. 이를 REPEAT 회 반복한다.

VectorDBBench 의 명령행은 스트리밍 케이스의 데이터셋/삽입 속도/측정 단계를 받는 옵션이 없어
(항상 Cohere 100K 기본값으로 실행됨) 이 스크립트가 그 값만 케이스 설정에 넣어 준다.
측정 로직(삽입, 검색, QPS/Recall 계산)은 VectorDBBench 코드를 그대로 사용한다.

원천자료 (results/streaming/run_NN/)
  command.txt, console.log, vectordb_bench.log, vdbbench_result/result_*.json
요약: results/streaming/summary.json
"""
import glob
import json
import os
import shlex
import subprocess
import sys

import avt_common as c


def stream_case_config():
    return {
        "dataset_with_size_type": c.env("STREAM_DATASET", "CohereMedium"),
        "insert_rate": c.env_int("STREAM_INSERT_RATE", 500),
        "search_stages": [float(x) for x in c.env("STREAM_SEARCH_STAGES", "0.5,0.8").split(",") if x.strip()],
        "concurrencies": [int(x) for x in c.env("STREAM_CONCURRENCIES", "5,10").split(",") if x.strip()],
        "optimize_after_write": c.env("STREAM_OPTIMIZE_AFTER_WRITE", "0") == "1",
        "read_dur_after_write": c.env_int("STREAM_READ_DUR_AFTER_WRITE", 30),
    }


def cli_args(run_no):
    conn = c.altibase_conn_info()
    args = [
        "altibasehnsw",
        "--host", conn["host"], "--port", str(conn["port"]),
        "--case-type", "StreamingPerformanceCase",
        "--k", c.env("K", "10"),
        "--m", c.env("HNSW_M", "16"),
        "--ef-construction", c.env("HNSW_EF_CONSTRUCTION", "200"),
        "--ef-search", c.env("HNSW_EF_SEARCH", "100"),
        "--db-label", "altivector",
        "--task-label", f"streaming_run_{run_no:02d}",
    ]
    if c.env("HNSW_PARALLEL"):
        args += ["--parallel", c.env("HNSW_PARALLEL")]
    if c.env("DB_TABLESPACE", "SYS_TBS_MEM_DATA"):
        args += ["--tablespace", c.env("DB_TABLESPACE", "SYS_TBS_MEM_DATA")]
    return args


# --------------------------------------------------------------------------- #
# 자식 프로세스: VectorDBBench 를 실제로 실행 (회차마다 새 프로세스)
# --------------------------------------------------------------------------- #
def install_precreate_index_hook():
    """테이블을 만든 직후 빈 HNSW 인덱스를 만들도록 VectorDBBench 의 Altibase 클라이언트에 끼워 넣는다.

    VectorDBBench 의 Altibase 클라이언트는 optimize() 에서만 인덱스를 만드는데, 스트리밍 케이스는 삽입이
    모두 끝난 뒤에야 optimize() 를 부른다. 그대로 두면 삽입 중의 검색이 인덱스 없는 전수 검색이 되므로,
    테이블 생성(_create_table) 직후에 같은 클라이언트의 optimize() 를 한 번 더 호출하게 한다.
    인덱스 생성 SQL 은 VectorDBBench 코드(optimize)가 만드는 것을 그대로 쓴다.

    VectorDBBench 는 작업을 새 프로세스(spawn)에서 실행하므로, 이 함수는 이 파일이 다시 import 될 때마다
    (파일 맨 아래) 호출되어 모든 하위 프로세스에 적용된다.
    """
    from vectordb_bench.backend.clients.altibase.altibase import Altibase

    if getattr(Altibase, "_avt_precreate_index", False):
        return
    original = Altibase._create_table

    def _create_table_with_index(self, conn, cursor, dim):
        original(self, conn, cursor, dim)
        try:
            self.optimize()
            print(f"[streaming] 빈 테이블 {self.table_name} 에 HNSW 인덱스 {self._index_name} 생성 완료 "
                  f"({self.case_config.index_param()})", flush=True)
        finally:
            self._close_thread()

    Altibase._create_table = _create_table_with_index
    Altibase._avt_precreate_index = True


def child(run_no):
    cfg = stream_case_config()

    from vectordb_bench.backend.dataset import DatasetWithSizeType
    from vectordb_bench.cli import cli as vcli
    from vectordb_bench.cli.vectordbbench import cli

    case_cfg = dict(cfg)
    case_cfg["dataset_with_size_type"] = DatasetWithSizeType[cfg["dataset_with_size_type"]].value
    original = vcli.get_custom_case_config

    def with_streaming(parameters):
        if parameters["case_type"] == "StreamingPerformanceCase":
            return case_cfg
        return original(parameters)

    vcli.get_custom_case_config = with_streaming
    print(f"[streaming] 케이스 설정: {json.dumps(case_cfg, ensure_ascii=False)}", flush=True)
    print(f"[streaming] 삽입 전 빈 인덱스 생성: {'예' if PRECREATE else '아니오'}", flush=True)
    cli(args=cli_args(run_no), standalone_mode=False)
    return 0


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
                   "precreate_index": c.env("STREAM_PRECREATE_INDEX", "1") == "1",
                   "tablespace": c.env("DB_TABLESPACE", "SYS_TBS_MEM_DATA"),
                   **c.altibase_conn_info()},
        "stage_averages": stage_avgs,
        # 판정값: 삽입이 진행 중인 측정 단계들 가운데 가장 낮은 평균 QPS
        "min_avg_qps_during_insert": min(during) if during else None,
        "avg_qps_during_insert": c.mean(during),
        "runs": runs,
    }


def main():
    n = c.repeat("STREAM_REPEAT")
    d = c.fresh_test_dir("streaming")
    cfg = stream_case_config()
    c.banner(f"지표 3: 스트리밍 검색 처리량  ({cfg['dataset_with_size_type']}, "
             f"{cfg['insert_rate']} row/s 삽입, {n}회 반복)")
    runs = []
    for i in range(1, n + 1):
        run_dir = os.path.join(d, f"run_{i:02d}")
        os.makedirs(run_dir, exist_ok=True)
        child_env = dict(os.environ)
        child_env["RESULTS_LOCAL_DIR"] = os.path.join(run_dir, "vdbbench_result")
        child_env["LOG_FILE"] = os.path.join(run_dir, "vectordb_bench.log")
        child_env.setdefault("DATASET_LOCAL_DIR", "/tmp/vectordb_bench/dataset")
        child_env["PYTHONPATH"] = os.pathsep.join(
            [os.path.dirname(os.path.abspath(__file__)), child_env.get("PYTHONPATH", "")])
        child_env["AVT_STREAM_CHILD"] = "1"
        cmd = [sys.executable, os.path.abspath(__file__), "--child", str(i)]
        with open(os.path.join(run_dir, "command.txt"), "w", encoding="utf-8") as f:
            f.write(f"# 실행 위치: {c.vdbbench_dir()}\n# 시작 시각: {c.now()}\n")
            f.write(shlex.join(cmd) + "\n")
            f.write("# 위 스크립트가 내부에서 호출하는 VectorDBBench 명령:\n")
            f.write("# vectordbbench " + shlex.join(cli_args(i)) + "\n")
            f.write("# 스트리밍 케이스 설정: " + json.dumps(cfg, ensure_ascii=False) + "\n")
            f.write(f"# 삽입 전 빈 HNSW 인덱스 생성(STREAM_PRECREATE_INDEX): {c.env('STREAM_PRECREATE_INDEX', '1')}\n")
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


# 자식 프로세스와, 그 자식이 spawn 으로 만드는 모든 하위 프로세스에서 실행된다 (위 install_precreate_index_hook 설명 참고).
PRECREATE = c.env("AVT_STREAM_CHILD") == "1" and c.env("STREAM_PRECREATE_INDEX", "1") == "1"
if PRECREATE:
    install_precreate_index_hook()

if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "--child":
        sys.exit(child(int(sys.argv[2])))
    sys.exit(main())
