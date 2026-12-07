#!/usr/bin/env python3
"""Extract food POIs around Wuhan University from an OpenStreetMap PBF.

The output is a JSON document intended to feed the "今天吃什么" plugin. OSM data
is available under the Open Database License (ODbL); keep the attribution when
redistributing the extracted records.
"""
from __future__ import annotations

import argparse
import json
import math
from datetime import datetime, timezone
from pathlib import Path

import osmium

FOOD_AMENITIES = {
    "restaurant",
    "cafe",
    "fast_food",
    "food_court",
    "pub",
    "bar",
    "ice_cream",
    "biergarten",
}
FOOD_SHOPS = {
    "bakery",
    "confectionery",
    "pastry",
    "ice_cream",
    "coffee",
    "tea",
    "deli",
}
KEEP_TAGS = (
    "name",
    "name:zh",
    "name:en",
    "amenity",
    "shop",
    "cuisine",
    "addr:full",
    "addr:street",
    "addr:housenumber",
    "addr:district",
    "addr:city",
    "opening_hours",
    "phone",
    "contact:phone",
    "website",
    "contact:website",
    "level",
    "takeaway",
    "delivery",
    "outdoor_seating",
    "operator",
    "brand",
    "wikidata",
    "wikipedia",
)

# Campus centres in WGS-84, calibrated against OSM canteen nodes. Radii only
# apply when the POI name does not already carry a campus label.
CAMPUS_ZONES = {
    "文理学部": (30.5400, 114.3600, 1100.0),
    "工学部": (30.5455, 114.3605, 700.0),
    "信息学部": (30.5305, 114.3535, 700.0),
    "医学部": (30.5560, 114.3445, 900.0),
}


def parse_bbox(value: str) -> tuple[float, float, float, float]:
    parts = [float(part) for part in value.split(",")]
    if len(parts) != 4:
        raise argparse.ArgumentTypeError("bbox must be south,west,north,east")
    south, west, north, east = parts
    if not (-90 <= south < north <= 90 and -180 <= west < east <= 180):
        raise argparse.ArgumentTypeError("invalid bbox")
    return south, west, north, east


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


def category_for(tags: dict[str, str]) -> str:
    cuisine = (tags.get("cuisine") or "").lower()
    amenity = tags.get("amenity", "")
    shop = tags.get("shop", "")
    if amenity in {"pub", "bar"}:
        return "酒吧"
    if shop in {"bakery", "confectionery", "pastry", "ice_cream"}:
        return "甜品"
    if shop in {"coffee", "tea"} or amenity == "cafe":
        return "饮品"
    for token in ("hotpot", "hot_pot", "steamboat"):
        if token in cuisine:
            return "火锅"
    for token in ("barbecue", "bbq", "grill"):
        if token in cuisine:
            return "烧烤"
    for token in ("noodle", "ramen", "dumpling", "wonton", "mian"):
        if token in cuisine:
            return "面食"
    for token in ("tea", "coffee", "juice", "bubble_tea", "milk_tea"):
        if token in cuisine:
            return "饮品"
    for token in ("dessert", "cake", "ice_cream", "sweet"):
        if token in cuisine:
            return "甜品"
    for token in ("snack", "street_food", "breakfast"):
        if token in cuisine:
            return "小吃"
    if amenity == "fast_food":
        return "快餐"
    if amenity == "food_court":
        return "其他"
    if amenity == "restaurant":
        return "中餐" if not cuisine or "chinese" in cuisine else "其他"
    return "其他"


def display_name(tags: dict[str, str]) -> str:
    for key in ("name:zh", "name", "name:en", "brand"):
        value = (tags.get(key) or "").strip()
        if value:
            return value
    return ""


def address_for(tags: dict[str, str]) -> str:
    if tags.get("addr:full"):
        return tags["addr:full"]
    street = (tags.get("addr:street") or "").strip()
    number = (tags.get("addr:housenumber") or "").strip()
    district = (tags.get("addr:district") or "").strip()
    city = (tags.get("addr:city") or "").strip()
    parts = []
    if city:
        parts.append(city)
    if district:
        parts.append(district)
    if street:
        parts.append(street + number)
    return "".join(parts)


class FoodHandler(osmium.SimpleHandler):
    def __init__(self, bbox: tuple[float, float, float, float]):
        super().__init__()
        self.south, self.west, self.north, self.east = bbox
        self.records: list[dict] = []

    def inside(self, lat: float, lon: float) -> bool:
        return self.south <= lat <= self.north and self.west <= lon <= self.east

    def is_food(self, tags) -> bool:
        if tags.get("amenity") in FOOD_AMENITIES:
            return True
        if tags.get("shop") in FOOD_SHOPS:
            return True
        return False

    def is_closed(self, tags) -> bool:
        for tag in tags:
            if tag.k.startswith(("disused:", "abandoned:", "was:")):
                return True
        return tags.get("shop") == "vacant"

    def collect(self, kind: str, osm_id: int, lat: float, lon: float, tags) -> None:
        if not self.inside(lat, lon) or not self.is_food(tags) or self.is_closed(tags):
            return
        name = display_name(tags)
        if not name:
            return
        if any(word in name for word in ("停车场", "停车位", "地下车库", "充电站")):
            return
        kept = {key: tags[key] for key in KEEP_TAGS if key in tags}
        self.records.append(
            {
                "osm": f"{kind}/{osm_id}",
                "name": name,
                "nameEn": tags.get("name:en", ""),
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "area": area_for(name, lat, lon),
                "kind": category_for(dict(tags)),
                "address": address_for(dict(tags)),
                "openingHours": tags.get("opening_hours", ""),
                "phone": tags.get("phone") or tags.get("contact:phone", ""),
                "website": tags.get("website") or tags.get("contact:website", ""),
                "cuisine": tags.get("cuisine", ""),
                "amenity": tags.get("amenity", ""),
                "shop": tags.get("shop", ""),
                "tags": kept,
            }
        )

    def node(self, node) -> None:
        if node.location.valid():
            self.collect("node", node.id, node.location.lat, node.location.lon, node.tags)

    def way(self, way) -> None:
        if not self.is_food(way.tags) or self.is_closed(way.tags):
            return
        points = [
            (node.location.lat, node.location.lon)
            for node in way.nodes
            if node.location.valid()
        ]
        if not points:
            return
        lat = sum(point[0] for point in points) / len(points)
        lon = sum(point[1] for point in points) / len(points)
        self.collect("way", way.id, lat, lon, way.tags)


def deduplicate(records: list[dict]) -> list[dict]:
    """Drop node/way duplicates of the same venue within 80 metres."""
    result: list[dict] = []
    for record in sorted(records, key=lambda item: (item["name"], item["osm"].split("/")[0] != "node")):
        duplicate = False
        for existing in result:
            if existing["name"] != record["name"]:
                continue
            if (
                haversine(
                    existing["lat"], existing["lon"], record["lat"], record["lon"]
                )
                <= 80
            ):
                duplicate = True
                break
        if not duplicate:
            result.append(record)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pbf", type=Path, help="Hubei OSM extract (.osm.pbf)")
    parser.add_argument("output", type=Path, help="output JSON path")
    parser.add_argument(
        "--bbox",
        type=parse_bbox,
        default=parse_bbox("30.49,114.31,30.58,114.41"),
        help="south,west,north,east (default: around WHU)",
    )
    args = parser.parse_args()

    handler = FoodHandler(args.bbox)
    handler.apply_file(str(args.pbf), locations=True)
    records = deduplicate(handler.records)
    records.sort(key=lambda item: (item["area"], item["kind"], item["name"]))
    document = {
        "source": "OpenStreetMap contributors",
        "license": "ODbL-1.0",
        "licenseUrl": "https://opendatacommons.org/licenses/odbl/1-0/",
        "generatedAt": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "bbox": list(args.bbox),
        "count": len(records),
        "pois": records,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(document, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )
    by_kind: dict[str, int] = {}
    by_area: dict[str, int] = {}
    for record in records:
        by_kind[record["kind"]] = by_kind.get(record["kind"], 0) + 1
        by_area[record["area"]] = by_area.get(record["area"], 0) + 1
    print(f"extracted {len(records)} food POIs -> {args.output}")
    print("kinds:", ", ".join(f"{key}={value}" for key, value in sorted(by_kind.items())))
    print("areas:", ", ".join(f"{key}={value}" for key, value in sorted(by_area.items())))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
