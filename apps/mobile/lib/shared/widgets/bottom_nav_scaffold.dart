import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'dart:ui'; // For BackdropFilter

class BottomNavScaffold extends StatefulWidget {
  final Widget child;

  const BottomNavScaffold({super.key, required this.child});

  @override
  State<BottomNavScaffold> createState() => _BottomNavScaffoldState();
}

class _BottomNavScaffoldState extends State<BottomNavScaffold> {
  int _selectedIndex = 0;

  final List<String> _routes = ['/home', '/services', '/products', '/bookings', '/profile'];

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    context.go(_routes[index]);
  }

  @override
  Widget build(BuildContext context) {
    final currentRoute = GoRouter.of(
      context,
    ).routeInformationProvider.value.uri.path;
    final routeIndex = _routes.indexOf(currentRoute);
    if (routeIndex != -1 && routeIndex != _selectedIndex) {
      _selectedIndex = routeIndex;
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      extendBody: true,
      body: widget.child,
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(bottom: 20.h, left: 16.w, right: 16.w),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32.r),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(
              height: 80.h, // Fixed height for perfect centering
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha:0.85),
                borderRadius: BorderRadius.circular(32.r),
                border: Border.all(
                  color: Colors.white.withValues(alpha:0.7),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha:0.12),
                    blurRadius: 30,
                    spreadRadius: 8,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                children: List.generate(5, (index) {
                  final isSelected = index == _selectedIndex;
                  final icons = [
                    Icons.home_rounded,
                    Icons.spa_rounded,
                    Icons.shopping_bag_rounded,
                    Icons.calendar_today_rounded,
                    Icons.person_rounded,
                  ];
                  final labels = ['Home', 'Services', 'Products', 'Bookings', 'Profile'];

                  return Expanded(
                    child: GestureDetector(
                      onTap: () => _onItemTapped(index),
                      child: Container(
                        color: Colors.transparent,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              icons[index],
                              size: 26,
                              color: isSelected
                                  ? const Color(0xFF3B82F6)
                                  : Colors.grey[600],
                            ),
                            SizedBox(height: 4.h),
                            Text(
                              labels[index],
                              style: AppFonts.poppins(
                                fontSize: 12.sp,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected
                                    ? const Color(0xFF3B82F6)
                                    : Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

