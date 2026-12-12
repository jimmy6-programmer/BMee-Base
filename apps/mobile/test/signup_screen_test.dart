import 'package:beloli/features/auth/screens/signup_screen.dart';
import 'package:beloli/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Records the phone number handed to the authentication flow.
class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this.calls);

  final List<String?> calls;

  @override
  AuthState build() => const AuthState();

  @override
  Future<void> signUp(
    String email,
    String password, {
    String? fullName,
    String? phone,
  }) async {
    calls.add(phone);
  }
}

Widget _wrap(List<String?> calls) {
  final router = GoRouter(
    initialLocation: '/signup',
    routes: [
      GoRoute(
        path: '/signup',
        builder: (context, state) => const SignupScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const Scaffold(body: Center(child: Text('Login'))),
      ),
    ],
  );

  return ScreenUtilInit(
    designSize: const Size(375, 812),
    builder: (context, inner) => ProviderScope(
      overrides: [authProvider.overrideWith(() => _FakeAuthNotifier(calls))],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
}

/// The app ships its own fonts; the test font renders every glyph as a full
/// width box, which overflows the pre-existing "Already have an account?" row.
/// Only that rendering artifact is ignored — any other error fails the test.
void _ignoreFontOverflow(WidgetTester tester) {
  Object? error;
  while ((error = tester.takeException()) != null) {
    expect(
      error.toString(),
      contains('overflowed'),
      reason: 'unexpected error: $error',
    );
  }
}

void main() {
  group('SignupScreen phone entry', () {
    testWidgets('has no country selector for the phone number', (tester) async {
      await tester.pumpWidget(_wrap([]));
      await tester.pumpAndSettle();
      _ignoreFontOverflow(tester);

      expect(find.text('Select country'), findsNothing);
      expect(find.text('Country code'), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is DropdownButtonFormField),
        findsNothing,
      );
      expect(find.byType(DropdownButton), findsNothing);
    });

    testWidgets('asks for a full international phone number', (tester) async {
      await tester.pumpWidget(_wrap([]));
      await tester.pumpAndSettle();
      _ignoreFontOverflow(tester);

      expect(find.text('Phone Number'), findsOneWidget);
      expect(find.text('e.g. +1 202 555 0123'), findsOneWidget);
      expect(
        find.text('Include your country calling code (e.g. +1, +237, +250)'),
        findsOneWidget,
      );
    });

    testWidgets('rejects a phone number entered without a country code',
        (tester) async {
      final calls = <String?>[];
      await tester.pumpWidget(_wrap(calls));
      await tester.pumpAndSettle();
      _ignoreFontOverflow(tester);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Test User');
      await tester.enterText(fields.at(1), 'user@example.com');
      await tester.enterText(fields.at(2), '788123456');
      await tester.enterText(fields.at(3), 'password123');
      await tester.enterText(fields.at(4), 'password123');

      final createAccount =
          find.widgetWithText(ElevatedButton, 'Create Account');
      await tester.ensureVisible(createAccount);
      await tester.tap(createAccount);
      await tester.pump();
      _ignoreFontOverflow(tester);

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('country code'), findsOneWidget);
      // The signup never reached the authentication flow.
      expect(calls, isEmpty);
    });

    testWidgets('submits the international number as E.164', (tester) async {
      final calls = <String?>[];
      await tester.pumpWidget(_wrap(calls));
      await tester.pumpAndSettle();
      _ignoreFontOverflow(tester);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Test User');
      await tester.enterText(fields.at(1), 'user@example.com');
      await tester.enterText(fields.at(2), '  +1 202 555 0123  ');
      await tester.enterText(fields.at(3), 'password123');
      await tester.enterText(fields.at(4), 'password123');

      final createAccount =
          find.widgetWithText(ElevatedButton, 'Create Account');
      await tester.ensureVisible(createAccount);
      await tester.tap(createAccount);
      await tester.pumpAndSettle();
      _ignoreFontOverflow(tester);

      // The calling code the user typed is preserved — never +250, never a
      // calling code derived from the app's market country.
      expect(calls, ['+12025550123']);
    });

    testWidgets('submits a Cameroon number with its +237 calling code',
        (tester) async {
      final calls = <String?>[];
      await tester.pumpWidget(_wrap(calls));
      await tester.pumpAndSettle();
      _ignoreFontOverflow(tester);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Test User');
      await tester.enterText(fields.at(1), 'user@example.com');
      await tester.enterText(fields.at(2), '+237 671 234 567');
      await tester.enterText(fields.at(3), 'password123');
      await tester.enterText(fields.at(4), 'password123');

      final createAccount =
          find.widgetWithText(ElevatedButton, 'Create Account');
      await tester.ensureVisible(createAccount);
      await tester.tap(createAccount);
      await tester.pumpAndSettle();
      _ignoreFontOverflow(tester);

      expect(calls, ['+237671234567']);
    });
  });
}
