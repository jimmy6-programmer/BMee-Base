import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:firebase_core/firebase_core.dart';
import 'core/router/app_router.dart';
import 'core/services/deep_link_service.dart';
import 'services/payment_service.dart';
import 'services/notification_service.dart';

import 'firebase_options.dart';

// Global navigator key for deep link navigation
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await dotenv.load(fileName: '.env');

  final supabaseUrl = dotenv.env['SUPABASE_URL'];
  final supabaseAnonKey = dotenv.env['SUPABASE_ANON_KEY'];

  if (supabaseUrl == null ||
      supabaseUrl.isEmpty ||
      supabaseAnonKey == null ||
      supabaseAnonKey.isEmpty) {
    throw Exception(
      'SUPABASE_URL and SUPABASE_ANON_KEY must be defined in .env file',
    );
  }

  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  
  unawaited(PaymentService().reconcileSavedPayments());

  // Launch the UI immediately. Notifications initialize independently.
  runApp(const MyApp());

  debugPrint('*** APP STARTUP COMPLETE - MyApp launched ***');

  // Initialize notifications without blocking the first screen.
  unawaited(NotificationService().initialize());

}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Initialize the correct foreground state at startup
    NotificationService().setForegroundState(true);
    // Initialize deep link service after the app is built
    WidgetsBinding.instance.addPostFrameCallback((_) {
      DeepLinkService().init().catchError((e) {
        debugPrint('Warning: Deep link service initialization failed: $e');
        // Continue app execution even if deep links fail
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isForeground = state == AppLifecycleState.resumed;
    NotificationService().setForegroundState(isForeground);
  }

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      splitScreenMode: true,
      useInheritedMediaQuery: true,
      builder: (context, child) {
        return ProviderScope(
          // ← Wrap everything with ProviderScope
          child: MaterialApp.router(
            title: 'BELOLI – Beauty services at home',
            debugShowCheckedModeBanner: false,
            routerConfig: appRouter,
            theme: ThemeData(
              primaryColor: const Color(0xFFE85D75),
              scaffoldBackgroundColor: const Color(0xFFF5EDE3),
              fontFamily: 'Poppins',
              appBarTheme: const AppBarTheme(
                backgroundColor: Colors.transparent,
                elevation: 0,
              ),
            ),
          ),
        );
      },
    );
  }
}
