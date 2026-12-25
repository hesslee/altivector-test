#!/usr/bin/env python3
"""results/ 아래의 테스트별 요약(summary.json)을 모아 종합 결과표를 만든다.

출력
  results/REPORT.md      종합 결과표 + 지표별 회차 상세 + 원천자료 위치
  results/REPORT.html    같은 내용 (웹 브라우저로 열어 보기)
  results/report.json    같은 내용 (기계 판독용)
"""
import html
import os
import sys

import avt_common as c

PASS, FAIL, NOT_RUN, INCOMPLETE = "합격", "불합격", "미수행", "수행 미완료"


def fmt(v, digits=2, unit=""):
    return "-" if v is None else f"{v:,.{digits}f}{unit}"


def verdict(value, ok_runs, planned, passed):
    if value is None or not ok_runs:
        return NOT_RUN
    if ok_runs < planned:
        return INCOMPLETE
    return PASS if passed else FAIL


def table(headers, rows):
    out = ["| " + " | ".join(headers) + " |", "|" + "|".join("---" for _ in headers) + "|"]
    for r in rows:
        out.append("| " + " | ".join(str(x) for x in r) + " |")
    return "\n".join(out)


def sysinfo_brief(root, role):
    path = os.path.join(root, "env", f"{role}_sysinfo.txt")
    info = {}
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.startswith("----"):
                    break
                if ":" in line:
                    k, v = line.split(":", 1)
                    info[k.strip()] = v.strip()
    except OSError:
        return None
    return info


def build():
    root = c.results_root()
    t_lat = c.env_float("TARGET_LATENCY_MS", 10)
    t_rec = c.env_float("TARGET_RECALL_PCT", 95)
    t_qps = c.env_float("TARGET_QPS", 306)
    t_sync = c.env_float("TARGET_SYNC_PCT", 100)
    t_lag = c.env_float("TARGET_LAG_SEC", 1)

    search = c.read_json(os.path.join(root, "search", "summary.json"))
    stream = c.read_json(os.path.join(root, "streaming", "summary.json"))
    lag = c.read_json(os.path.join(root, "repl_lag", "summary.json"))
    sync = c.read_json(os.path.join(root, "repl_sync", "summary.json"))

    items = []

    # 1. latency
    lat_ms, n_ok, planned, lat_src = None, 0, 0, ""
    if search:
        n_ok, planned = search["ok_runs"], search["planned_runs"]
        if search.get("avg_serial_latency_avg_s") is not None:
            lat_ms = search["avg_serial_latency_avg_s"] * 1000
            lat_src = "직렬(단일 접속) 검색 평균"
        elif search.get("avg_serial_latency_p99_s") is not None:
            lat_ms = search["avg_serial_latency_p99_s"] * 1000
            lat_src = "직렬 검색 P99 (평균값 로그 없음)"
    items.append({
        "no": 1, "name": "벡터 검색 응답 속도 (Latency)", "unit": "ms",
        "target": f"평균 {t_lat:g} ms 이하", "value": lat_ms, "value_text": fmt(lat_ms, 2, " ms"),
        "note": lat_src, "runs": f"{n_ok}/{planned}" if search else "-",
        "verdict": verdict(lat_ms, n_ok, planned, lat_ms is not None and lat_ms <= t_lat),
        "raw": "results/search/",
    })
    # 2. recall
    rec = search["avg_recall"] * 100 if search and search.get("avg_recall") is not None else None
    items.append({
        "no": 2, "name": f"벡터 검색 정확도 (Recall@{c.env('K', '10')})", "unit": "%",
        "target": f"{t_rec:g} % 이상", "value": rec, "value_text": fmt(rec, 2, " %"),
        "note": "", "runs": f"{n_ok}/{planned}" if search else "-",
        "verdict": verdict(rec, n_ok, planned, rec is not None and rec >= t_rec),
        "raw": "results/search/",
    })
    # 3. streaming qps
    qps = stream.get("min_avg_qps_during_insert") if stream else None
    s_ok, s_pl = (stream["ok_runs"], stream["planned_runs"]) if stream else (0, 0)
    rate = stream["params"]["insert_rate"] if stream else c.env("STREAM_INSERT_RATE", "500")
    items.append({
        "no": 3, "name": "스트리밍 벡터 검색 처리량 (Throughput)", "unit": "QPS",
        "target": f"초당 {rate} row 삽입 중 {t_qps:g} QPS 이상", "value": qps, "value_text": fmt(qps, 1, " QPS"),
        "note": "삽입 중 측정 단계별 평균 가운데 최솟값", "runs": f"{s_ok}/{s_pl}" if stream else "-",
        "verdict": verdict(qps, s_ok, s_pl, qps is not None and qps >= t_qps),
        "raw": "results/streaming/",
    })
    # 4. failover consistency
    pct = sync.get("avg_match_pct") if sync else None
    y_ok, y_pl = (sync["compared_cycles"], sync["planned_cycles"]) if sync else (0, 0)
    all_match = bool(sync) and sync["ok_cycles"] == sync["planned_cycles"]
    items.append({
        "no": 4, "name": "Failover 후 마스터-대기 노드 간 벡터 데이터 정합성 (일치율)", "unit": "%",
        "target": f"{t_sync:g} %", "value": pct, "value_text": fmt(pct, 4, " %"),
        "note": "", "runs": f"{y_ok}/{y_pl}" if sync else "-",
        "verdict": verdict(pct, y_ok, y_pl, pct is not None and pct >= t_sync and all_match),
        "raw": "results/repl_sync/",
    })
    # 5. replication lag
    lg = lag.get("avg_replicate_s") if lag else None
    l_ok, l_pl = (lag["ok_cycles"], lag["planned_cycles"]) if lag else (0, 0)
    rows = lag["params"]["rows"] if lag else c.env("REPL_LAG_ROWS", "1000")
    items.append({
        "no": 5, "name": "벡터 데이터 복제 지연 시간", "unit": "초",
        "target": f"{rows} row 삽입 후 {t_lag:g} 초 이내", "value": lg, "value_text": fmt(lg, 3, " 초"),
        "note": "", "runs": f"{l_ok}/{l_pl}" if lag else "-",
        "verdict": verdict(lg, l_ok, l_pl, lg is not None and lg <= t_lag),
        "raw": "results/repl_lag/",
    })

    md = []
    md.append("# altivector 성능 테스트 종합 결과표\n")
    md.append(f"- 작성 시각: {c.now()}")
    md.append(f"- 결과 폴더: `{root}`")
    done = sum(1 for i in items if i["verdict"] == PASS)
    md.append(f"- 합격 지표 수: **{done} / {len(items)}**\n")
    md.append("## 1. 종합 결과\n")
    md.append(table(
        ["순번", "평가지표", "연구개발 목표치", "측정값 (반복 평균)", "유효 수행 횟수", "판정", "원천자료"],
        [[i["no"], i["name"], i["target"], f"**{i['value_text']}**" + (f"<br>({i['note']})" if i["note"] else ""),
          i["runs"], f"**{i['verdict']}**", f"`{i['raw']}`"] for i in items]))
    md.append("")
    md.append("판정 기준: 유효 수행 횟수가 계획한 반복 횟수를 모두 채우고, 평균 측정값이 목표치를 만족하면 `합격`.\n")

    # ---- details ----
    md.append("## 2. 지표별 상세\n")
    md.append("### 2.1 지표 1, 2 — 검색 응답 속도 / 검색 정확도\n")
    if search:
        p = search["params"]
        md.append(f"- VectorDBBench 케이스: `{p['case_type']}`, k={p['k']}, M={p['m']}, "
                  f"efConstruction={p['ef_construction']}, efSearch={p['ef_search']}")
        md.append(f"- 접속 대상: {p['host']}:{p['port']}")
        md.append(f"- 측정 시각: {search['time']}\n")
        rows_ = []
        for r in search["runs"]:
            if r.get("ok"):
                a = r.get("serial_latency_avg_s")
                rows_.append([r["run"], fmt(a * 1000 if a is not None else None, 2),
                              fmt(r["serial_latency_p99_s"] * 1000, 2), fmt(r["recall"] * 100, 2),
                              fmt(r["max_qps"], 1), fmt(r.get("load_duration_s"), 1),
                              f"`results/search/{r['dir']}/`"])
            else:
                rows_.append([r["run"], "실패", "-", "-", "-", "-", f"`results/search/{r['dir']}/` : {r.get('error', '')}"])
        a = search.get("avg_serial_latency_avg_s")
        p99 = search.get("avg_serial_latency_p99_s")
        rc_ = search.get("avg_recall")
        rows_.append(["**평균**", f"**{fmt(a * 1000 if a is not None else None, 2)}**",
                      f"**{fmt(p99 * 1000 if p99 is not None else None, 2)}**",
                      f"**{fmt(rc_ * 100 if rc_ is not None else None, 2)}**",
                      f"**{fmt(search.get('avg_max_qps'), 1)}**", "", ""])
        md.append(table(["회차", "평균 Latency (ms)", "P99 Latency (ms)", f"Recall@{p['k']} (%)",
                         "최대 QPS (참고)", "적재+인덱스 시간 (초)", "원천자료"], rows_))
        md.append("")
        md.append("- 평균/P99 Latency 는 단일 접속으로 테스트 질의 전체를 차례로 수행한 직렬 검색의 값입니다.")
        md.append("- 평균 Latency 는 각 회차 `console.log` 의 `avg_latency=` 값(초), "
                  "P99 와 Recall 은 `vdbbench_result/**/result_*.json` 의 `serial_latency_p99`, `recall` 값입니다.\n")
    else:
        md.append("미수행 (`results/search/summary.json` 없음)\n")

    md.append("### 2.2 지표 3 — 스트리밍 검색 처리량\n")
    if stream:
        p = stream["params"]
        md.append(f"- 데이터셋: `{p['dataset_with_size_type']}`, 삽입 속도: 초당 {p['insert_rate']} row, "
                  f"측정 시점: {p['search_stages']}, 동시 검색 접속 수: {p['concurrencies']}, k={p['k']}")
        pre = p.get("preload_rows") or 0
        if pre > 0:
            total = p.get("dataset_rows")
            rest = f"{total - pre:,}건" if total else "나머지"
            md.append(f"- 사전 적재: 앞쪽 {pre:,}건을 속도 제한 없이 적재하고 HNSW 인덱스를 만든 뒤, "
                      f"{rest}을 초당 {p['insert_rate']} row 로 삽입하면서 측정. 측정 시점은 이 {rest}에 대한 비율")
        else:
            md.append(f"- 사전 적재: 없음 (빈 테이블에 데이터셋 전체를 삽입). "
                      f"삽입 전 빈 인덱스 생성: {'예' if p.get('precreate_index') else '아니오'}")
        md.append(f"- 측정 시각: {stream['time']}\n")
        stage_ids = [s["stage"] for s in stream["stage_averages"]]

        def stage_name(st):
            if st < 100:
                return f"{st}% 삽입 시점 QPS"
            return "삽입 완료 후 QPS (참고)" if st == 100 else "optimize 후 QPS (참고)"
        rows_ = []
        for r in stream["runs"]:
            if r.get("ok"):
                by = {s["stage"]: s for s in r["stages"]}
                rows_.append([r["run"]] + [fmt(by.get(st, {}).get("max_qps"), 1) for st in stage_ids]
                             + [fmt(r.get("insert_duration_s"), 0), f"`results/streaming/{r['dir']}/`"])
            else:
                rows_.append([r["run"]] + ["실패"] * len(stage_ids)
                             + ["-", f"`results/streaming/{r['dir']}/` : {r.get('error', '')}"])
        rows_.append(["**평균**"] + [f"**{fmt(s['avg_max_qps'], 1)}**" for s in stream["stage_averages"]] + ["", ""])
        md.append(table(["회차"] + [stage_name(st) for st in stage_ids] + ["실제 삽입 소요 (초)", "원천자료"], rows_))
        md.append("")
        md.append(f"- 판정값: 삽입이 진행 중인 측정 단계들의 평균 QPS 가운데 최솟값 = "
                  f"**{fmt(stream.get('min_avg_qps_during_insert'), 1)} QPS**")
        md.append("- 각 값은 `vdbbench_result/**/result_*.json` 의 `st_max_qps_list_list` "
                  "(단계 목록은 `st_search_stage_list`) 입니다.\n")
    else:
        md.append("미수행 (`results/streaming/summary.json` 없음)\n")

    md.append("### 2.3 지표 4 — Failover 후 정합성\n")
    if sync:
        p = sync["params"]
        md.append(f"- 동기(EAGER) 양방향 복제, {p['loaders']} 스레드 x {p['rate_per_loader']} row/s = "
                  f"초당 {p['total_rate']} row 삽입 중 마스터 프로세스 kill, 벡터 차원 {p['dim']}")
        nd = sync.get("nodes") or {}
        if nd:
            where = "노드마다 장비(컨테이너) 하나" if nd.get("separate_nodes") else "한 장비에 인스턴스 2개"
            md.append(f"- 노드 배치: {where} — 마스터 `{nd.get('master')}`, 대기 `{nd.get('standby')}`")
        md.append(f"- 측정 시각: {sync['time']}\n")
        rows_ = [[x["cycle"], f"{x['standby_rows']:,}", f"{x['master_rows']:,}", f"{x['identical_rows']:,}",
                  fmt(x["match_pct"], 4), "일치" if x["match"] else "**불일치**",
                  f"`results/{x['standby_file']}`<br>`results/{x['master_file']}`"] for x in sync["cycles"]]
        rows_.append(["**평균**", "", "", "", f"**{fmt(sync.get('avg_match_pct'), 4)}**", "", ""])
        md.append(table(["회차", "대기노드 row 수 (마스터 kill 직후)", "마스터 row 수 (재기동 후)",
                         "양쪽 동일 row 수", "일치율 (%)", "결과", "원천자료 (전체 row 덤프)"], rows_))
        md.append("")
        md.append("- 일치율 = 양쪽 파일에 동일하게 존재하는 row 수 / 두 파일 중 큰 쪽의 row 수. "
                  "각 row 는 `id|벡터값` 한 줄입니다.")
        md.append("- 테스트 프로그램 출력 전체: `results/repl_sync/output.log`\n")
    else:
        md.append("미수행 (`results/repl_sync/summary.json` 없음)\n")

    md.append("### 2.4 지표 5 — 복제 지연 시간\n")
    if lag:
        p = lag["params"]
        md.append(f"- 비동기(LAZY) 복제, 회차당 {p['rows']} row 를 한 번에 삽입(1 commit)한 뒤 "
                  f"대기노드에 모두 반영될 때까지의 시간, 벡터 차원 {p['dim']}")
        nd = lag.get("nodes") or {}
        if nd:
            where = "노드마다 장비(컨테이너) 하나" if nd.get("separate_nodes") else "한 장비에 인스턴스 2개"
            md.append(f"- 노드 배치: {where} — 마스터 `{nd.get('master')}`, 대기 `{nd.get('standby')}`")
        md.append(f"- 측정 시각: {lag['time']}\n")
        rows_ = [[x["cycle"], fmt(x["insert_s"], 3), fmt(x["replicate_s"], 3), fmt(x["total_s"], 3)]
                 for x in lag["cycles"]]
        rows_.append(["**평균**", f"**{fmt(lag.get('avg_insert_s'), 3)}**",
                      f"**{fmt(lag.get('avg_replicate_s'), 3)}**", ""])
        md.append(table(["회차", "삽입 시간 (초)", "복제 지연 시간 (초)", "합계 (초)"], rows_))
        md.append("")
        md.append("- 복제 지연 시간 = 마스터에서 삽입(commit)이 끝난 시각부터 대기노드의 row 수가 "
                  "목표치에 도달한 시각까지 (0.001초 간격 확인).")
        md.append("- 원천자료: `results/repl_lag/output.log`\n")
    else:
        md.append("미수행 (`results/repl_lag/summary.json` 없음)\n")

    md.append("## 3. 테스트 환경\n")
    env_rows = []
    infos = {}
    for role, label in (("server", "서버 (이중화 테스트 컨테이너)"), ("client", "클라이언트 (VectorDBBench)"),
                        ("host", "수동 설치 장비")):
        info = sysinfo_brief(root, role)
        if info:
            infos[role] = info
            env_rows.append([label, info.get("os", "-"), info.get("cpu model", "-"), info.get("cpu cores", "-"),
                             info.get("memory total", "-"), info.get("VectorDBBench", "-")[:12],
                             f"`results/env/{role}_sysinfo.txt`"])
    if env_rows:
        md.append(table(["역할", "OS", "CPU", "코어 수", "메모리", "VectorDBBench commit", "상세"], env_rows))
        md.append("")
        md.append("- 컨테이너 안에서 본 값입니다. Windows Docker Desktop 에서는 WSL2 가상머신에 할당된 자원이 표시됩니다.\n")
    else:
        md.append("기록 없음 (`results/env/`)\n")

    md.append("## 4. 원천자료 위치 요약\n")
    md.append(table(["지표", "폴더", "주요 파일"], [
        ["1, 2", "`results/search/run_NN/`",
         "`command.txt`(실행 명령), `console.log`, `vectordb_bench.log`, `vdbbench_result/**/result_*.json`"],
        ["3", "`results/streaming/run_NN/`",
         "`command.txt`, `console.log`, `vectordb_bench.log`, `vdbbench_result/**/result_*.json`"],
        ["4", "`results/repl_sync/`",
         "`command.txt`, `output.log`, `altibase_failback_out/cycle_NN_standby_before.tsv`, `cycle_NN_master_after.tsv`"],
        ["5", "`results/repl_lag/`", "`command.txt`, `output.log`"],
        ["환경", "`results/env/`", "`server_sysinfo.txt`, `client_sysinfo.txt`"],
    ]))
    md.append("")
    text = "\n".join(md) + "\n"
    return text, {"time": c.now(), "items": items, "search": search, "streaming": stream,
                  "repl_sync": sync, "repl_lag": lag, "env": infos}


# --------------------------------------------------------------------------- #
# 아주 단순한 Markdown -> HTML (이 보고서에서 쓰는 문법만 처리)
# --------------------------------------------------------------------------- #
def inline(s):
    s = html.escape(s, quote=False).replace("&lt;br&gt;", "<br>")
    out, i = [], 0
    while i < len(s):
        if s.startswith("**", i):
            j = s.find("**", i + 2)
            if j > 0:
                out.append("<b>" + s[i + 2:j] + "</b>")
                i = j + 2
                continue
        if s[i] == "`":
            j = s.find("`", i + 1)
            if j > 0:
                out.append("<code>" + s[i + 1:j] + "</code>")
                i = j + 1
                continue
        out.append(s[i])
        i += 1
    return "".join(out)


def to_html(md_text):
    lines = md_text.splitlines()
    out, i = [], 0
    while i < len(lines):
        ln = lines[i]
        if ln.startswith("#"):
            lvl = len(ln) - len(ln.lstrip("#"))
            out.append(f"<h{lvl}>{inline(ln[lvl:].strip())}</h{lvl}>")
        elif ln.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append([x.strip() for x in lines[i].strip().strip("|").split("|")])
                i += 1
            out.append("<table><tr>" + "".join(f"<th>{inline(x)}</th>" for x in rows[0]) + "</tr>")
            for r in rows[2:]:
                cls = ""
                joined = " ".join(r)
                if PASS in joined and FAIL not in joined:
                    cls = ' class="pass"'
                if FAIL in joined or "불일치" in joined or "실패" in joined:
                    cls = ' class="fail"'
                out.append(f"<tr{cls}>" + "".join(f"<td>{inline(x)}</td>" for x in r) + "</tr>")
            out.append("</table>")
            continue
        elif ln.startswith("- "):
            out.append("<ul>")
            while i < len(lines) and lines[i].startswith("- "):
                out.append(f"<li>{inline(lines[i][2:])}</li>")
                i += 1
            out.append("</ul>")
            continue
        elif ln.strip():
            out.append(f"<p>{inline(ln)}</p>")
        i += 1
    css = ("body{font-family:'Malgun Gothic','Noto Sans KR',sans-serif;margin:2em;color:#222}"
           "table{border-collapse:collapse;margin:1em 0}th,td{border:1px solid #999;padding:6px 10px;"
           "text-align:right;vertical-align:top}th{background:#eee;text-align:center}"
           "td:nth-child(2),td:last-child{text-align:left}code{background:#f3f3f3;padding:1px 4px}"
           "tr.fail td{background:#fde8e8}h1{border-bottom:2px solid #444}h2{margin-top:2em}")
    return ("<!DOCTYPE html><html lang=\"ko\"><head><meta charset=\"utf-8\">"
            f"<title>altivector 성능 테스트 종합 결과표</title><style>{css}</style></head><body>"
            + "\n".join(out) + "</body></html>\n")


def main():
    root = c.results_root()
    os.makedirs(root, exist_ok=True)
    text, data = build()
    with open(os.path.join(root, "REPORT.md"), "w", encoding="utf-8") as f:
        f.write(text)
    with open(os.path.join(root, "REPORT.html"), "w", encoding="utf-8") as f:
        f.write(to_html(text))
    c.write_json(os.path.join(root, "report.json"), data)
    sys.stdout.write(text)
    print(f"[report] {os.path.join(root, 'REPORT.md')}")
    print(f"[report] {os.path.join(root, 'REPORT.html')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
