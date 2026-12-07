#!/usr/bin/env python3
"""Merge the OSM and Baidu Map food extracts into the plugin dataset.

OSM provides broad, ODbL-licensed coverage. Baidu Map supplies ratings, prices,
opening hours and phone numbers for the venues it covers. Records are matched
by normalized name and distance; the output stays in WGS-84.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import unicodedata
from datetime import datetime, timezone
from difflib import SequenceMatcher
from pathlib import Path

CENTER = (30.5420, 114.3570)
RADIUS_METERS = 3000.0
MATCH_DISTANCE_METERS = 120.0
DEDUPE_DISTANCE_METERS = 100.0

BAD_NAME_WORDS = (
    "停车场",
    "停车位",
    "地下车库",
    "充电站",
    "小卖部",
    "便利店",
    "超市",
    "公司",
    "服务中心",
    "公寓",
    "宿舍",
    "大堂",
    "出入口",
    "上下车点",
    "乘车点",
)
BAD_BAIDU_TAGS = ("出入口", "酒店附属设施", "购物", "公司企业")
FOOD_TAG_WORDS = (
    "美食",
    "餐饮",
    "食堂",
    "餐厅",
    "小吃",
    "咖啡",
    "奶茶",
    "茶饮",
    "火锅",
    "烧烤",
    "甜品",
    "快餐",
    "面馆",
    "饮品",
)


def haversine(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    radius = 6371000.0
    dlat = math.radians(lat2 - lat1)
    dlon = math.radians(lon2 - lon1)
    a = (
        math.sin(dlat / 2) ** 2
        + math.cos(math.radians(lat1))
        * math.cos(math.radians(lat2))
        * math.sin(dlon / 2) ** 2
    )
    return 2 * radius * math.asin(min(1.0, math.sqrt(a)))


def normalize_name(name: str) -> str:
    value = unicodedata.normalize("NFKC", name)
    value = value.replace("（", "(").replace("）", ")")
    value = re.sub(r"\([^)]*\)", "", value)
    for token in ("武汉大学", "武大", "文理学部", "工学部", "信息学部", "医学部", "学生", "教工", "食堂", "餐厅"):
        value = value.replace(token, "")
    value = re.sub(r"[\s\-—·,，。.、:：()（）]", "", value)
    return value.lower()


def display_name(name: str) -> str:
    value = name.strip()
    match = re.match(
        r"^武汉大学[（(](文理学部|工学部|信息学部|医学部)[）)]-(.+)$", value
    )
    if match:
        return f"{match.group(1)} {match.group(2)}".strip()
    return value


def bad_venue(record: dict, source: str) -> bool:
    name = record.get("name", "")
    if any(word in name for word in BAD_NAME_WORDS):
        return True
    if source == "baidu":
        tags = " ".join(
            (
                record.get("diTag", ""),
                record.get("stdTag", ""),
                record.get("tags", ""),
            )
        )
        if any(word in tags for word in BAD_BAIDU_TAGS) and not any(
            word in tags for word in FOOD_TAG_WORDS
        ):
            return True
    return False


CAMPUS_ZONES = {
    "文理学部": (30.5400, 114.3600, 1100.0),
    "工学部": (30.5455, 114.3605, 700.0),
    "信息学部": (30.5305, 114.3535, 700.0),
    "医学部": (30.5560, 114.3445, 900.0),
}


def area_for(name: str, lat: float, lon: float) -> str:
    if "文理学部" in name or any(
        word in name for word in ("桂园", "梅园", "湖滨", "枫园", "樱园", "珞珈山")
    ):
        return "文理学部"
    if "工学部" in name:
        return "工学部"
    if "信息学部" in name or "信部" in name:
        return "信息学部"
    if "医学部" in name or "杏园" in name or "珈园" in name:
        return "医学部"
    best = None
    for zone_name, (center_lat, center_lon, radius) in CAMPUS_ZONES.items():
        distance = haversine(lat, lon, center_lat, center_lon)
        if distance <= radius and (best is None or distance < best[0]):
            best = (distance, zone_name)
    return best[1] if best else "周边"


def category_for(name: str, tags: str, cuisine: str = "") -> str:
    text = " ".join((name, tags, cuisine)).lower()
    if any(word in text for word in ("火锅", "hotpot", "hot_pot", "干锅")):
        return "火锅"
    if any(word in text for word in ("烧烤", "烤串", "烤肉", "barbecue", "bbq", "grill")):
        return "烧烤"
    if any(word in text for word in ("酒吧", "酒馆", "pub")):
        return "酒吧"
    if any(word in text for word in ("咖啡", "奶茶", "茶饮", "果汁", "饮品", "酸奶", "柠檬茶", "coffee", "tea", "juice")):
        return "饮品"
    if any(word in text for word in ("甜品", "蛋糕", "面包", "冰淇淋", "冷饮", "糖水", "豆花", "dessert", "cake", "ice_cream")):
        return "甜品"
    if any(
        word in text
        for word in (
            "拉面", "热干面", "刀削面", "牛肉面", "拌面", "炒面", "汤面", "面馆",
            "面食", "粉面", "米粉", "米线", "螺蛳粉", "酸辣粉", "花甲粉", "牛肉粉",
            "油泼面", "臊子面", "担担面", "重庆小面", "肠粉",
            "饺子", "水饺", "煎饺", "馄饨", "包子", "烧麦", "意面", "noodle", "ramen",
            "dumpling", "wonton",
        )
    ):
        return "面食"
    if any(
        word in text
        for word in (
            "小吃", "沙县", "早餐", "夜宵", "麻辣烫", "卤味", "卤肉", "熟食",
            "炸串", "生煎", "豆皮", "煎饼", "肉夹馍", "冒菜", "snack", "street_food",
        )
    ):
        return "小吃"
    if any(
        word in text
        for word in (
            "快餐", "汉堡", "炸鸡", "披萨", "便当", "盖饭", "黄焖鸡", "鸡排",
            "赛百味", "塔斯汀", "老乡鸡", "吉野家", "fast_food", "burger", "pizza", "chicken",
        )
    ):
        return "快餐"
    if any(
        word in text
        for word in (
            "中餐", "川菜", "湘菜", "湖北菜", "家常菜", "私房菜", "餐厅", "饭店",
            "酒楼", "菜馆", "食堂", "自助餐", "restaurant", "chinese",
        )
    ):
        return "中餐"
    return "其他"


def split_tags(*values: str) -> list[str]:
    result: list[str] = []
    for value in values:
        for token in re.split(r"[\s,，;；、/|]+", value):
            token = token.strip()
            if token and token not in result and len(token) <= 24:
                result.append(token)
    return result[:8]


def osm_record(raw: dict) -> dict | None:
    if bad_venue(raw, "osm"):
        return None
    return {
        "id": "o-" + raw["osm"].replace("/", "-"),
        "uid": "",
        "osm": raw["osm"],
        "name": display_name(raw["name"]),
        "area": area_for(display_name(raw["name"]), raw["lat"], raw["lon"]),
        "kind": category_for(
            raw["name"],
            " ".join(
                (
                    raw.get("cuisine", ""),
                    raw.get("amenity", ""),
                    raw.get("shop", ""),
                )
            ),
        ),
        "lat": raw["lat"],
        "lon": raw["lon"],
        "rating": None,
        "price": None,
        "address": raw.get("address", ""),
        "hours": raw.get("openingHours", ""),
        "phone": raw.get("phone", ""),
        "tags": split_tags(raw.get("cuisine", ""), raw.get("amenity", ""), raw.get("shop", "")),
        "image": "",
        "source": "osm",
    }


def baidu_record(raw: dict) -> dict | None:
    if bad_venue(raw, "baidu"):
        return None
    uid = raw.get("uid") or ""
    return {
        "id": "b-" + (uid or f"{raw['lat']:.5f}-{raw['lon']:.5f}"),
        "uid": uid,
        "osm": "",
        "name": display_name(raw["name"]),
        "area": area_for(display_name(raw["name"]), raw["lat"], raw["lon"]),
        "kind": category_for(
            raw["name"], " ".join((raw.get("tags", ""), raw.get("diTag", ""))), raw.get("stdTag", "")
        ),
        "lat": raw["lat"],
        "lon": raw["lon"],
        "rating": raw.get("rating"),
        "price": raw.get("price"),
        "address": raw.get("address", ""),
        "hours": raw.get("openingHours", ""),
        "phone": raw.get("phone", ""),
        "tags": split_tags(raw.get("tags", ""), raw.get("diTag", "")),
        "image": raw.get("image", ""),
        "source": "baidu",
    }


def similarity(left: str, right: str) -> float:
    if not left or not right:
        return 0.0
    if left == right:
        return 1.0
    if (left in right or right in left) and min(len(left), len(right)) >= 2:
        return 0.9
    return SequenceMatcher(None, left, right).ratio()


def merge_fields(target: dict, extra: dict) -> None:
    for field in ("address", "hours", "phone", "image"):
        if not target.get(field) and extra.get(field):
            target[field] = extra[field]
    if target.get("rating") is None and extra.get("rating") is not None:
        target["rating"] = extra["rating"]
    if target.get("price") is None and extra.get("price") is not None:
        target["price"] = extra["price"]
    for tag in extra.get("tags", []):
        if tag not in target["tags"] and len(target["tags"]) < 8:
            target["tags"].append(tag)
    if target["source"] != extra["source"] and extra["source"]:
        target["source"] = "baidu+osm"
    if not target.get("uid") and extra.get("uid"):
        target["uid"] = extra["uid"]
    if not target.get("osm") and extra.get("osm"):
        target["osm"] = extra["osm"]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--osm", type=Path, required=True)
    parser.add_argument("--baidu", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    osm_raw = json.loads(args.osm.read_text(encoding="utf-8"))["pois"]
    baidu_raw = json.loads(args.baidu.read_text(encoding="utf-8"))["pois"]

    osm_records = []
    for raw in osm_raw:
        if haversine(CENTER[0], CENTER[1], raw["lat"], raw["lon"]) > RADIUS_METERS:
            continue
        record = osm_record(raw)
        if record:
            osm_records.append(record)
    baidu_records = []
    for raw in baidu_raw:
        if haversine(CENTER[0], CENTER[1], raw["lat"], raw["lon"]) > RADIUS_METERS:
            continue
        record = baidu_record(raw)
        if record:
            baidu_records.append(record)

    for record in osm_records + baidu_records:
        record["_norm"] = normalize_name(record["name"])

    used_osm: set[int] = set()
    merged: list[dict] = []
    matched = 0
    for b_record in baidu_records:
        best_index = -1
        best_score = 0.0
        best_distance = float("inf")
        for index, o_record in enumerate(osm_records):
            if index in used_osm:
                continue
            distance = haversine(
                b_record["lat"], b_record["lon"], o_record["lat"], o_record["lon"]
            )
            if distance > MATCH_DISTANCE_METERS:
                continue
            score = similarity(b_record["_norm"], o_record["_norm"])
            if score < 0.62:
                continue
            if score > best_score or (score == best_score and distance < best_distance):
                best_index = index
                best_score = score
                best_distance = distance
        if best_index >= 0:
            used_osm.add(best_index)
            o_record = osm_records[best_index]
            record = dict(b_record)
            merge_fields(record, o_record)
            matched += 1
        else:
            record = dict(b_record)
        merged.append(record)

    for index, o_record in enumerate(osm_records):
        if index not in used_osm:
            merged.append(dict(o_record))

    # A second pass catches duplicate Baidu POIs (different uids) and duplicate
    # OSM node/way pairs that the name matcher could not pair across sources.
    deduped: list[dict] = []
    for record in sorted(
        merged,
        key=lambda item: (
            item["rating"] is None,
            item["price"] is None,
            len(item["name"]),
        ),
    ):
        duplicate = None
        for existing in deduped:
            if (
                normalize_name(existing["name"]) == normalize_name(record["name"])
                and haversine(
                    existing["lat"], existing["lon"], record["lat"], record["lon"]
                )
                <= DEDUPE_DISTANCE_METERS
            ):
                duplicate = existing
                break
        if duplicate is None:
            deduped.append(record)
        else:
            merge_fields(duplicate, record)

    for record in deduped:
        record.pop("_norm", None)
    deduped.sort(key=lambda item: (item["area"], item["kind"], item["name"]))
    document = {
        "source": "Baidu Map mobile search + OpenStreetMap",
        "sourceNote": "OSM data is ODbL; Baidu Map records are development-time reference data for the course demo.",
        "license": "OSM © OpenStreetMap contributors (ODbL-1.0)",
        "generatedAt": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "center": list(CENTER),
        "radiusMeters": RADIUS_METERS,
        "count": len(deduped),
        "pois": deduped,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(document, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )

    rated = sum(record["rating"] is not None for record in deduped)
    priced = sum(record["price"] is not None for record in deduped)
    hours = sum(bool(record["hours"]) for record in deduped)
    addresses = sum(bool(record["address"]) for record in deduped)
    from_source: dict[str, int] = {}
    for record in deduped:
        from_source[record["source"]] = from_source.get(record["source"], 0) + 1
    print(f"osm candidates: {len(osm_records)}")
    print(f"baidu candidates: {len(baidu_records)}")
    print(f"matched: {matched}")
    print(f"merged: {len(deduped)} -> {args.output}")
    print("sources:", ", ".join(f"{key}={value}" for key, value in sorted(from_source.items())))
    print(f"fields: rating={rated} price={priced} hours={hours} address={addresses}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
