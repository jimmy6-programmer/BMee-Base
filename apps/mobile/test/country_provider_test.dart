import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:beloli/shared/providers/country_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default is RW when no saved value', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = CountryNotifier();
    // Allow async init to complete
    await Future.delayed(const Duration(milliseconds: 50));
    expect(notifier.state, 'RW');
  });

  test('saved RW preserved', () async {
    SharedPreferences.setMockInitialValues({'selected_country': 'RW'});
    final notifier = CountryNotifier();
    await Future.delayed(const Duration(milliseconds: 50));
    expect(notifier.state, 'RW');
  });

  test('saved CM preserved', () async {
    SharedPreferences.setMockInitialValues({'selected_country': 'CM'});
    final notifier = CountryNotifier();
    await Future.delayed(const Duration(milliseconds: 50));
    expect(notifier.state, 'CM');
  });

  test('invalid saved code falls back to RW', () async {
    SharedPreferences.setMockInitialValues({'selected_country': 'ZZ'});
    final notifier = CountryNotifier();
    await Future.delayed(const Duration(milliseconds: 50));
    expect(notifier.state, 'RW');
  });

  test('newly registered rollout country can be selected', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = CountryNotifier();
    await Future.delayed(const Duration(milliseconds: 50));
    await notifier.setCountry('KE');
    expect(notifier.state, 'KE');
  });
}
