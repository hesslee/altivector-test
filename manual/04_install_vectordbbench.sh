#!/bin/bash
# [수동 설치 4단계] VectorDBBench(Altibase 클라이언트 포함)를 설치한다.
#                   서버 장비(이중화 테스트용)와 클라이언트 장비(검색/스트리밍 테스트용) 모두에서 실행.
#   - Python 3.11 은 uv 가 사용자 홈에 내려받는다 (시스템 Python 을 바꾸지 않는다).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

if ! command -v uv >/dev/null 2>&1; then
    echo "==> uv 설치 (Python 설치/가상환경 도구)"
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$PATH"
fi

if [ ! -d "$VDBBENCH_DIR/.git" ]; then
    echo "==> VectorDBBench 내려받기: $VDBBENCH_REPO ($VDBBENCH_REF)"
    mkdir -p "$(dirname "$VDBBENCH_DIR")"
    git clone "$VDBBENCH_REPO" "$VDBBENCH_DIR"
fi
git -C "$VDBBENCH_DIR" fetch --quiet origin || echo "    (경고) 저장소에서 새 내용을 받아오지 못했습니다. 이미 받아 둔 소스를 씁니다."
git -C "$VDBBENCH_DIR" checkout --quiet "$VDBBENCH_REF"
# 브랜치 이름이면 저장소의 최신 commit 으로 맞춘다 (다시 실행했을 때 옛 소스에 머물지 않도록)
if git -C "$VDBBENCH_DIR" rev-parse --verify --quiet "refs/remotes/origin/$VDBBENCH_REF" >/dev/null; then
    git -C "$VDBBENCH_DIR" merge --quiet --ff-only "origin/$VDBBENCH_REF"
fi
echo "    commit: $(git -C "$VDBBENCH_DIR" rev-parse HEAD)"

echo "==> Python 3.11 가상환경: $AVT_VENV"
uv python install 3.11
[ -x "$AVT_VENV/bin/python" ] || uv venv --python 3.11 "$AVT_VENV"
echo "==> VectorDBBench + pyodbc 설치 (몇 분 걸립니다)"
(cd "$VDBBENCH_DIR" && VIRTUAL_ENV="$AVT_VENV" uv pip install -e ".[altibase]")
"$AVT_VENV/bin/python" -c "import pyodbc, vectordb_bench; print('    vectordb_bench, pyodbc 설치 확인')"
echo "완료. 다음: ./manual/avt.sh check   (DB 접속 확인)"
