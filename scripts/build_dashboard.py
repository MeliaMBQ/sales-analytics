#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
build_dashboard.py · 生成单文件交互看板 dashboard/index.html

用法：
    python scripts/build_dashboard.py

流程：
    1. 从 data/sales.db 取数，组装成紧凑 JSON（订单明细 + 线索日汇总）
    2. 读取 dashboard/template.html，把数据注入占位符
    3. 输出 dashboard/index.html（单文件、离线可用、无外部依赖）
"""
from __future__ import annotations

import argparse
import json
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB = ROOT / "data" / "sales.db"
TEMPLATE = ROOT / "dashboard" / "template.html"
OUT = ROOT / "dashboard" / "index.html"
PLACEHOLDER = "/*__DASHBOARD_DATA__*/"


def build_payload(conn: sqlite3.Connection) -> dict:
    dates = [r[0] for r in conn.execute("SELECT full_date FROM dim_date ORDER BY date_key")]
    date_idx = {d: i for i, d in enumerate(dates)}

    groups = [
        {"id": r[0], "name": r[1], "side": r[2], "headcount": r[3]}
        for r in conn.execute("SELECT group_id, group_name, side, headcount FROM dim_group ORDER BY group_id")
    ]
    channels = [
        {"id": r[0], "name": r[1], "platform": r[2], "type": r[3], "paid": r[4]}
        for r in conn.execute(
            "SELECT channel_id, channel_name, platform, channel_type, is_paid FROM dim_channel ORDER BY channel_id"
        )
    ]
    products = [
        {"id": r[0], "name": r[1], "category": r[2]}
        for r in conn.execute("SELECT product_id, product_name, category FROM dim_product ORDER BY product_id")
    ]

    orders = []
    for r in conn.execute(
        """SELECT o.order_date, g.side, o.group_id, o.channel_id, o.employee_id, o.product_id,
                  o.order_type, o.order_amt, o.settled_amt, o.refund_amt, o.order_status
           FROM fact_orders o JOIN dim_group g ON o.group_id = g.group_id
           ORDER BY o.order_date, o.order_id"""
    ):
        orders.append({
            "d": date_idx[r[0]], "s": r[1], "g": r[2], "c": r[3], "e": r[4], "p": r[5],
            "t": "复购" if r[6] == "复购" else "首购",
            "a": round(r[7], 2), "se": round(r[8], 2), "r": round(r[9], 2), "k": r[10],
        })

    leads = []
    for r in conn.execute(
        """SELECT l.lead_date, g.side, l.group_id, l.channel_id,
                  COUNT(*), SUM(l.is_fans), SUM(l.is_vertical),
                  SUM(CASE WHEN l.is_vertical = 1 THEN l.is_fans ELSE 0 END),
                  SUM(l.is_first_order),
                  SUM(CASE WHEN l.is_vertical = 1 THEN l.is_first_order ELSE 0 END),
                  ROUND(SUM(l.lead_cost), 2)
           FROM fact_leads l JOIN dim_group g ON l.group_id = g.group_id
           GROUP BY l.lead_date, g.side, l.group_id, l.channel_id
           ORDER BY l.lead_date, l.group_id, l.channel_id"""
    ):
        leads.append({
            "d": date_idx[r[0]], "s": r[1], "g": r[2], "c": r[3],
            "n": r[4], "f": r[5], "v": r[6], "vf": r[7], "fo": r[8], "vfo": r[9], "cost": r[10],
        })

    return {
        "meta": {
            "title": "销售运营驾驶舱",
            "subtitle": "SALES OPERATIONS · 2026-03",
            "start": dates[0],
            "end": dates[-1],
            "days": len(dates),
        },
        "dates": dates,
        "groups": groups,
        "channels": channels,
        "products": products,
        "orders": orders,
        "leads": leads,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="生成单文件看板")
    parser.add_argument("--db", type=Path, default=DB)
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args()

    if not args.db.exists():
        print("未找到数据库，请先运行：python scripts/build_database.py", file=sys.stderr)
        sys.exit(1)
    if not TEMPLATE.exists():
        print(f"未找到模板：{TEMPLATE}", file=sys.stderr)
        sys.exit(1)

    conn = sqlite3.connect(str(args.db))
    try:
        payload = build_payload(conn)
    finally:
        conn.close()

    data_json = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
    template = TEMPLATE.read_text(encoding="utf-8")
    if PLACEHOLDER not in template:
        raise SystemExit(f"模板缺少占位符：{PLACEHOLDER}")
    html = template.replace(PLACEHOLDER, data_json, 1)

    args.out.write_text(html, encoding="utf-8")
    print(f"看板已生成：{args.out}（{args.out.stat().st_size / 1024:.0f} KB）")
    print(f"  订单明细 {len(payload['orders']):,} 行 · 线索日汇总 {len(payload['leads']):,} 行")


if __name__ == "__main__":
    main()
