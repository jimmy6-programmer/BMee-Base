import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Returns true when a user is currently authenticated.
bool isAuthenticated() =>
    Supabase.instance.client.auth.currentUser != null;

/// Encodes a target route so it can be passed as a `redirect` query param
/// and restored after the user authenticates.
String encodeRedirect(String route) {
  final raw = base64UrlEncode(utf8.encode(route));
  return raw;
}

/// Decodes a `redirect` query param back into a route path.
String? decodeRedirect(String? value) {
  if (value == null || value.isEmpty) return null;
  try {
    try {
      final normalized = value.replaceAll('-', '+').replaceAll('_', '/');
      final bytes = base64Decode(normalized);
      return utf8.decode(bytes);
    } catch (_) {
      return null;
    }
  } catch (_) {
    return null;
  }
}

/// Resolves the route to navigate to after a successful login/signup.
///
/// Honours a `redirect` query param (set by [requireAuth]) so the user
/// returns to the action they were attempting. Falls back to `/home`.
String postAuthRedirect(GoRouterState state) {
  final target = decodeRedirect(state.uri.queryParameters['redirect']);
  return target?.isNotEmpty == true ? target! : '/home';
}

/// Gate for account-specific actions (booking, checkout, profile, orders…).
///
/// Call this from a guest-initiated protected action. If the user is signed in
/// it returns `true` and the caller may proceed. If not, it shows a friendly
/// "Please sign in to continue." message and navigates to the Login screen,
/// carrying [targetRoute] so the app can return the user there after auth.
bool requireAuth(BuildContext context, String targetRoute) {
  if (isAuthenticated()) return true;

  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Please sign in to continue.'),
      backgroundColor: Color(0xFF3B82F6),
    ),
  );

  final redirect = encodeRedirect(targetRoute);
  context.go('/login?redirect=$redirect');
  return false;
}
