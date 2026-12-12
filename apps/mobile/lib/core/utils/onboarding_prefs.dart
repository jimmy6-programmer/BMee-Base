import 'package:shared_preferences/shared_preferences.dart';

/// Persistence for first-install onboarding state.
///
/// Onboarding screens must appear exactly once — after the app is installed for
/// the first time. Once completed they never reappear unless app data is
/// cleared or the app is reinstalled (both reset SharedPreferences).
class OnboardingPrefs {
  static const String _hasSeenOnboardingKey = 'has_seen_onboarding';

  /// True only after the user has completed onboarding.
  static Future<bool> hasSeenOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_hasSeenOnboardingKey) ?? false;
  }

  /// Marks onboarding as completed (called when the user finishes/skips it).
  static Future<void> setOnboardingComplete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_hasSeenOnboardingKey, true);
  }
}
