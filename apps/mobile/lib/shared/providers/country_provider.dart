import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show FutureProvider;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:beloli/core/constants/countries.dart';
import 'package:beloli/services/payment_service.dart';

final countryProvider = StateNotifierProvider<CountryNotifier, String>((ref) {
  return CountryNotifier();
});

final pawaPayDepositConfigurationProvider =
    FutureProvider<List<PawaPayCountryConfiguration>>((ref) {
      return PaymentService().getDepositConfiguration();
    });

class CountryNotifier extends StateNotifier<String> {
  CountryNotifier() : super(defaultCountryCode) {
    _initCountry();
  }

  Future<void> _initCountry() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('selected_country');

    if (saved != null && countryByCode(saved) != null) {
      state = saved;
      return;
    }

    // Auto-detect
    String detected = await _autoDetectCountry();
    state = detected;
    await prefs.setString('selected_country', detected);
  }

  Future<String> _autoDetectCountry() async => defaultCountryCode;

  Future<void> setCountry(String code) async {
    if (countryByCode(code) == null) return;
    state = code;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('selected_country', code);
  }

  String getDisplayName() {
    return countryByCode(state)?.name ?? state;
  }
}
