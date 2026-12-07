import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:luotopia/features/weather/data/campus_weather.dart';

void main() {
  test(
    'requests campus coordinates and decodes the supplied observation',
    () async {
      final block = await http.runWithClient(
        fetchCampusWeather,
        () => MockClient((request) async {
          expect(request.url.host, 'api.open-meteo.com');
          expect(request.url.queryParameters['latitude'], '30.54');
          expect(request.url.queryParameters['longitude'], '114.36');
          expect(request.headers.containsKey('Authorization'), false);
          return http.Response(
            jsonEncode({
              'current': {
                'time': 123,
                'temperature_2m': 3,
                'apparent_temperature': -2,
                'weather_code': 71,
              },
              'daily': {
                'temperature_2m_max': [5],
                'temperature_2m_min': [-1],
              },
            }),
            200,
          );
        }),
      );
      expect(block.cachedAt, 123);
      expect(block.data?['condition'], '雪');
      expect(block.data?['feels_like'], -2);
    },
  );
  test('upstream failure does not produce a fabricated temperature', () async {
    await expectLater(
      http.runWithClient(
        fetchCampusWeather,
        () => MockClient((_) async => http.Response('', 503)),
      ),
      throwsFormatException,
    );
  });
}
