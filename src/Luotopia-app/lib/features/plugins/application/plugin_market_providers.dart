import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/plugin_market_service.dart';

final pluginMarketServiceProvider = Provider<PluginMarketService>(
  (ref) => PluginMarketService(),
);
