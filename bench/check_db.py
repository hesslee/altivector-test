#!/usr/bin/env python3
"""벤치마크 대상 Altibase 서버 접속 확인 (ALTIBASE_HOST / ALTIBASE_PORT)."""
import sys
import time

import avt_common as c


def main():
    import pyodbc
    from vectordb_bench.backend.clients.altibase.config import AltibaseConfig

    conn = c.altibase_conn_info()
    cs = AltibaseConfig(host=conn["host"], port=conn["port"]).to_dict()["connection_string"]
    wait = int(sys.argv[1]) if len(sys.argv) > 1 else 0
    deadline = time.time() + wait
    while True:
        try:
            db = pyodbc.connect(cs, autocommit=True, timeout=10)
            cur = db.cursor()
            cur.execute("SELECT PRODUCT_VERSION FROM V$VERSION")
            ver = cur.fetchone()[0]
            db.close()
            print(f"[check] 접속 성공: {conn['host']}:{conn['port']}  Altibase {str(ver).strip()}")
            return 0
        except Exception as e:  # noqa: BLE001
            if time.time() >= deadline:
                print(f"[check] 접속 실패: {conn['host']}:{conn['port']}\n        {e}")
                return 1
            time.sleep(3)


if __name__ == "__main__":
    sys.exit(main())
