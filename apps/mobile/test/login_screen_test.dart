import 'dart:async';
import 'dart:io';

import 'package:beloli/features/auth/screens/login_screen.dart';
import 'package:beloli/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier({this.failure, this.pendingSignIn});

  final Object? failure;
  final Completer<void>? pendingSignIn;
  int signInCalls = 0;

  @override
  AuthState build() => const AuthState();

  @override
  Future<void> signIn(String email, String password) async {
    signInCalls++;
    await pendingSignIn?.future;
    if (failure != null) throw failure!;
  }
}

Widget _wrap(_FakeAuthNotifier authNotifier) {
  final router = GoRouter(
    initialLocation: '/login',
    routes: [
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/home',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Home'))),
      ),
    ],
  );

  return ScreenUtilInit(
    designSize: const Size(375, 812),
    builder: (context, child) => ProviderScope(
      overrides: [authProvider.overrideWith(() => authNotifier)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
}

Future<void> _submitLogin(WidgetTester tester) async {
  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), 'person@example.com');
  await tester.enterText(fields.at(1), 'not-a-real-password');
  final button = find.byType(ElevatedButton);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
  _ignoreKnownFontOverflow(tester);
}

void _ignoreKnownFontOverflow(WidgetTester tester) {
  Object? error;
  while ((error = tester.takeException()) != null) {
    expect(
      error.toString(),
      contains('overflowed'),
      reason: 'unexpected error: $error',
    );
  }
}

void _setTestScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('invalid credentials show a safe, actionable message', (
    tester,
  ) async {
    _setTestScreen(tester);
    final authNotifier = _FakeAuthNotifier(
      failure: const AuthException(
        'Invalid login credentials',
        statusCode: '400',
        code: 'invalid_credentials',
      ),
    );
    await tester.pumpWidget(_wrap(authNotifier));
    await tester.pumpAndSettle();
    _ignoreKnownFontOverflow(tester);

    await _submitLogin(tester);

    expect(find.text('Incorrect email or password'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('not-a-real-password'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('Invalid login credentials'),
      ),
      findsNothing,
    );
    expect(authNotifier.signInCalls, 1);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNotNull,
    );
  });

  testWidgets('network errors do not expose backend exception details', (
    tester,
  ) async {
    _setTestScreen(tester);
    final authNotifier = _FakeAuthNotifier(
      failure: const SocketException('sensitive transport details'),
    );
    await tester.pumpWidget(_wrap(authNotifier));
    await tester.pumpAndSettle();
    _ignoreKnownFontOverflow(tester);

    await _submitLogin(tester);

    expect(
      find.text('No internet connection. Check your connection and try again.'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('sensitive transport details'),
      ),
      findsNothing,
    );
  });

  testWidgets('the login button prevents repeated submissions while loading', (
    tester,
  ) async {
    _setTestScreen(tester);
    final pendingSignIn = Completer<void>();
    final authNotifier = _FakeAuthNotifier(pendingSignIn: pendingSignIn);
    await tester.pumpWidget(_wrap(authNotifier));
    await tester.pumpAndSettle();
    _ignoreKnownFontOverflow(tester);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'person@example.com');
    await tester.enterText(fields.at(1), 'some-password');
    final button = find.byType(ElevatedButton);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    _ignoreKnownFontOverflow(tester);

    expect(authNotifier.signInCalls, 1);
    expect(tester.widget<ElevatedButton>(button).onPressed, isNull);

    pendingSignIn.complete();
    await tester.pumpAndSettle();
    _ignoreKnownFontOverflow(tester);
    expect(authNotifier.signInCalls, 1);
  });
}
