import 'package:beloli/core/theme/app_fonts.dart';
// lib/features/onboarding/presentation/splash_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/onboarding_prefs.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    // Minimum 3 seconds display for premium feel, then route based on state.
    Future.delayed(const Duration(seconds: 3), () async {
      if (!mounted) return;

      // Onboarding only appears once, on first install.
      final seen = await OnboardingPrefs.hasSeenOnboarding();
      if (!seen) {
        context.go('/onboarding');
        return;
      }

      // Returning users always land on Home — never the Login screen.
      // Guests browse freely; auth is only required for account actions.
      context.go('/home');
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: 1.sw,
        height: 1.sh,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF3B82F6), Color(0xFF60A5FA), Color(0xFFF8F9FA)],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Subtle background shine
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha:0.28),
                      Colors.transparent,
                    ],
                    center: Alignment.topCenter,
                    radius: 1.3,
                  ),
                ),
              ),
            ),

            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                      width: 160.w,
                      height: 160.w,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF3B82F6).withValues(alpha:0.7),
                            blurRadius: 60,
                            spreadRadius: 15,
                          ),
                        ],
                      ),
                      child: Center(
                        child: Icon(
                          Icons.spa_rounded,
                          size: 90.w,
                          color: const Color(0xFF3B82F6),
                        ),
                      ),
                    )
                    .animate()
                    .scale(duration: 1000.ms, curve: Curves.easeOutBack)
                    .fadeIn(duration: 800.ms)
                    .shimmer(duration: 1600.ms, delay: 400.ms),

                SizedBox(height: 40.h),

                Text(
                      "BMe",
                      style: AppFonts.playfairDisplay(
                        fontSize: 76.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        letterSpacing: -2.0,
                        shadows: [
                          Shadow(
                            color: Colors.black.withValues(alpha:0.3),
                            offset: const Offset(0, 2),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                    )
                    .animate()
                    .fadeIn(delay: 300.ms, duration: 800.ms)
                    .slideY(begin: 0.3, curve: Curves.easeOutCubic),

                SizedBox(height: 12.h),

                Text(
                  "Beauty at your doorstep",
                  style: AppFonts.poppins(
                    fontSize: 20.sp,
                    color: Colors.white.withValues(alpha:0.95),
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w500,
                  ),
                ).animate().fadeIn(delay: 600.ms, duration: 900.ms),

                SizedBox(height: 40.h),

                // Loading spinner
                SizedBox(
                  width: 40.w,
                  height: 40.w,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Colors.white.withValues(alpha:0.8),
                    ),
                  ),
                ).animate().fadeIn(delay: 1000.ms, duration: 600.ms),
              ],
            ),

            Positioned(
              bottom: 80.h,
              child: Text(
                "Relax • Glow • Feel Beautiful",
                style: AppFonts.poppins(
                  fontSize: 16.sp,
                  color: Colors.white.withValues(alpha:0.85),
                  fontWeight: FontWeight.w500,
                ),
              ).animate().fadeIn(delay: 1000.ms),
            ),
          ],
        ),
      ),
    );
  }
}

