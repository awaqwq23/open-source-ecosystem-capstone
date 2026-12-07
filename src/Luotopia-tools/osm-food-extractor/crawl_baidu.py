#!/usr/bin/env python3
"""Crawl Baidu Map mobile search for food POIs around Wuhan University.

Usage:
  python -I crawl_baidu.py --output baidu-food.json
  python -I crawl_baidu.py --query "武汉大学食堂" --max-pages 2 --output probe.json

The output records are WGS-84 and are intended to be merged with the OSM
extract. Baidu Map data is used here as a development-time reference for the
course demo; check the provider's terms before redistributing it publicly.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import baidu_map  # noqa: E402

DEFAULT_QUERIES = [
    "武汉大学食堂",
    "武汉大学餐厅",
    "武汉大学美食",
    "武汉大学小吃",
    "武汉大学火锅",
    "武汉大学烧烤",
    "武汉大学奶茶",
    "武汉大学咖啡",
    "武汉大学早餐",
    "武汉大学夜宵",
    "珞珈山美食",
    "八一路美食",
    "广埠屯美食",
    "街道口美食",
    "珞喻路美食",
    "东湖美食",
    "水果湖美食",
    "武汉大学医学部食堂",
    "武汉大学工学部食堂",
    "武汉大学信息学部食堂",
    "武汉大学文理学部食堂",
    "中南医院美食",
    "武汉大学面馆",
    "武汉大学快餐",
    "武汉大学饺子",
    "武汉大学麻辣烫",
    "武汉大学甜品",
    "武汉大学汉堡",
    "武汉大学炸鸡",
    "武汉大学饮品",
]


def merge_record(records: dict[str, dict], record: dict) -> bool:
    key = record["uid"] or (
        f"{record['name']}@{record['lat']:.5f},{record['lon']:.5f}"
    )
    existing = records.get(key)
    if existing is None:
        records[key] = record
        return True
    for field in ("address", "openingHours", "phone", "rating", "price", "tags", "brand"):
        if not existing.get(field) and record.get(field):
            existing[field] = record[field]
    return False


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--query", action="append", default=[])
    parser.add_argument("--max-pages", type=int, default=10)
    parser.add_argument("--delay", type=float, default=0.7)
    parser.add_argument(
        "--debug-html",
        type=Path,
        default=Path(os.environ.get("TEMP", ".")) / "baidu-verification.html",
    )
    args = parser.parse_args()

    queries = args.query or DEFAULT_QUERIES
    session = baidu_map.new_session()
    records: dict[str, dict] = {}
    seen_queries: list[dict] = []

    for query in queries:
        added = 0
        pages = 0
        total = 0
        try:
            for page in baidu_map.iter_query(
                session,
                query,
                max_pages=args.max_pages,
                delay=args.delay,
            ):
                pages += 1
                total = max(total, int(page.list_info.get("total") or 0))
                for poi in page.pois:
                    record = baidu_map.poi_to_record(poi, query)
                    if record and merge_record(records, record):
                        added += 1
        except Exception as error:  # noqa: BLE001 - report and stop on challenges
            print(f"ERR {query}: {error}", flush=True)
            try:
                html = baidu_map.fetch(session, baidu_map.search_url(query))
                args.debug_html.write_text(html, encoding="utf-8")
                print(f"    saved response to {args.debug_html}")
            except Exception:
                pass
            break
        seen_queries.append(
            {"query": query, "pages": pages, "total": total, "added": added}
        )
        print(
            f"{query}: pages={pages} total={total} added={added} "
            f"records={len(records)}",
            flush=True,
        )

    result = sorted(
        records.values(),
        key=lambda item: (item["area"], item["kind"], item["name"]),
    )
    document = {
        "source": "Baidu Map mobile search",
        "sourceNote": "Development-time reference data; verify provider terms before redistribution.",
        "generatedAt": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "queries": seen_queries,
        "count": len(result),
        "pois": result,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(document, ensure_ascii=False, indent=1) + "\n",
        encoding="utf-8",
    )
    by_area: dict[str, int] = {}
    by_kind: dict[str, int] = {}
    rated = priced = hours = addresses = 0
    for record in result:
        by_area[record["area"]] = by_area.get(record["area"], 0) + 1
        by_kind[record["kind"]] = by_kind.get(record["kind"], 0) + 1
        rated += record["rating"] is not None
        priced += record["price"] is not None
        hours += bool(record["openingHours"])
        addresses += bool(record["address"])
    print(f"saved {len(result)} records -> {args.output}")
    print("areas:", ", ".join(f"{key}={value}" for key, value in sorted(by_area.items())))
    print("kinds:", ", ".join(f"{key}={value}" for key, value in sorted(by_kind.items())))
    print(
        f"fields: rating={rated} price={priced} hours={hours} address={addresses}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
