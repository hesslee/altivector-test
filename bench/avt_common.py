"""altivector-test 공통 도우미 (표준 라이브러리만 사용)."""
import datetime
import json
import os
import shutil
import sys


def env(name, default=""):
    """환경변수 값. 비어 있거나 없으면 default."""
    v = os.environ.get(name, "")
    v = v.strip() if v is not None else ""
    return v if v != "" else default


def env_int(name, default):
    return int(env(name, str(default)))


def env_float(name, default):
    return float(env(name, str(default)))


def repeat(specific_name):
    """개별 반복 횟수 설정이 비어 있으면 공통 REPEAT 를 쓴다."""
    return int(env(specific_name, env("REPEAT", "10")))


def results_root():
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.abspath(env("AVT_RESULTS", os.path.join(os.path.dirname(here), "results")))


def vdbbench_dir():
    here = os.path.dirname(os.path.abspath(__file__))
    d = env("VDBBENCH_DIR", os.path.join(os.path.dirname(here), "work", "VectorDBBench"))
    if not os.path.isdir(os.path.join(d, "vectordb_bench")):
        sys.exit(f"[avt] VectorDBBench 를 찾을 수 없습니다: {d}  (VDBBENCH_DIR 환경변수를 확인하세요)")
    return os.path.abspath(d)


def now():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def stamp():
    return datetime.datetime.now().strftime("%Y%m%d_%H%M%S")


def fresh_test_dir(test_name):
    """results/<test_name> 을 새로 만든다. 이전 결과는 results/_archive/<시각>/<test_name> 으로 옮긴다."""
    root = results_root()
    d = os.path.join(root, test_name)
    if os.path.isdir(d) and os.listdir(d):
        arch = os.path.join(root, "_archive", stamp())
        os.makedirs(arch, exist_ok=True)
        shutil.move(d, os.path.join(arch, test_name))
        print(f"[avt] 이전 결과를 보관했습니다: {os.path.join(arch, test_name)}")
    os.makedirs(d, exist_ok=True)
    return d


def write_json(path, obj):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=2, ensure_ascii=False)
        f.write("\n")


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def mean(values):
    vals = [v for v in values if v is not None]
    return sum(vals) / len(vals) if vals else None


class Tee:
    """print 출력을 화면과 파일에 동시에 남긴다."""

    def __init__(self, path):
        self._f = open(path, "a", encoding="utf-8")  # noqa: SIM115
        self._out = sys.stdout

    def write(self, s):
        self._out.write(s)
        self._f.write(s)
        self._f.flush()
        return len(s)

    def flush(self):
        self._out.flush()
        self._f.flush()

    def isatty(self):
        return False


def altibase_conn_info():
    return {
        "host": env("ALTIBASE_HOST", "127.0.0.1"),
        "port": env_int("ALTIBASE_PORT", 21121),
    }


def banner(title):
    line = "=" * 78
    print(f"\n{line}\n {title}\n{line}", flush=True)
