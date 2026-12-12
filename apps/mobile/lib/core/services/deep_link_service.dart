import 'package:flutter/material.dart';
import 'package:app_links/app_links.dart';
import 'package:go_router/go_router.dart';
import '../../main.dart' as main_app;
import 'dart:async';

class DeepLinkService {
  static final DeepLinkService _instance = DeepLinkService._internal();
  factory DeepLinkService() => _instance;
  DeepLinkService._internal();

  late final AppLinks _appLinks;
  StreamSubscription<Uri>? _sub;
  final StreamController<String?> _linkController =
      StreamController<String?>.broadcast();

  Stream<String?> get linkStream => _linkController.stream;

  GlobalKey<NavigatorState> get navigatorKey => main_app.navigatorKey;

  Future<void> init() async {
    _appLinks = AppLinks();

    try {
      // Handle initial link
      final initialLink = await _appLinks.getInitialLink();
      if (initialLink != null) {
        _handleDeepLink(initialLink.toString());
      }

      // Handle incoming links
      _sub = _appLinks.uriLinkStream.listen(
        (uri) {
          _handleDeepLink(uri.toString());
        },
        onError: (err) {
          debugPrint('Deep link error: $err');
        },
      );
    } catch (e) {
      debugPrint('Failed to initialize deep links: $e');
    }
  }

  void _handleDeepLink(String link) {
    debugPrint('[auth] stage=deep_link status=received');

    _linkController.add(link);

    // Handle Supabase auth deep links
    if (_isSupabaseAuthLink(link)) {
      debugPrint('[auth] stage=deep_link status=auth_link_detected');
      _handleSupabaseAuthLink(link);
    }
  }

  bool _isSupabaseAuthLink(String link) {
    final uri = Uri.parse(link);
    return uri.host == 'reset-password' ||
        link.contains('access_token') ||
        link.contains('refresh_token');
  }

  void _handleSupabaseAuthLink(String link) {
    debugPrint('[auth] stage=deep_link status=processing_auth_link');
    // Supabase handles the session automatically via deep link
    // Just navigate to reset password screen
    _navigateToResetPassword();
  }

  void _navigateToResetPassword() {
    try {
      main_app.navigatorKey.currentContext?.go('/reset-password');
      debugPrint('Navigated to reset password screen');
    } catch (e) {
      debugPrint('Error navigating to reset password: $e');
    }
  }

  void dispose() {
    _sub?.cancel();
    _linkController.close();
  }
}
