import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/utils/phone_number_utils.dart';
import '../services/notification_service.dart';

class AuthState {
  final User? user;
  final bool isLoading;

  const AuthState({this.user, this.isLoading = false});

  AuthState copyWith({User? user, bool? isLoading}) {
    return AuthState(
      user: user ?? this.user,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class AuthNotifier extends Notifier<AuthState> {
  String? pendingFullName;
  String? pendingPhone;
  StreamSubscription? _authSubscription;
  bool _signInInProgress = false;

  @override
  AuthState build() {
    final auth = Supabase.instance.client.auth;
    final session = auth.currentSession;
    debugPrint(
      '[auth] stage=session_restore status=${session == null ? 'absent' : 'present'}',
    );

    _authSubscription?.cancel();
    _authSubscription = auth.onAuthStateChange.listen((data) {
      final AuthChangeEvent event = data.event;
      final Session? session = data.session;
      debugPrint(
        '[auth] stage=auth_listener event=${event.name} session=${session == null ? 'absent' : 'present'}',
      );

      if (event == AuthChangeEvent.signedIn && session != null) {
        if (!_signInInProgress) {
          state = AuthState(user: session.user);
        }

        final fullName = pendingFullName;
        final phone = pendingPhone;
        pendingFullName = null;
        pendingPhone = null;
        if (fullName != null || phone != null) {
          unawaited(_saveSignupProfile(session, fullName, phone));
        }
      } else if (event == AuthChangeEvent.signedOut) {
        state = AuthState();
      } else if (event == AuthChangeEvent.passwordRecovery && session != null) {
        state = AuthState(user: session.user, isLoading: false);
      }
    });

    ref.onDispose(() {
      _authSubscription?.cancel();
      _authSubscription = null;
    });

    return AuthState(user: session?.user);
  }

  Future<void> _saveSignupProfile(
    Session session,
    String? fullName,
    String? phone,
  ) async {
    final email = session.user.email;
    if (email == null || email.isEmpty) {
      debugPrint(
        '[auth] stage=signup_profile status=failed category=missing_email',
      );
      return;
    }

    try {
      // The phone was normalized to E.164 at signup. Preserve its explicit
      // calling code rather than applying the app's market country.
      final formattedPhone = phone != null
          ? PhoneNumberUtils.formatToE164(phone) ?? phone
          : null;
      await Supabase.instance.client.from('users').upsert({
        'id': session.user.id,
        'email': email,
        'full_name': fullName,
        'phone': formattedPhone,
        'role': 'customer',
      }, onConflict: 'id');
      debugPrint('[auth] stage=signup_profile status=success');
    } catch (error) {
      _logAuthFailure('signup_profile', error);
    }
  }

  void _logAuthFailure(String stage, Object error) {
    final category = switch (error) {
      AuthException() => 'supabase_auth',
      PostgrestException() => 'supabase_database',
      TimeoutException() => 'network',
      _ when error.runtimeType.toString().contains('SocketException') =>
        'network',
      _ => 'unexpected',
    };
    final code = switch (error) {
      AuthException(:final code, :final statusCode) =>
        code ?? statusCode ?? 'unknown',
      PostgrestException(:final code) => code ?? 'unknown',
      _ => error.runtimeType.toString(),
    };
    debugPrint(
      '[auth] stage=$stage status=failed category=$category code=$code',
    );
  }

  Future<void> signIn(String email, String password) async {
    if (_signInInProgress) {
      debugPrint('[auth] stage=sign_in status=ignored reason=in_progress');
      return;
    }

    _signInInProgress = true;
    state = state.copyWith(isLoading: true);
    debugPrint('[auth] stage=sign_in status=started');
    try {
      final response = await Supabase.instance.client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      if (response.user == null || response.session == null) {
        throw StateError('Sign-in returned no active session');
      }

      state = AuthState(user: response.user);
      debugPrint(
        '[auth] stage=sign_in status=success session=${Supabase.instance.client.auth.currentSession == null ? 'absent' : 'present'}',
      );
    } catch (error) {
      _logAuthFailure('sign_in', error);
      state = AuthState(user: Supabase.instance.client.auth.currentUser);
      rethrow;
    } finally {
      _signInInProgress = false;
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> signUp(
    String email,
    String password, {
    String? fullName,
    String? phone,
  }) async {
    state = AuthState(isLoading: true);
    try {
      pendingFullName = fullName;
      pendingPhone = phone;
      final response = await Supabase.instance.client.auth.signUp(
        email: email,
        password: password,
      );

      if (response.session != null && response.user != null) {
        state = AuthState(user: response.user);
      } else if (response.user != null) {
        pendingFullName = null;
        pendingPhone = null;
      } else {
        pendingFullName = null;
        pendingPhone = null;
        throw Exception('Signup failed');
      }
    } catch (e) {
      pendingFullName = null;
      pendingPhone = null;
      state = state.copyWith(isLoading: false);
      rethrow;
    }
    state = state.copyWith(isLoading: false);
  }

  Future<void> signOut() async {
    debugPrint('[auth] stage=sign_out status=started');
    try {
      // Revoke device token before signing out
      await NotificationService().revokeDevice();
      await Supabase.instance.client.auth.signOut();
      state = const AuthState();
      debugPrint('[auth] stage=sign_out status=success');
    } catch (error) {
      _logAuthFailure('sign_out', error);
      rethrow;
    }
  }

  Future<void> sendPasswordResetOtp(String email) async {
    if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(email)) {
      throw Exception('Please enter a valid email address');
    }

    await Supabase.instance.client.auth.resetPasswordForEmail(email);
  }

  Future<void> verifyPasswordResetOtp(String email, String code) async {
    final trimmed = code.trim();
    if (trimmed.length < 6) {
      throw Exception('Please enter the complete verification code');
    }

    await Supabase.instance.client.auth.verifyOTP(
      email: email,
      token: trimmed,
      type: OtpType.recovery,
    );
  }

  Future<void> resetPassword(String newPassword) async {
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: newPassword),
      );
    } catch (e) {
      throw Exception('Failed to reset password: ${e.toString()}');
    }
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  () => AuthNotifier(),
);
