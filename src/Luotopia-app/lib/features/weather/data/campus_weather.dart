import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:luotopia/features/unified_pull/data/pull_response.dart';

// Fixed Wuhan University coordinates. This request carries no account or device location.
Future<WeatherBlock> fetchCampusWeather() async {
  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': '30.54',
    'longitude': '114.36',
    'current': 'temperature_2m,apparent_temperature,weather_code',
    'daily': 'temperature_2m_max,temperature_2m_min',
    'timeformat': 'unixtime',
    'timezone': 'Asia/Shanghai',
    'forecast_days': '1',
  });
  final client = http.Client();
  try {
    final response = await client.get(uri).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw const FormatException('Weather unavailable');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final current = json['current'] as Map<String, dynamic>;
    final daily = json['daily'] as Map<String, dynamic>;
    final code = current['weather_code'] as int;
    final (condition, icon) = switch (code) {
      0 => ('晴', '100'),
      1 || 2 => ('多云', '101'),
      3 => ('阴', '104'),
      45 || 48 => ('雾', '501'),
      51 || 53 || 55 => ('毛毛雨', '309'),
      56 || 57 || 66 || 67 => ('冻雨', '313'),
      61 || 63 || 65 => ('雨', '305'),
      71 || 73 || 75 || 77 => ('雪', '400'),
      80 || 81 || 82 => ('阵雨', '300'),
      85 || 86 => ('阵雪', '407'),
      95 || 96 || 99 => ('雷雨', '302'),
      _ => ('天气状况未知', '999'),
    };
    return WeatherBlock(
      changed: true,
      cachedAt: current['time'] as int,
      data: {
        'temperature': current['temperature_2m'] as num,
        'feels_like': current['apparent_temperature'] as num,
        'temp_high': (daily['temperature_2m_max'] as List).first as num,
        'temp_low': (daily['temperature_2m_min'] as List).first as num,
        'condition': condition,
        'icon': icon,
        'source': 'Open-Meteo',
      },
    );
  } finally {
    client.close();
  }
}
