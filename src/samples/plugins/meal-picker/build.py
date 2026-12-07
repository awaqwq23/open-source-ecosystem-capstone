#!/usr/bin/env python3
"""Inject the crawled merchant dataset into main.template.js -> main.js."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

PLACEHOLDER = "__MERCHANTS__"


def compact(record: dict) -> dict:
    return {
        "id": record["id"],
        "name": record["name"].strip()[:64],
        "area": record["area"],
        "kind": record["kind"],
        "lat": record["lat"],
        "lng": record["lon"],
        "rating": record["rating"],
        "price": record["price"],
        "address": (record.get("address") or "").strip()[:120],
        "hours": (record.get("hours") or "").strip()[:120],
        "phone": (record.get("phone") or "").strip()[:60],
        "tags": [tag[:24] for tag in record.get("tags", [])[:8]],
        "image": record.get("image", ""),
        "source": record.get("source", ""),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path(__file__).with_name("merchants.json"))
    parser.add_argument(
        "--template",
        type=Path,
        default=Path(__file__).with_name("main.template.js"),
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path(__file__).with_name("main.js"),
    )
    args = parser.parse_args()

    document = json.loads(args.data.read_text(encoding="utf-8"))
    merchants = [compact(record) for record in document["pois"]]
    payload = json.dumps(merchants, ensure_ascii=False, separators=(",", ":"))
    template = args.template.read_text(encoding="utf-8")
    if template.count(PLACEHOLDER) != 1:
        raise SystemExit("template must contain exactly one __MERCHANTS__ placeholder")
    output = template.replace(PLACEHOLDER, payload)
    args.output.write_text(output, encoding="utf-8", newline="\n")
    print(
        f"built {args.output} with {len(merchants)} merchants "
        f"({len(output.encode('utf-8'))} bytes, source={document.get('generatedAt', '')})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
