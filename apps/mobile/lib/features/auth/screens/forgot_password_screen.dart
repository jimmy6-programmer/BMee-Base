import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import '../../../providers/auth_provider.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _emailController = TextEditingController();
  bool _isLoading = false;
  bool _emailSent = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _resetPassword() async {
    if (_emailController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your email')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final authNotifier = ref.read(authProvider.notifier);
      await authNotifier.sendPasswordResetOtp(_emailController.text.trim());

      setState(() {
        _isLoading = false;
        _emailSent = true;
      });
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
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
            colors: [
              Color(0xFF3B82F6),
              Color(0xFFF8F9FA),
            ],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: 40.h),

                // Safe Back Button
                IconButton(
                  onPressed: () => context.go('/login'),   // ← Fixed: Use go() instead of pop()
                  icon: const Icon(Icons.arrow_back_ios_rounded, color: Colors.white),
                ),

                SizedBox(height: 40.h),

                // Header
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 90.w,
                        height: 90.w,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF3B82F6).withValues(alpha:0.3),
                              blurRadius: 30,
                              spreadRadius: 8,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.lock_reset_rounded,
                          size: 48,
                          color: Color(0xFF3B82F6),
                        ),
                      ).animate().scale(duration: 800.ms, curve: Curves.easeOutBack),

                      SizedBox(height: 24.h),

                      Text(
                        _emailSent ? "Check Your Email" : "Reset Password",
                        style: AppFonts.playfairDisplay(
                          fontSize: 32.sp,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ).animate().fadeIn(delay: 200.ms),

                      SizedBox(height: 12.h),

                       Text(
                         _emailSent
                              ? "We've sent a verification code to your email"
                              : "Enter your email and we'll send you a verification code to reset your password",
                         textAlign: TextAlign.center,
                         style: AppFonts.poppins(
                           fontSize: 16.sp,
                           color: Colors.white.withValues(alpha:0.9),
                         ),
                       ).animate().fadeIn(delay: 300.ms),
                    ],
                  ),
                ),

                SizedBox(height: 60.h),

                // Form Card
                Container(
                  padding: EdgeInsets.all(28.w),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(32.r),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha:0.07),
                        blurRadius: 40,
                        offset: const Offset(0, 15),
                      ),
                    ],
                  ),
                  child: _emailSent ? _buildSuccessView() : _buildResetView(),
                ),

                SizedBox(height: 40.h),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResetView() {
    return Column(
      children: [
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          style: AppFonts.poppins(fontSize: 16.sp),
          decoration: InputDecoration(
            labelText: "Email Address",
            labelStyle: AppFonts.poppins(color: Colors.grey[600], fontSize: 15.sp),
            prefixIcon: const Icon(Icons.email_outlined, color: Color(0xFF3B82F6)),
            filled: true,
            fillColor: const Color(0xFFF8F5F2),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20.r),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20.r),
              borderSide: const BorderSide(color: Color(0xFF3B82F6), width: 2),
            ),
            contentPadding: EdgeInsets.symmetric(vertical: 18.h, horizontal: 20.w),
          ),
        ),
        SizedBox(height: 20.h),

        SizedBox(
          width: double.infinity,
          height: 58.h,
          child: ElevatedButton(
            onPressed: _isLoading ? null : _resetPassword,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF3B82F6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30.r)),
              elevation: 0,
            ),
                    child: _isLoading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : Text(
                            "Send Code",
                            style: AppFonts.poppins(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
          ),
        ).animate().fadeIn(delay: 300.ms).scale(delay: 400.ms),
      ],
    );
  }

  Widget _buildSuccessView() {
    return Column(
      children: [
        const Icon(
          Icons.email_outlined,
          size: 80,
          color: Color(0xFF3B82F6),
        ).animate().scale(duration: 600.ms),

        SizedBox(height: 32.h),

        Text(
          "Check Your Email",
          style: AppFonts.playfairDisplay(fontSize: 26.sp, fontWeight: FontWeight.w700),
        ),

        SizedBox(height: 12.h),

        Text(
          "We've sent a verification code to ${_emailController.text}",
          textAlign: TextAlign.center,
          style: AppFonts.poppins(fontSize: 15.sp, color: Colors.grey[700]),
        ),

        SizedBox(height: 40.h),

        SizedBox(
          width: double.infinity,
          height: 58.h,
          child: ElevatedButton(
            onPressed: () => context.push('/verify-reset-code?email=${Uri.encodeComponent(_emailController.text.trim())}'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF3B82F6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30.r)),
            ),
            child: Text(
              "Enter Code",
              style: AppFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w600, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}
