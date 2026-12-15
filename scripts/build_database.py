#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
build_database.py · 从 data/raw/*.csv 重建 data/sales.db

用法：
    python scripts/build_database.py

流程：
    1. 执行 sql/01_schema.sql（建表、索引、视图）
    2. 按表结构读取 CSV（utf-8-sig，自动去 BOM），按列类型转换后写入
    3. 做装载校验：行数、金额合计、外键完整性

只依赖 Python 3.9+ 标准库，无第三方包。
"""
from __future__ import annotations

import argparse
import csv
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DB = ROOT / "data" / "sales.db"
DEFAULT_RAW = ROOT / "data" / "raw"
SCHEMA_SQL = ROOT / "sql" / "01_schema.sql"

# 表 → (列顺序, 数值列, 文本列)
TABLES: dict[str, dict] = {
    "dim_date": {
        "cols": ["date_key", "full_date", "year", "quarter", "month", "month_name",
                 "day", "day_of_week", "day_name", "week_of_year", "is_weekend", "period"],
        "ints": {"date_key", "year", "quarter", "month", "day", "day_of_week", "week_of_year", "is_weekend"},
        "floats": set(),
    },
    "dim_group": {
        "cols": ["group_id", "group_name", "side", "headcount", "leader_id"],
        "ints": {"headcount"},
        "floats": set(),
    },
    "dim_employee": {
        "cols": ["employee_id", "employee_name", "post", "side", "group_id", "group_name", "hire_date", "is_active"],
        "ints": {"is_active"},
        "floats": set(),
    },
    "dim_channel": {
        "cols": ["channel_id", "channel_name", "platform", "channel_type", "is_paid"],
        "ints": {"is_paid"},
        "floats": set(),
    },
    "dim_product": {
        "cols": ["product_id", "product_name", "category", "list_price"],
        "ints": set(),
        "floats": {"list_price"},
    },
    "dim_commission_rule": {
        "cols": ["rule_id", "side", "role_level", "base_type", "tier_min", "tier_max", "rate"],
        "ints": set(),
        "floats": {"tier_min", "tier_max", "rate"},
    },
    "fact_leads": {
        "cols": ["lead_id", "lead_date", "date_key", "channel_id", "group_id", "employee_id",
                 "is_valid", "is_fans", "is_vertical", "is_first_order", "lead_cost"],
        "ints": {"date_key", "is_valid", "is_fans", "is_vertical", "is_first_order"},
        "floats": {"lead_cost"},
    },
    "fact_orders": {
        "cols": ["order_id", "order_date", "date_key", "channel_id", "group_id", "employee_id",
                 "product_id", "order_type", "order_amt", "settled_amt", "order_status",
                 "is_signed", "refund_amt"],
        "ints": {"date_key", "is_signed"},
        "floats": {"order_amt", "settled_amt", "refund_amt"},
    },
}

# 装载顺序：先维表后事实表
LOAD_ORDER = [
    "dim_date", "dim_group", "dim_employee", "dim_channel", "dim_product",
    "dim_commission_rule", "fact_leads", "fact_orders",
]


def parse_value(raw: str, col: str, spec: dict):
    val = raw.strip()
    if val == "":
        return None
    if col in spec["ints"]:
        return int(float(val))
    if col in spec["floats"]:
        return float(val)
    return val


def load_csv(conn: sqlite3.Connection, table: str, raw_dir: Path) -> int:
    spec = TABLES[table]
    path = raw_dir / f"{table}.csv"
    if not path.exists():
        raise FileNotFoundError(f"缺少数据文件：{path}")

    with path.open("r", encoding="utf-8-sig", newline="") as f:
        reader = csv.reader(f)
        header = [h.strip() for h in next(reader)]
        if header != spec["cols"]:
            raise ValueError(
                f"{table} 列顺序不符：\n  CSV : {header}\n  预期: {spec['cols']}"
            )
        rows = []
        for line_no, row in enumerate(reader, start=2):
            if not row or all(c.strip() == "" for c in row):
                continue
            if len(row) != len(header):
                raise ValueError(f"{table}.csv 第 {line_no} 行列数 {len(row)} != {len(header)}")
            rows.append([parse_value(v, c, spec) for c, v in zip(header, row)])

    placeholders = ",".join("?" * len(spec["cols"]))
    cols = ",".join(spec["cols"])
    conn.executemany(f"INSERT INTO {table} ({cols}) VALUES ({placeholders})", rows)
    return len(rows)


def check(conn: sqlite3.Connection) -> None:
    """装载后的硬校验，任一失败即退出。"""
    cur = conn.cursor()
    errors: list[str] = []

    expected_rows = {"fact_orders": 1277, "fact_leads": 20360, "dim_employee": 114, "dim_channel": 20}
    for table, exp in expected_rows.items():
        actual = cur.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
        if actual != exp:
            errors.append(f"{table} 行数 {actual} != {exp}")

    gmv, settled, refund = cur.execute(
        "SELECT ROUND(SUM(order_amt), 2), ROUND(SUM(settled_amt), 2), ROUND(SUM(refund_amt), 2) FROM fact_orders"
    ).fetchone()
    if abs(gmv - 2275517.22) > 0.01:
        errors.append(f"订单金额合计 {gmv} != 2275517.22")
    if abs(settled - 1676035.51) > 0.01:
        errors.append(f"签收金额合计 {settled} != 1676035.51")
    if abs(refund - 89878.17) > 0.01:
        errors.append(f"退款金额合计 {refund} != 89878.17")

    cost, leads = cur.execute("SELECT ROUND(SUM(lead_cost), 2), COUNT(*) FROM fact_leads").fetchone()
    if abs(cost - 1528795.17) > 0.01:
        errors.append(f"投放成本合计 {cost} != 1528795.17")
    if leads != 20360:
        errors.append(f"线索行数 {leads} != 20360")

    # 外键完整性（SQLite 默认不强制，这里显式检查）
    fk_checks = [
        ("fact_orders.group_id → dim_group", "SELECT COUNT(*) FROM fact_orders o LEFT JOIN dim_group g ON o.group_id=g.group_id WHERE g.group_id IS NULL"),
        ("fact_orders.employee_id → dim_employee", "SELECT COUNT(*) FROM fact_orders o LEFT JOIN dim_employee e ON o.employee_id=e.employee_id WHERE e.employee_id IS NULL"),
        ("fact_orders.channel_id → dim_channel", "SELECT COUNT(*) FROM fact_orders o LEFT JOIN dim_channel c ON o.channel_id=c.channel_id WHERE c.channel_id IS NULL"),
        ("fact_orders.product_id → dim_product", "SELECT COUNT(*) FROM fact_orders o LEFT JOIN dim_product p ON o.product_id=p.product_id WHERE p.product_id IS NULL"),
        ("fact_leads.group_id → dim_group", "SELECT COUNT(*) FROM fact_leads l LEFT JOIN dim_group g ON l.group_id=g.group_id WHERE g.group_id IS NULL"),
        ("fact_leads.employee_id → dim_employee", "SELECT COUNT(*) FROM fact_leads l LEFT JOIN dim_employee e ON l.employee_id=e.employee_id WHERE e.employee_id IS NULL"),
        ("fact_leads.channel_id → dim_channel", "SELECT COUNT(*) FROM fact_leads l LEFT JOIN dim_channel c ON l.channel_id=c.channel_id WHERE c.channel_id IS NULL"),
    ]
    for name, sql in fk_checks:
        n = cur.execute(sql).fetchone()[0]
        if n:
            errors.append(f"外键不完整：{name} 有 {n} 条孤儿记录")

    # 视图可用性
    for view in ("v_employee_performance", "v_commission_detail", "v_daily_summary"):
        cur.execute(f"SELECT COUNT(*) FROM {view}").fetchone()

    if errors:
        raise SystemExit("装载校验失败：\n  - " + "\n  - ".join(errors))


def build(db_path: Path = DEFAULT_DB, raw_dir: Path = DEFAULT_RAW) -> None:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    if db_path.exists():
        db_path.unlink()  # 全量重建，避免旧数据残留

    conn = sqlite3.connect(str(db_path))
    try:
        conn.executescript(SCHEMA_SQL.read_text(encoding="utf-8"))
        counts = {}
        for table in LOAD_ORDER:
            counts[table] = load_csv(conn, table, raw_dir)
        conn.commit()
        check(conn)
    finally:
        conn.close()

    size_kb = db_path.stat().st_size / 1024
    print(f"数据库已重建：{db_path}（{size_kb:.0f} KB）")
    for t in LOAD_ORDER:
        print(f"  {t:<22} {counts[t]:>6} 行")
    print("装载校验通过：行数 / 金额合计 / 外键完整性 / 视图可用性 ✓")


def main() -> None:
    parser = argparse.ArgumentParser(description="从 CSV 重建 SQLite 数据仓库")
    parser.add_argument("--db", type=Path, default=DEFAULT_DB, help="输出数据库路径")
    parser.add_argument("--raw", type=Path, default=DEFAULT_RAW, help="原始 CSV 目录")
    args = parser.parse_args()
    build(args.db, args.raw)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # noqa: BLE001
        print(f"错误：{exc}", file=sys.stderr)
        sys.exit(1)
