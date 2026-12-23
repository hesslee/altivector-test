#!/usr/bin/env python3
"""지표 4(Failover 후 정합성), 지표 5(복제 지연 시간) 측정.

VectorDBBench 저장소의 이중화 테스트 프로그램을 그대로 실행한다 (python tests/<프로그램>).
  lag  : tests/altibase_async_repl_timing.py   (비동기 복제, 1,000 row 삽입 후 대기노드 반영 시간)
  sync : tests/altibase_failback_sync.py       (동기 복제, 삽입 중 마스터 kill 후 재기동, 노드간 비교)

두 노드의 주소와 포트, 반복 횟수 등은 프로그램이 읽는 환경변수로 넘긴다
(ALTIBASE_HOME, ALTIBASE_MASTER_HOST, ALTIBASE_STANDBY_HOST, ALTIBASE_PORT_NO, ..., LR_*, FB_*).

이 스크립트는 마스터 노드에서 실행한다 (마스터를 kill 하고 다시 기동하기 때문). 노드 배치는 두 가지다.
  노드마다 장비(컨테이너) 하나   REPL_STANDBY_ADDR 가 설정된 경우. Docker 방식은 항상 이 배치다.
      마스터 : 이 장비.       주소 REPL_MASTER_ADDR,  포트 REPL_MASTER_PORT / REPL_MASTER_REPL_PORT
      대기   : 다른 장비.     주소 REPL_STANDBY_ADDR, 포트 REPL_STANDBY_PORT / REPL_STANDBY_REPL_PORT
  한 장비에 인스턴스 2개         REPL_STANDBY_ADDR 가 비어 있는 경우 (수동 설치, 서버 1대)
      1번(마스터) : $AVT_INSTANCE_BASE/altibase_home   포트 21121, 복제 포트 31121
      2번(대기)   : $AVT_INSTANCE_BASE/altibase_home2  포트 21122, 복제 포트 31122

원천자료
  results/repl_lag/output.log                    테스트 프로그램 출력 전체
  results/repl_sync/output.log                   테스트 프로그램 출력 전체
  results/repl_*/command.txt                     실행한 명령과 넘긴 환경변수
  results/repl_sync/altibase_failback_out/       회차별 대기노드/마스터노드 전체 row 덤프(*.tsv)
요약: results/repl_lag/summary.json, results/repl_sync/summary.json
"""
import os
import re
import shlex
import subprocess
import sys

import avt_common as c

NODE_NAMES = {"s1": "마스터 노드", "s2": "대기 노드"}

PROGRAMS = {
    "lag": "altibase_async_repl_timing.py",
    "sync": "altibase_failback_sync.py",
}


def two_nodes():
    return bool(c.env("REPL_STANDBY_ADDR"))


def instance_layout():
    base = c.env("AVT_INSTANCE_BASE", "/altibase")
    home1 = c.env("ALTIBASE_HOME1", os.path.join(base, "altibase_home"))
    if two_nodes():
        if not c.env("REPL_MASTER_ADDR"):
            sys.exit("[avt] REPL_STANDBY_ADDR 를 설정했으면 REPL_MASTER_ADDR (대기 노드에서 본 마스터 주소)도 설정해야 합니다.")
        return {
            # 테스트는 마스터 노드에서 실행하므로 마스터에는 127.0.0.1 로 접속한다.
            "s1": {"home": home1, "host": "127.0.0.1", "repl_host": c.env("REPL_MASTER_ADDR"),
                   "port": c.env("REPL_MASTER_PORT", "21131"), "repl_port": c.env("REPL_MASTER_REPL_PORT", "31131")},
            "s2": {"host": c.env("REPL_STANDBY_ADDR"), "repl_host": c.env("REPL_STANDBY_ADDR"),
                   "port": c.env("REPL_STANDBY_PORT", "21132"), "repl_port": c.env("REPL_STANDBY_REPL_PORT", "31132")},
        }
    return {
        "s1": {"home": home1, "host": "127.0.0.1", "port": c.env("ALTIBASE_PORT1", "21121"),
               "repl_port": c.env("ALTIBASE_REPL_PORT1", "31121")},
        "s2": {"home": c.env("ALTIBASE_HOME2", os.path.join(base, "altibase_home2")),
               "host": "127.0.0.1", "port": c.env("ALTIBASE_PORT2", "21122"),
               "repl_port": c.env("ALTIBASE_REPL_PORT2", "31122")},
    }


def node_info():
    """요약과 결과표에 남기는 노드 배치."""
    layout = instance_layout()
    info = {"separate_nodes": two_nodes()}
    for name, key in (("s1", "master"), ("s2", "standby")):
        inst = layout[name]
        info[key] = f"{inst.get('repl_host', inst['host'])}:{inst['port']} (복제 포트 {inst['repl_port']})"
    return info


def run_program(kind, d, layout, settings):
    """테스트 프로그램을 별도 프로세스로 실행하고 출력을 그대로 기록한다. 종료 코드를 돌려준다."""
    path = os.path.join(c.vdbbench_dir(), "tests", PROGRAMS[kind])
    if not os.path.isfile(path):
        print(f"[avt] 테스트 프로그램이 없습니다: {path}")
        return 3
    if two_nodes():
        with open(path, encoding="utf-8") as f:
            if "ALTIBASE_STANDBY_HOST" not in f.read():
                print("[avt] 설치된 VectorDBBench 가 옛 버전입니다 (노드별 주소를 받지 못함).\n"
                      "      Docker: 벤치 이미지를 다시 빌드하세요 (avtest build).\n"
                      "      수동 설치: ./manual/04_install_vectordbbench.sh 를 다시 실행하세요.")
                return 3
    passed = dict(settings)
    passed.update({
        "ALTIBASE_HOME": layout["s1"]["home"],
        "ALTIBASE_PORT_NO": layout["s1"]["port"], "ALTIBASE_PORT_NO2": layout["s2"]["port"],
        "ALTIBASE_REPLICATION_PORT_NO": layout["s1"]["repl_port"],
        "ALTIBASE_REPLICATION_PORT_NO2": layout["s2"]["repl_port"],
    })
    if two_nodes():
        passed.update({
            "ALTIBASE_MASTER_HOST": layout["s1"]["host"], "ALTIBASE_MASTER_REPL_HOST": layout["s1"]["repl_host"],
            "ALTIBASE_STANDBY_HOST": layout["s2"]["host"], "ALTIBASE_STANDBY_REPL_HOST": layout["s2"]["repl_host"],
        })
    cmd = [sys.executable, "-u", os.path.join("tests", PROGRAMS[kind])]
    with open(os.path.join(d, "command.txt"), "w", encoding="utf-8") as f:
        f.write(f"# 실행 위치: {c.vdbbench_dir()}\n# 시작 시각: {c.now()}\n")
        f.write("# 넘긴 환경변수:\n")
        for k in sorted(passed):
            f.write(f"export {k}={shlex.quote(str(passed[k]))}\n")
        f.write(shlex.join(cmd) + "\n")
    print(f"[avt] 테스트 프로그램: {path}")
    print("[avt] 환경변수: " + " ".join(f"{k}={passed[k]}" for k in sorted(passed)) + "\n", flush=True)
    proc = subprocess.Popen(cmd, cwd=c.vdbbench_dir(), env={**os.environ, **{k: str(v) for k, v in passed.items()}},
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    for line in proc.stdout:
        sys.stdout.write(line)
        sys.stdout.flush()
    return proc.wait()


def check_instances(layout):
    import pyodbc
    from vectordb_bench.backend.clients.altibase.config import AltibaseConfig

    ok = True
    for name, inst in layout.items():
        cs = AltibaseConfig(host=inst["host"], port=int(inst["port"])).to_dict()["connection_string"]
        try:
            conn = pyodbc.connect(cs, autocommit=True, timeout=10)
            conn.cursor().execute("SELECT 1 FROM DUAL").fetchall()
            conn.close()
            print(f"[avt] {NODE_NAMES[name]} 접속 확인: {inst['host']}:{inst['port']}")
        except Exception as e:  # noqa: BLE001
            ok = False
            print(f"[avt] {NODE_NAMES[name]} 접속 실패: {inst['host']}:{inst['port']}  {e}")
            if name == "s2" and two_nodes():
                print("      대기 노드가 떠 있는지, 마스터 노드에서 그 주소와 포트로 접속되는지(방화벽) 확인하세요.")
    return ok


def drop_bench_table(layout):
    """벤치마크 테이블이 1번 인스턴스에 남아 있으면 지운다.

    (수동 설치에서는 1번 인스턴스가 벤치마크 DB 를 겸한다. 100만 건이 들어 있는 채로
     마스터를 kill/재기동하면 재기동이 매우 오래 걸리므로 이중화 테스트 전에 비운다.)
    """
    if c.env("REPL_DROP_BENCH_TABLE", "1") != "1":
        return
    import pyodbc
    from vectordb_bench.backend.clients.altibase.config import AltibaseConfig

    inst = layout["s1"]
    cs = AltibaseConfig(host=inst["host"], port=int(inst["port"])).to_dict()["connection_string"]
    try:
        conn = pyodbc.connect(cs, autocommit=True, timeout=10)
        try:
            conn.cursor().execute("DROP TABLE vdbbench")
            print("[avt] 1번 인스턴스의 벤치마크 테이블(vdbbench)을 삭제했습니다.")
        except pyodbc.Error:
            pass
        conn.close()
    except Exception:  # noqa: BLE001
        pass


# --------------------------------------------------------------------------- #
# lag
# --------------------------------------------------------------------------- #
LAG_LINE = re.compile(
    r"cycle\s+(\d+):\s+insert\s+([0-9.]+)s\s+\|\s+replicate\s+([0-9.]+)s\s+\|\s+total\s+([0-9.]+)s")


def run_lag():
    d = c.fresh_test_dir("repl_lag")
    settings = {"LR_ROWS": c.env("REPL_LAG_ROWS", "1000"), "LR_CYCLES": str(c.repeat("REPL_LAG_CYCLES")),
                "LR_DIM": c.env("REPL_LAG_DIM", "128")}
    layout = instance_layout()
    log_path = os.path.join(d, "output.log")
    sys.stdout = c.Tee(log_path)
    c.banner(f"지표 5: 복제 지연 시간  (비동기 복제, {settings['LR_ROWS']} row x {settings['LR_CYCLES']}회, "
             f"dim {settings['LR_DIM']})")
    print(f"[avt] 시작 시각: {c.now()}")
    if not check_instances(layout):
        return finish_lag(d, log_path, 2)
    drop_bench_table(layout)
    return finish_lag(d, log_path, run_program("lag", d, layout, settings))


def finish_lag(d, log_path, rc):
    sys.stdout.flush()
    cycles = []
    with open(log_path, encoding="utf-8") as f:
        seen = set()
        for line in f:
            m = LAG_LINE.search(line)
            if m and int(m.group(1)) not in seen:
                seen.add(int(m.group(1)))
                cycles.append({"cycle": int(m.group(1)), "insert_s": float(m.group(2)),
                               "replicate_s": float(m.group(3)), "total_s": float(m.group(4))})
    planned = c.repeat("REPL_LAG_CYCLES")
    s = {
        "test": "repl_lag", "finished": True, "time": c.now(), "exit_code": rc,
        "planned_cycles": planned, "ok_cycles": len(cycles),
        "params": {"rows": c.env_int("REPL_LAG_ROWS", 1000), "dim": c.env_int("REPL_LAG_DIM", 128)},
        "nodes": node_info(),
        "avg_insert_s": c.mean([x["insert_s"] for x in cycles]),
        "avg_replicate_s": c.mean([x["replicate_s"] for x in cycles]),
        "max_replicate_s": max([x["replicate_s"] for x in cycles], default=None),
        "cycles": cycles,
    }
    c.write_json(os.path.join(d, "summary.json"), s)
    print(f"\n[repl-lag] 요약: {os.path.join(d, 'summary.json')}")
    return 0 if rc == 0 and len(cycles) == planned else 1


# --------------------------------------------------------------------------- #
# sync
# --------------------------------------------------------------------------- #
def compare_files(standby_file, master_file):
    """두 덤프 파일을 row 단위로 비교. (대기노드 row 수, 마스터 row 수, 양쪽이 동일한 row 수)"""
    def rows(p):
        with open(p, encoding="utf-8", errors="replace") as f:
            return f.read().splitlines()
    a, b = rows(standby_file), rows(master_file)
    same = len(set(a) & set(b))
    return len(a), len(b), same


def run_sync():
    d = c.fresh_test_dir("repl_sync")
    outdir = os.path.join(d, "altibase_failback_out")
    loaders = c.env("REPL_SYNC_LOADERS", "10")
    rate = c.env("REPL_SYNC_RATE_PER_LOADER", "50")
    settings = {"FB_CYCLES": str(c.repeat("REPL_SYNC_CYCLES")), "FB_LOADERS": loaders, "FB_RATE": rate,
                "FB_DIM": c.env("REPL_SYNC_DIM", "128"),
                "FB_PRE_KILL_MIN": c.env("REPL_SYNC_PRE_KILL_MIN", "5.001"),
                "FB_PRE_KILL_MAX": c.env("REPL_SYNC_PRE_KILL_MAX", "9.999"),
                "FB_OUTDIR": outdir}
    layout = instance_layout()
    log_path = os.path.join(d, "output.log")
    sys.stdout = c.Tee(log_path)
    c.banner(f"지표 4: Failover 후 정합성  (동기 복제, {loaders} 스레드 x {rate} row/s = "
             f"{int(loaders) * int(rate)} row/s 삽입 중 마스터 kill, {settings['FB_CYCLES']}회)")
    print(f"[avt] 시작 시각: {c.now()}")
    if not check_instances(layout):
        return finish_sync(d, outdir, 2)
    drop_bench_table(layout)
    return finish_sync(d, outdir, run_program("sync", d, layout, settings))


def finish_sync(d, outdir, rc):
    sys.stdout.flush()
    planned = c.repeat("REPL_SYNC_CYCLES")
    cycles = []
    for i in range(1, planned + 1):
        sb = os.path.join(outdir, f"cycle_{i:02d}_standby_before.tsv")
        ms = os.path.join(outdir, f"cycle_{i:02d}_master_after.tsv")
        if not (os.path.isfile(sb) and os.path.isfile(ms)):
            continue
        n_sb, n_ms, same = compare_files(sb, ms)
        total = max(n_sb, n_ms)
        pct = 100.0 * same / total if total else None
        cycles.append({
            "cycle": i, "standby_rows": n_sb, "master_rows": n_ms, "identical_rows": same,
            "match_pct": pct, "match": total > 0 and same == n_sb == n_ms,
            "standby_file": os.path.relpath(sb, c.results_root()).replace(os.sep, "/"),
            "master_file": os.path.relpath(ms, c.results_root()).replace(os.sep, "/"),
        })
    s = {
        "test": "repl_sync", "finished": True, "time": c.now(), "exit_code": rc,
        "planned_cycles": planned, "ok_cycles": sum(1 for x in cycles if x["match"]),
        "compared_cycles": len(cycles),
        "params": {"loaders": c.env_int("REPL_SYNC_LOADERS", 10),
                   "rate_per_loader": c.env_int("REPL_SYNC_RATE_PER_LOADER", 50),
                   "total_rate": c.env_int("REPL_SYNC_LOADERS", 10) * c.env_int("REPL_SYNC_RATE_PER_LOADER", 50),
                   "dim": c.env_int("REPL_SYNC_DIM", 128)},
        "nodes": node_info(),
        "avg_match_pct": c.mean([x["match_pct"] for x in cycles]),
        "cycles": cycles,
    }
    c.write_json(os.path.join(d, "summary.json"), s)
    print("\n[repl-sync] 회차별 비교 (대기노드 kill 직후 덤프  vs  마스터 재기동 후 덤프)")
    for x in cycles:
        print(f"  cycle {x['cycle']:02d}: standby {x['standby_rows']:>7} rows, master {x['master_rows']:>7} rows, "
              f"identical {x['identical_rows']:>7} rows -> {x['match_pct']:.4f}%")
    print(f"[repl-sync] 요약: {os.path.join(d, 'summary.json')}")
    return 0 if rc == 0 and len(cycles) == planned and all(x["match"] for x in cycles) else 1


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in PROGRAMS:
        sys.exit("usage: run_repl.py lag|sync")
    sys.exit(run_lag() if sys.argv[1] == "lag" else run_sync())
