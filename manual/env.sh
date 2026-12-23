#!/bin/bash
# 수동 설치 환경 공통 설정. 다른 스크립트가 불러 쓴다 (직접 실행하지 않는다).
#   사용: source manual/env.sh
#
# config/test.env 를 읽고, 설치 위치와 실행 환경변수를 정한다.
#   AVT_INSTANCE_BASE  Altibase 설치 위치           (기본: $HOME/altivector)
#   VDBBENCH_DIR       VectorDBBench 소스 위치      (기본: <저장소>/work/VectorDBBench)
#   AVT_RESULTS        결과 폴더                    (기본: <저장소>/results)

AVT_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AVT_CONF="$AVT_REPO/config/test.env"
if [ ! -f "$AVT_CONF" ]; then
    echo "오류: $AVT_CONF 파일이 없습니다. 먼저 실행하세요:  cp config/test.env.example config/test.env" >&2
    return 1 2>/dev/null || exit 1
fi
while IFS= read -r _line || [ -n "$_line" ]; do
    _line="${_line%$'\r'}"
    case "$_line" in ''|\#*) continue ;; esac
    case "$_line" in *=*) ;; *) continue ;; esac
    _key="${_line%%=*}"; _val="${_line#*=}"
    case "$_key" in *[!A-Za-z0-9_]*) continue ;; esac
    export "$_key=$_val"
done < "$AVT_CONF"
unset _line _key _val

export AVT_REPO
export AVT_INSTANCE_BASE="${AVT_INSTANCE_BASE:-$HOME/altivector}"
export VDBBENCH_DIR="${VDBBENCH_DIR:-$AVT_REPO/work/VectorDBBench}"
export AVT_VENV="${AVT_VENV:-$AVT_REPO/work/venv}"
export AVT_RESULTS="${AVT_RESULTS:-$AVT_REPO/results}"
export DATASET_LOCAL_DIR="${DATASET_LOCAL_DIR:-$AVT_REPO/work/dataset}"
export AVT_PYTHON="$AVT_VENV/bin/python"

# 수동 설치에서는 1번 인스턴스가 벤치마크 DB 를 겸한다.
export AVT_MEM_MAX_1="${DB_MEM_MAX_DB_SIZE:-20G}"
export AVT_MEM_MAX_2="${REPL_MEM_MAX_DB_SIZE:-4G}"
export AVT_BUFFER_AREA_SIZE="${DB_BUFFER_AREA_SIZE:-}"

# Docker 용 기본값(host.docker.internal)은 수동 설치에서 의미가 없으므로 같은 장비로 본다.
if [ "${ALTIBASE_HOST:-}" = "host.docker.internal" ] || [ -z "${ALTIBASE_HOST:-}" ]; then
    export ALTIBASE_HOST=127.0.0.1
fi

# 이중화 노드 배치: REPL_STANDBY_ADDR 가 있으면 서버 2대(서버마다 Altibase 1개), 없으면 서버 1대(인스턴스 2개).
# 수동 설치에서는 서버 2대일 때 두 서버 모두 1번 인스턴스(포트 21121 / 복제 포트 31121)를 쓴다.
if [ -n "${REPL_STANDBY_ADDR:-}" ]; then
    export AVT_TWO_SERVERS=1
    export REPL_MASTER_PORT=21121 REPL_MASTER_REPL_PORT=31121
    export REPL_STANDBY_PORT=21121 REPL_STANDBY_REPL_PORT=31121
else
    export AVT_TWO_SERVERS=0
fi

# VectorDBBench 의 Altibase 클라이언트가 ODBC 드라이버를 찾는 기준 경로
export ALTIBASE_HOME="$AVT_INSTANCE_BASE/altibase_home"
export ALTIBASE_NLS_USE=UTF8
export PATH="$AVT_VENV/bin:$ALTIBASE_HOME/bin:$HOME/.local/bin:$PATH"
export LD_LIBRARY_PATH="$ALTIBASE_HOME/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
# (개발용 이미지에서 꺼낸 패키지에만 들어 있는 OpenSSL 1.0.2 라이브러리. SSL 접속을 쓸 때만 필요)
if [ -d "$AVT_INSTANCE_BASE/openssl-1.0.2l/lib" ]; then
    export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:$AVT_INSTANCE_BASE/openssl-1.0.2l/lib"
fi
