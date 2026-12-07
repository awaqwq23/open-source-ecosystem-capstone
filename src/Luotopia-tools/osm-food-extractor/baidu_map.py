#!/usr/bin/env python3
"""Read Baidu Map mobile web search pages and convert POIs to common records.

This is a development-time crawler for the course demo dataset. It uses the
same public mobile search page a browser visits, with a small delay between
requests, and does not bypass any login, CAPTCHA or verification challenge.
"""
from __future__ import annotations

import json
import math
import re
import time
from dataclasses import dataclass
from typing import Iterator

import requests

from geo import bd09mc_to_wgs84

MOBILE_UA = (
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
    "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 "
    "Mobile/15E148 Safari/604.1"
)
BASE_URL = "https://map.baidu.com"
SEARCH_PATH = "/mobile/webapp/search/search/qt=s&wd={query}"

CAMPUS_ZONES = {
    "文理学部": (30.5400, 114.3600, 1100.0),
    "工学部": (30.5455, 114.3605, 700.0),
    "信息学部": (30.5305, 114.3535, 700.0),
    "医学部": (30.5560, 114.3445, 900.0),
}

FOOD_WORDS = (
    "美食",
    "餐",
    "食堂",
    "小吃",
    "火锅",
    "烧烤",
    "面馆",
    "拉面",
    "热干面",
    "饭店",
    "酒楼",
    "咖啡",
    "奶茶",
    "茶饮",
    "甜品",
    "蛋糕",
    "面包",
    "冰淇淋",
    "冷饮",
    "果汁",
    "快餐",
    "汉堡",
    "炸鸡",
    "披萨",
    "饺子",
    "包子",
    "粥",
    "米粉",
    "米线",
    "麻辣烫",
    "卤",
    "熟食",
    "酒吧",
    "酒馆",
    "饮品",
    "酸奶",
    "零食",
    "食品",
)

NON_FOOD_WORDS = (
    "教育培训",
    "学校",
    "大学",
    "学院",
    "医院",
    "银行",
    "酒店",
    "宾馆",
    "超市",
    "便利店",
    "药店",
    "美容",
    "美发",
    "健身",
    "地产",
    "中介",
    "公司",
    "政府",
    "停车场",
    "公交",
    "地铁",
)


@dataclass
class SearchPage:
    pois: list[dict]
    page_info: dict
    list_info: dict
    result: dict


def extract_widget_json(html: str) -> dict:
    marker = "createWidget("
    index = html.find(marker)
    if index < 0:
        raise ValueError("createWidget not found (verification page?)")
    start = html.find("{", index + len(marker))
    depth = 0
    in_string = False
    escaped = False
    for cursor in range(start, len(html)):
        char = html[cursor]
        if in_string:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
            continue
        if char == '"':
            in_string = True
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return json.loads(html[start : cursor + 1])
    raise ValueError("unbalanced createWidget JSON")


def parse_page(html: str) -> SearchPage:
    data = extract_widget_json(html)
    return SearchPage(
        pois=list(data.get("content") or []),
        page_info=dict(data.get("pageInfo") or {}),
        list_info=dict(data.get("listInfo") or {}),
        result=dict(data.get("result") or {}),
    )


def new_session() -> requests.Session:
    session = requests.Session()
    session.headers.update(
        {
            "User-Agent": MOBILE_UA,
            "Accept-Language": "zh-CN,zh;q=0.9",
            "Referer": BASE_URL + "/",
        }
    )
    return session


def search_url(query: str) -> str:
    encoded = requests.utils.quote(query, safe="")
    return BASE_URL + SEARCH_PATH.format(query=encoded)


def fetch(session: requests.Session, url: str) -> str:
    response = session.get(url, timeout=25)
    response.raise_for_status()
    response.encoding = "utf-8"
    return response.text


def iter_query(
    session: requests.Session,
    query: str,
    *,
    max_pages: int = 10,
    delay: float = 0.7,
) -> Iterator[SearchPage]:
    page = parse_page(fetch(session, search_url(query)))
    seen: set[str] = set()
    for index in range(max_pages):
        new = 0
        for poi in page.pois:
            uid = str(poi.get("uid") or "")
            if uid and uid not in seen:
                seen.add(uid)
                new += 1
        if page.pois and new:
            yield page
        next_url = page.page_info.get("nextPageUrl") or ""
        if not next_url or page.page_info.get("isLast") or new == 0:
            break
        if index + 1 >= max_pages:
            break
        time.sleep(delay)
        page = parse_page(fetch(session, BASE_URL + next_url))
    time.sleep(delay)


def _float(value) -> float | None:
    if value is None or value == "":
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) and number > 0 else None


def _text(value) -> str:
    return str(value).strip() if value is not None else ""


def _strip_html(value: str) -> str:
    return re.sub(r"<[^>]+>", "", value).strip()


def thumbnail_for(poi: dict, detail: dict) -> str:
    """Return a real Baidu 120px thumbnail URL, or '' for default icons."""
    thumbnail = _text(poi.get("_listThumbnail"))
    source = detail.get("image")
    if isinstance(source, list):
        source = source[0] if source else ""
    source = _text(source)
    default = _text(detail.get("default_image"))
    if not thumbnail:
        return ""
    if default and source == default:
        return ""
    decoded = requests.utils.unquote(thumbnail)
    if (
        "map-mobile-resource.cdn.bcebos.com/icon" in decoded
        or "/icon/rec/search/default/" in decoded
        or "/icon/service/search/default/" in decoded
    ):
        return ""
    if thumbnail.startswith("//"):
        return "https:" + thumbnail
    if thumbnail.startswith("https://"):
        return thumbnail
    return ""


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
    best: tuple[float, str] | None = None
    for name, (center_lat, center_lon, radius) in CAMPUS_ZONES.items():
        distance = haversine(lat, lon, center_lat, center_lon)
        if distance <= radius and (best is None or distance < best[0]):
            best = (distance, name)
    return best[1] if best else "周边"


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


def category_for(name: str, tags: str) -> str:
    text = name + " " + tags
    if "火锅" in text:
        return "火锅"
    if "烧烤" in text or "烤串" in text:
        return "烧烤"
    if any(word in text for word in ("咖啡", "奶茶", "茶饮", "果汁", "饮品", "酸奶")):
        return "饮品"
    if any(word in text for word in ("甜品", "蛋糕", "面包", "冰淇淋", "冷饮", "糖水")):
        return "甜品"
    if any(word in text for word in ("快餐", "汉堡", "炸鸡", "披萨", "便当")):
        return "快餐"
    if any(word in text for word in ("面馆", "拉面", "热干面", "饺子", "包子", "馄饨", "粉", "米线")):
        return "面食"
    if any(word in text for word in ("小吃", "早餐", "夜宵", "麻辣烫", "卤", "熟食", "零食")):
        return "小吃"
    if "酒吧" in text or "酒馆" in text:
        return "酒吧"
    if any(word in text for word in ("中餐", "川菜", "湘菜", "湖北菜", "家常菜", "餐厅", "饭店", "酒楼", "食堂")):
        return "中餐"
    return "其他"


def is_food(name: str, di_tag: str, std_tag: str, detail_tag: str) -> bool:
    text = " ".join((name, di_tag, std_tag, detail_tag))
    if any(word in text for word in FOOD_WORDS):
        return True
    return False


def is_obviously_non_food(name: str, di_tag: str, std_tag: str) -> bool:
    text = " ".join((name, di_tag, std_tag))
    return any(word in text for word in NON_FOOD_WORDS) and not any(
        word in text for word in FOOD_WORDS
    )


def poi_to_record(poi: dict, query: str) -> dict | None:
    name = _strip_html(_text(poi.get("name")))
    if not name:
        return None
    if any(word in name for word in ("停车场", "停车位", "地下车库", "充电站")):
        return None
    detail = (poi.get("ext") or {}).get("detail_info") or {}
    di_tag = _text(poi.get("di_tag"))
    std_tag = _text(poi.get("std_tag"))
    detail_tag = _text(detail.get("tag"))
    if not is_food(name, di_tag, std_tag, detail_tag):
        return None
    if is_obviously_non_food(name, di_tag, std_tag):
        return None
    x, y = _float(poi.get("diPointX")), _float(poi.get("diPointY"))
    if x is None or y is None:
        return None
    lat, lon = bd09mc_to_wgs84(x / 100.0, y / 100.0)
    if not (30.49 <= lat <= 30.58 and 114.31 <= lon <= 114.41):
        return None
    rating = _float(detail.get("overall_rating"))
    price = _float(detail.get("price"))
    tags = _text(detail.get("tag")) or _text(poi.get("tag")) or di_tag
    return {
        "source": "baidu",
        "uid": _text(poi.get("uid")),
        "name": name,
        "lat": round(lat, 6),
        "lon": round(lon, 6),
        "area": area_for(name, lat, lon),
        "kind": category_for(name, " ".join((tags, di_tag, std_tag))),
        "address": _text(poi.get("addr")),
        "openingHours": _text(detail.get("shop_hours")),
        "phone": _text(detail.get("phone")) or _text(poi.get("tel")),
        "rating": round(rating, 1) if rating is not None else None,
        "price": round(price, 1) if price is not None else None,
        "tags": tags,
        "diTag": di_tag,
        "stdTag": std_tag,
        "brand": _text((poi.get("brand_id") or {}).get("name")),
        "image": thumbnail_for(poi, detail),
        "query": query,
    }
