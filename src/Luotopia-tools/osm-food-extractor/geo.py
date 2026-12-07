"""Coordinate conversions used by the food data pipeline.

Baidu Map exposes BD-09 (and BD-09 Mercator) coordinates, while the plugin and
OpenStreetMap use WGS-84. Keep the stored dataset and the plugin contract in
WGS-84; the app converts to GCJ-02 only when drawing AMap raster tiles.
"""
from __future__ import annotations

import math

A = 6378245.0
EE = 0.00669342162296594323
X_PI = math.pi * 3000.0 / 180.0
# Baidu's BD-09 Mercator is a banded projection, not plain Web Mercator.
MC_BANDS = (12890594.86, 8362377.87, 5591021.0, 3481989.83, 1678043.12, 0.0)
MC_TO_LL = (
    (1.410526172116255e-8, 8.98305509648872e-6, -1.9939833816331, 200.9824383106796, -187.2403703815547, 91.6087516669843, -23.38765649603339, 2.57121317296198, -0.03801003308653, 17337981.2),
    (-7.435856389565537e-9, 8.983055097726239e-6, -0.78625201886289, 96.32687599759846, -1.85204757529826, -59.36935905485877, 47.40033549296737, -16.50741931063887, 2.28786674699375, 10260144.86),
    (-3.030883460898826e-8, 8.98305509983578e-6, 0.30071316287616, 59.74293618442277, 7.357984074871, -25.38371002664745, 13.45380521110908, -3.29883767235584, 0.32710905363475, 6856817.37),
    (-1.981981304930552e-8, 8.983055099779535e-6, 0.03278182852591, 40.31678527705744, 0.65659298677277, -4.44255534477492, 0.85341911805263, 0.12923347998204, -0.04625736007561, 4482777.06),
    (3.09191371068437e-9, 8.983055096812155e-6, 0.00006995724062, 23.10934304144901, -0.00023663490511, -0.6321817810242, -0.00663494467273, 0.03430082397953, -0.00466043876332, 2555164.4),
    (2.890871144776878e-9, 8.983055095805407e-6, -3.068298e-8, 7.47137025468032, -3.53937994e-6, -0.02145144861037, -1.234426596e-5, 1.0322952773e-4, -3.23890364e-6, 826088.5),
)


def _out_of_china(lat: float, lon: float) -> bool:
    return not (72.004 <= lon <= 137.8347 and 0.8293 <= lat <= 55.8271)


def _transform_lat(x: float, y: float) -> float:
    value = (
        -100.0
        + 2.0 * x
        + 3.0 * y
        + 0.2 * y * y
        + 0.1 * x * y
        + 0.2 * math.sqrt(abs(x))
        + (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi))
        * 2.0
        / 3.0
        + (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi))
        * 2.0
        / 3.0
        + (160.0 * math.sin(y / 12.0 * math.pi) + 320 * math.sin(y * math.pi / 30.0))
        * 2.0
        / 3.0
    )
    return value


def _transform_lon(x: float, y: float) -> float:
    value = (
        300.0
        + x
        + 2.0 * y
        + 0.1 * x * x
        + 0.1 * x * y
        + 0.1 * math.sqrt(abs(x))
        + (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi))
        * 2.0
        / 3.0
        + (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi))
        * 2.0
        / 3.0
        + (150.0 * math.sin(x / 12.0 * math.pi) + 300.0 * math.sin(x / 30.0 * math.pi))
        * 2.0
        / 3.0
    )
    return value


def wgs84_to_gcj02(lat: float, lon: float) -> tuple[float, float]:
    if _out_of_china(lat, lon):
        return lat, lon
    delta_lat = _transform_lat(lon - 105.0, lat - 35.0)
    delta_lon = _transform_lon(lon - 105.0, lat - 35.0)
    rad_lat = lat / 180.0 * math.pi
    magic = math.sin(rad_lat)
    magic = 1 - EE * magic * magic
    sqrt_magic = math.sqrt(magic)
    delta_lat = (delta_lat * 180.0) / (
        (A * (1 - EE)) / (magic * sqrt_magic) * math.pi
    )
    delta_lon = (delta_lon * 180.0) / (
        A / sqrt_magic * math.cos(rad_lat) * math.pi
    )
    return lat + delta_lat, lon + delta_lon


def gcj02_to_wgs84(lat: float, lon: float) -> tuple[float, float]:
    if _out_of_china(lat, lon):
        return lat, lon
    delta_lat = _transform_lat(lon - 105.0, lat - 35.0)
    delta_lon = _transform_lon(lon - 105.0, lat - 35.0)
    rad_lat = lat / 180.0 * math.pi
    magic = math.sin(rad_lat)
    magic = 1 - EE * magic * magic
    sqrt_magic = math.sqrt(magic)
    delta_lat = (delta_lat * 180.0) / (
        (A * (1 - EE)) / (magic * sqrt_magic) * math.pi
    )
    delta_lon = (delta_lon * 180.0) / (
        A / sqrt_magic * math.cos(rad_lat) * math.pi
    )
    return lat - delta_lat, lon - delta_lon


def bd09mc_to_bd09ll(x: float, y: float) -> tuple[float, float]:
    coefficients = MC_TO_LL[-1]
    for index, band in enumerate(MC_BANDS):
        if abs(y) >= band:
            coefficients = MC_TO_LL[index]
            break
    lon = coefficients[0] + coefficients[1] * abs(x)
    value = abs(y) / coefficients[9]
    lat = (
        coefficients[2]
        + coefficients[3] * value
        + coefficients[4] * value**2
        + coefficients[5] * value**3
        + coefficients[6] * value**4
        + coefficients[7] * value**5
        + coefficients[8] * value**6
    )
    if x < 0:
        lon = -lon
    if y < 0:
        lat = -lat
    return lat, lon


def bd09ll_to_gcj02(lat: float, lon: float) -> tuple[float, float]:
    x = lon - 0.0065
    y = lat - 0.006
    z = math.sqrt(x * x + y * y) - 0.00002 * math.sin(y * X_PI)
    theta = math.atan2(y, x) - 0.000003 * math.cos(x * X_PI)
    return z * math.sin(theta), z * math.cos(theta)


def bd09mc_to_wgs84(x: float, y: float) -> tuple[float, float]:
    lat, lon = bd09mc_to_bd09ll(x, y)
    lat, lon = bd09ll_to_gcj02(lat, lon)
    return gcj02_to_wgs84(lat, lon)


if __name__ == "__main__":
    print(bd09mc_to_wgs84(1273123529, 355185621))
