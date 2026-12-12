import 'dart:async';

import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/utils/auth_guard.dart';
import '../../../shared/providers/providers.dart';
import '../../../providers/auth_provider.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_isLoading) return;

    final email = _emailController.text.trim();
    if (_emailController.text.trim().isEmpty ||
        _passwordController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter email and password'),
          backgroundColor: Color(0xFF3B82F6),
        ),
      );
      return;
    }
    if (!email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid email address'),
          backgroundColor: Color(0xFF3B82F6),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      try {
        await ref
            .read(authProvider.notifier)
            .signIn(email, _passwordController.text);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(_loginErrorMessage(error)),
              backgroundColor: const Color(0xFF3B82F6),
            ),
          );
        }
        return;
      }

      if (!mounted) return;
      if (ref.read(authProvider).user == null) {
        debugPrint(
          '[auth] stage=sign_in status=failed category=missing_user_state',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'We could not confirm your sign-in. Please try again.',
            ),
            backgroundColor: Color(0xFF3B82F6),
          ),
        );
        return;
      }

      ref.invalidate(currentUserProfileProvider);
      debugPrint('[auth] stage=navigation status=started');
      try {
        context.go(postAuthRedirect(GoRouterState.of(context)));
        debugPrint('[auth] stage=navigation status=success');
      } catch (error) {
        debugPrint(
          '[auth] stage=navigation status=failed type=${error.runtimeType}',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'You are signed in, but we could not open the next screen. Please try again.',
              ),
              backgroundColor: Color(0xFF3B82F6),
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  String _loginErrorMessage(Object error) {
    if (error is AuthException) {
      final statusCode = error.statusCode;
      if (error.code == 'invalid_credentials' ||
          error.message.toLowerCase().contains('invalid login credentials')) {
        return 'Incorrect email or password';
      }
      if (statusCode == '429') {
        return 'Too many login attempts. Please wait and try again.';
      }
      if (statusCode != null && statusCode.startsWith('5')) {
        return 'The login service is temporarily unavailable. Please try again later.';
      }
      return 'We could not sign you in. Please try again or use Forgot Password.';
    }

    final type = error.runtimeType.toString();
    if (error is TimeoutException ||
        type.contains('SocketException') ||
        type.contains('ClientException')) {
      return 'No internet connection. Check your connection and try again.';
    }
    return 'We could not sign you in right now. Please try again.';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: 1.sw,
        height: 1.sh,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF3B82F6), Color(0xFFF8F9FA)],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: Column(
              children: [
                SizedBox(height: 60.h),

                // Premium Header
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 92.w,
                        height: 92.w,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          boxShadow: [
                            BoxShadow(
                              color: const Color(
                                0xFF3B82F6,
                              ).withValues(alpha: 0.45),
                              blurRadius: 35,
                              spreadRadius: 10,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.spa_rounded,
                          size: 50,
                          color: Color(0xFF3B82F6),
                        ),
                      ).animate().scale(
                        duration: 900.ms,
                        curve: Curves.easeOutBack,
                      ),

                      SizedBox(height: 28.h),

                      Text(
                        "Welcome Back",
                        style: AppFonts.playfairDisplay(
                          fontSize: 40.sp,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.05,
                        ),
                      ).animate().fadeIn(delay: 200.ms).slideY(begin: 0.25),

                      SizedBox(height: 8.h),

                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "We're glad you're here",
                            style: AppFonts.poppins(
                              fontSize: 17.sp,
                              color: Colors.white.withValues(alpha: 0.92),
                            ),
                          ),
                          SizedBox(width: 6.w),
                          Icon(
                            Icons.auto_awesome,
                            size: 18.sp,
                            color: Colors.white.withValues(alpha: 0.92),
                          ),
                        ],
                      ).animate().fadeIn(delay: 400.ms),
                    ],
                  ),
                ),

                SizedBox(height: 55.h),

                // Beautiful Form Card
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(
                    horizontal: 26.w,
                    vertical: 32.h,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(36.r),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.07),
                        blurRadius: 50,
                        offset: const Offset(0, 20),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildTextField(
                        controller: _emailController,
                        label: "Email Address",
                        icon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      SizedBox(height: 22.h),
                      _buildTextField(
                        controller: _passwordController,
                        label: "Password",
                        icon: Icons.lock_outline_rounded,
                        obscureText: _obscurePassword,
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off
                                : Icons.visibility,
                            color: const Color(0xFF3B82F6),
                          ),
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                        ),
                      ),

                      SizedBox(height: 10.h),

                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => context.go('/forgot-password'),
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          child: Text(
                            "Forgot Password?",
                            style: AppFonts.poppins(
                              color: const Color(0xFF3B82F6),
                              fontWeight: FontWeight.w600,
                              fontSize: 15.sp,
                            ),
                          ),
                        ),
                      ),

                      SizedBox(height: 20.h),

                      // Login Button
                      SizedBox(
                        width: double.infinity,
                        height: 58.h,
                        child: ElevatedButton(
                          onPressed: _isLoading ? null : _login,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(30.r),
                            ),
                          ),
                          child: Ink(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
                              ),
                              borderRadius: BorderRadius.circular(30.r),
                            ),
                            child: Center(
                              child: _isLoading
                                  ? const CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 3,
                                    )
                                  : Text(
                                      "Login",
                                      style: AppFonts.poppins(
                                        fontSize: 18.sp,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ).animate().fadeIn(delay: 300.ms).scale(delay: 400.ms),

                      SizedBox(height: 28.h),

                      // Don't have an account
                      Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              "Don't have an account? ",
                              style: AppFonts.poppins(
                                fontSize: 13.5.sp,
                                color: Colors.grey[700],
                              ),
                            ),
                            GestureDetector(
                              onTap: () {
                                final redirect = GoRouterState.of(
                                  context,
                                ).uri.queryParameters['redirect'];
                                final target =
                                    redirect != null && redirect.isNotEmpty
                                    ? '/signup?redirect=$redirect'
                                    : '/signup';
                                context.go(target);
                              },
                              child: Text(
                                "Create one",
                                style: AppFonts.poppins(
                                  fontSize: 13.5.sp,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF3B82F6),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: 50.h),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    bool obscureText = false,
    Widget? suffixIcon,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      style: AppFonts.poppins(fontSize: 16.sp, color: Colors.black87),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: AppFonts.poppins(
          color: Colors.grey[600],
          fontSize: 15.5.sp,
        ),
        prefixIcon: Icon(icon, color: const Color(0xFF3B82F6), size: 22),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFFF8F5F2),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24.r),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24.r),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24.r),
          borderSide: const BorderSide(color: Color(0xFF3B82F6), width: 2.2),
        ),
        contentPadding: EdgeInsets.symmetric(vertical: 18.h, horizontal: 22.w),
      ),
    );
  }
}
