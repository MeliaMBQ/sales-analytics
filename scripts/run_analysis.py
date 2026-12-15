#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
run_analysis.py · 执行 sql/ 下的分析脚本，汇总为 outputs/metrics.json

用法：
    python scripts/run_analysis.py

说明：
    · 所有业务指标均由 sql/03 ~ 08 的查询产出，本脚本只负责按顺序执行与组装
    · 输出为结构化 JSON，方便二次开发（生成报告 / 看板 / 图表）
    · 只有 python 标准库依赖
"""
from __future__ import annotations

import argparse
import json
import sqlite3
import sys
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DB = ROOT / "data" / "sales.db"
SQL_DIR = ROOT / "sql"
OUT_FILE = ROOT / "outputs" / "metrics.json"

# SQL 文件 → 查询结果在 JSON 中的键（按文件内语句顺序）
PLAN: list[tuple[str, list[str]]] = [
    ("03_kpi_overview.sql", ["overview", "sides", "order_mix"]),
    ("04_funnel.sql", ["funnel", "fan_types", "funnel_scenario", "front_group_funnel"]),
    ("05_channel_roi.sql", ["channels", "channel_quadrants", "platforms", "budget_reallocation"]),
    ("06_team_efficiency.sql", ["groups", "concentration", "top_employees", "team_gap"]),
    ("07_commission.sql", ["commission_by_side", "commission_by_post", "commission_top",
                           "tier_check", "tier_boundary", "commission_ratio"]),
    ("08_trend.sql", ["daily", "halves", "half_change", "volatility"]),
]


def split_statements(sql_text: str) -> list[str]:
    """按 SQLite 语法把文件拆成可执行语句，忽略纯注释行。"""
    stmts: list[str] = []
    buf: list[str] = []
    for line in sql_text.splitlines():
        if line.strip().startswith("--"):
            continue
        buf.append(line)
        chunk = "\n".join(buf)
        if sqlite3.complete_statement(chunk):
            stmt = chunk.strip()
            if stmt and stmt != ";":
                stmts.append(stmt)
            buf = []
    return stmts


def run_file(conn: sqlite3.Connection, path: Path, keys: list[str]) -> dict[str, Any]:
    stmts = split_statements(path.read_text(encoding="utf-8"))
    if len(stmts) != len(keys):
        raise ValueError(f"{path.name} 语句数 {len(stmts)} != 预期 {len(keys)}")
    result: dict[str, Any] = {}
    for stmt, key in zip(stmts, keys):
        cur = conn.execute(stmt)
        cols = [d[0] for d in cur.description or []]
        rows = cur.fetchall()
        if len(rows) == 1 and len(cols) > 1:
            result[key] = dict(zip(cols, rows[0]))
        else:
            result[key] = [dict(zip(cols, r)) for r in rows]
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description="执行 SQL 分析并输出 metrics.json")
    parser.add_argument("--db", type=Path, default=DEFAULT_DB)
    parser.add_argument("--out", type=Path, default=OUT_FILE)
    args = parser.parse_args()

    if not args.db.exists():
        print("未找到数据库，请先运行：python scripts/build_database.py", file=sys.stderr)
        sys.exit(1)

    conn = sqlite3.connect(str(args.db))
    try:
        payload: dict[str, Any] = {
            "meta": {
                "project": "双引擎销售运营分析",
                "period": {"start": "2026-03-01", "end": "2026-03-14", "days": 14},
                "currency": "CNY",
                "notes": [
                    "金额为脱敏缩放后的相对口径，比率与结构结论可直接使用",
                    "线索表 CH00 为后端内部转单通道，渠道分析排除 CH00",
                ],
            }
        }
        for filename, keys in PLAN:
            payload.update(run_file(conn, SQL_DIR / filename, keys))
    finally:
        conn.close()

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"指标已生成：{args.out}（{args.out.stat().st_size / 1024:.1f} KB）")
    print("  sections:", ", ".join(k for k in payload.keys() if k != "meta"))


if __name__ == "__main__":
    main()
