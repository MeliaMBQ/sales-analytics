#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
run_all.py · 一键跑完整条数据链路

用法：
    python scripts/run_all.py

顺序：
    1. build_database.py   从 data/raw/*.csv 重建 data/sales.db
    2. run_analysis.py     执行 sql/03 ~ 08，输出 outputs/metrics.json
    3. verify.py           61 项数据质量检查，输出质量报告
    4. build_dashboard.py  生成单文件看板 dashboard/index.html

任何一步返回非零状态码即中止。只依赖 Python 3.9+ 标准库。
"""
from __future__ import annotations

import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STEPS = [
    ("build_database.py", "重建 SQLite 数据仓库"),
    ("run_analysis.py", "执行 SQL 分析并汇总指标"),
    ("verify.py", "数据质量校验与对账"),
    ("build_dashboard.py", "生成单文件交互看板"),
]


def main() -> int:
    total = time.perf_counter()
    for i, (script, title) in enumerate(STEPS, 1):
        print(f"\n[{i}/{len(STEPS)}] {title}  ({script})")
        print("-" * 56)
        proc = subprocess.run([sys.executable, str(ROOT / "scripts" / script)], cwd=ROOT)
        if proc.returncode != 0:
            print(f"\n步骤失败：{script} 退出码 {proc.returncode}", file=sys.stderr)
            return proc.returncode
    print(f"\n全部完成，用时 {time.perf_counter() - total:.1f} 秒。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
