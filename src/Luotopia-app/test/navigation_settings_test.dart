import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luotopia/app/app_bootstrap.dart';
import 'package:luotopia/core/storage/shared_preferences_provider.dart';
import 'package:luotopia/features/pages/settings/data/settings_repository_impl.dart';
import 'package:luotopia/features/pages/settings/domain/models/navigation_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('navigation labels and default tab persist', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final defaults = (await AppBootstrapLoader.load(prefs)).navigationSettings;
    expect(defaults.showLabels, isFalse);
    expect(defaults.defaultTab, '/');
    await container
        .read(settingsRepositoryProvider)
        .saveNavigationSettings(
          const NavigationSettings.defaults().copyWith(
            showLabels: true,
            defaultTab: '/list',
          ),
        );
    final saved = (await AppBootstrapLoader.load(prefs)).navigationSettings;
    expect(saved.showLabels, isTrue);
    expect(saved.defaultTab, '/list');
    await prefs.setString(
      AppBootstrapStorageKeys.navigationSettings,
      '{broken',
    );
    final fallback = (await AppBootstrapLoader.load(prefs)).navigationSettings;
    expect(fallback.showLabels, isFalse);
    expect(fallback.defaultTab, '/');
  });
}
