import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';

import 'package:go_router/go_router.dart';

import '../../../core/utils/onboarding_prefs.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int currentPage = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (var data in onboardingData) {
        precacheImage(AssetImage(data['image']!), context);
      }
    });
  }

  final List<Map<String, String>> onboardingData = [
    {
      "image": "assets/images/1.jpg",
      "title": "Beauty Services\nAt Your Home",
      "description":
          "Professional massage, hair braiding, makeup, sauna & more — delivered to your doorstep.",
    },
    {
      "image": "assets/images/2.jpg",
      "title": "Expert Professionals",
      "description":
          "Handpicked, highly-rated beauty experts who come to you with premium tools & products.",
    },
    {
      "image": "assets/images/3.jpg",
      "title": "Book in Minutes",
      "description":
          "Choose your service, pick a pro, select time — and relax while we make you glow.",
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Full-screen PageView with images covering entire screen
          PageView.builder(
            controller: _pageController,
            onPageChanged: (value) {
              setState(() => currentPage = value);
            },
            itemCount: onboardingData.length,
            itemBuilder: (context, index) {
              final data = onboardingData[index];
              return SizedBox(
                height: 1.sh,
                width: 1.sw,
                child: Image.asset(
                  data["image"]!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),
              );
            },
          ),

          // Dark overlay for better text readability
          Container(color: Colors.black.withValues(alpha:0.35)),

          // Content Layer
          SafeArea(
            child: Column(
              children: [
                // Skip Button (Top Right)
                Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: EdgeInsets.only(top: 20.h, right: 20.w),
                    child: TextButton(
                      onPressed: () async {
                        await OnboardingPrefs.setOnboardingComplete();
                        if (context.mounted) context.go('/home');
                      },
                      child: Text(
                        "Skip",
                        style: AppFonts.poppins(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 16.sp,
                        ),
                      ),
                    ),
                  ),
                ),

                const Spacer(),

                // Title & Description
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 32.w),
                  child: Column(
                    children: [
                      Text(
                            onboardingData[currentPage]["title"]!,
                            textAlign: TextAlign.center,
                            style: AppFonts.playfairDisplay(
                              fontSize: 34.sp,
                              height: 1.1,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          )
                          .animate(target: 1)
                          .fadeIn(duration: 600.ms)
                          .slideY(begin: 0.2, duration: 600.ms),

                      SizedBox(height: 24.h),

                      Text(
                            onboardingData[currentPage]["description"]!,
                            textAlign: TextAlign.center,
                            style: AppFonts.poppins(
                              fontSize: 16.sp,
                              height: 1.5,
                              color: Colors.white.withValues(alpha:0.95),
                            ),
                          )
                          .animate(target: 1)
                          .fadeIn(delay: 200.ms, duration: 600.ms),
                    ],
                  ),
                ),

                const Spacer(),

                // Page Indicator + Buttons
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 40.w,
                    vertical: 40.h,
                  ),
                  child: Column(
                    children: [
                      // Smooth Page Indicator
                      SmoothPageIndicator(
                        controller: _pageController,
                        count: 3,
                        effect: ExpandingDotsEffect(
                          activeDotColor: const Color(0xFF3B82F6), // Blue
                          dotColor: Colors.white.withValues(alpha:0.5),
                          dotHeight: 10.h,
                          dotWidth: 10.w,
                          spacing: 8.w,
                        ),
                      ),
                      SizedBox(height: 40.h),

                      // Main CTA Button (Blue)
                      SizedBox(
                        width: double.infinity,
                        height: 58.h,
                        child: ElevatedButton(
                          onPressed: () {
                            if (currentPage < 2) {
                              _pageController.nextPage(
                                duration: const Duration(milliseconds: 400),
                                curve: Curves.easeInOut,
                              );
                            } else {
                              () async {
                                await OnboardingPrefs.setOnboardingComplete();
                                if (context.mounted) context.go('/home');
                              }();
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF3B82F6), // Blue
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(30.r),
                            ),
                            elevation: 0,
                          ),
                          child: Text(
                            currentPage == 2 ? "Get Started" : "Continue",
                            style: AppFonts.poppins(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ).animate().fadeIn(delay: 300.ms),

                      // Skip text for last page (optional)
                      if (currentPage == 2)
                        Padding(
                          padding: EdgeInsets.only(top: 20.h),
                          child: TextButton(
                            onPressed: () async {
                            await OnboardingPrefs.setOnboardingComplete();
                            if (context.mounted) context.go('/home');
                          },
                            child: Text(
                              "Skip for now",
                              style: AppFonts.poppins(
                                color: Colors.white.withValues(alpha:0.8),
                                fontSize: 15.sp,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

