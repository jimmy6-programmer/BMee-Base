import 'package:go_router/go_router.dart';

import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/signup_screen.dart';
import '../../features/auth/screens/forgot_password_screen.dart';
import '../../features/auth/screens/verify_code_screen.dart';
import '../../features/auth/screens/reset_password_screen.dart';
import '../../features/auth/screens/password_changed_screen.dart';
import '../../features/products/screens/products_screen.dart';
import '../../features/products/screens/product_detail_screen.dart';
import '../../features/products/screens/product_checkout_screen.dart';
import '../../features/products/screens/product_orders_screen.dart';
import '../../features/products/screens/cart_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/home/screens/notifications_screen.dart';
import '../../features/services/screens/services_screen.dart';
import '../../features/services/screens/service_detail_screen.dart';
import '../../features/services/screens/provider_selection_screen.dart';
import '../../features/booking/screens/booking_date_time_screen.dart';
import '../../features/booking/screens/booking_materials_screen.dart';
import '../../features/booking/screens/booking_summary_screen.dart';
import '../../features/booking/screens/booking_payment_screen.dart';
import '../../features/booking/screens/booking_mobile_money_screen.dart';
import '../../features/booking/screens/booking_card_payment_screen.dart';
import '../../features/booking/screens/booking_confirmation_screen.dart';
import '../../features/profile/screens/my_bookings_screen.dart';
import '../../features/products/screens/product_confirmation_screen.dart';
import '../../features/profile/screens/profile_screen.dart';
import '../../features/profile/screens/edit_profile_screen.dart';
import '../../features/profile/screens/support_screen.dart';
import '../../features/profile/screens/wishlist_screen.dart';
import '../../features/profile/screens/rating_screen.dart';
import '../../features/onboarding/presentation/splash_screen.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/debug/supabase_verification.dart';
import '../../features/admin/screens/admin_payments_screen.dart';
import '../../shared/widgets/bottom_nav_scaffold.dart';

final appRouter = GoRouter(
  initialLocation: '/splash',
  routes: [
    GoRoute(
      path: '/splash',
      builder: (context, state) => const SplashScreen(),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (context, state) => const OnboardingScreen(),
    ),
    GoRoute(
      path: '/login',
      builder: (context, state) => const LoginScreen(),
    ),
    GoRoute(
      path: '/signup',
      builder: (context, state) => const SignupScreen(),
    ),
    GoRoute(
      path: '/forgot-password',
      builder: (context, state) => const ForgotPasswordScreen(),
    ),
    GoRoute(
      path: '/verify-reset-code',
      builder: (context, state) {
        final email = state.uri.queryParameters['email'] ?? '';
        return VerifyCodeScreen(email: email);
      },
    ),
    GoRoute(
      path: '/reset-password',
      builder: (context, state) => const ResetPasswordScreen(),
    ),
    GoRoute(
      path: '/password-changed',
      builder: (context, state) => const PasswordChangedScreen(),
    ),

    // Bottom Navigation Shell
    ShellRoute(
      builder: (context, state, child) => BottomNavScaffold(child: child),
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, state) => const HomeScreen(),
        ),
        GoRoute(
          path: '/services',
          builder: (context, state) => const ServicesScreen(),
        ),
          GoRoute(
            path: '/products',
            builder: (context, state) => const ProductsScreen(),
          ),
          GoRoute(
            path: '/bookings',
            builder: (context, state) => const MyBookingsScreen(),
          ),
        GoRoute(
          path: '/profile',
          builder: (context, state) => const ProfileScreen(),
        ),
      ],
    ),

    // Service Flow
    GoRoute(
      path: '/service-detail',
      builder: (context, state) {
        final serviceId = state.uri.queryParameters['serviceId'] ?? '';
        return ServiceDetailScreen(serviceId: serviceId);
      },
    ),
    GoRoute(
      path: '/provider-selection',
      builder: (context, state) {
        final serviceId = state.uri.queryParameters['serviceId'] ?? '';
        return ProviderSelectionScreen(serviceId: serviceId);
      },
    ),

    // Booking Flow
    GoRoute(
      path: '/booking/materials',
      builder: (context, state) {
        final serviceId = state.uri.queryParameters['serviceId'] ?? '';
        final providerId = state.uri.queryParameters['providerId'] ?? '';
        return BookingMaterialsScreen(
          serviceId: serviceId,
          providerId: providerId,
        );
      },
    ),
    GoRoute(
      path: '/booking/date-time',
      builder: (context, state) => const BookingDateTimeScreen(),
    ),
    GoRoute(
      path: '/booking/summary',
      builder: (context, state) => const BookingSummaryScreen(),
    ),
    GoRoute(
      path: '/booking/payment',
      builder: (context, state) => const BookingPaymentScreen(),
    ),
    GoRoute(
      path: '/booking/payment/mobile-money',
      builder: (context, state) => const BookingMobileMoneyScreen(),
    ),
    GoRoute(
      path: '/booking/payment/card',
      builder: (context, state) => const BookingCardPaymentScreen(),
    ),
    GoRoute(
      path: '/booking/confirmation',
      builder: (context, state) {
        final bookingId = state.uri.queryParameters['bookingId'] ?? '';
        return BookingConfirmationScreen(bookingId: bookingId);
      },
    ),

    // Profile Flow
    GoRoute(
      path: '/edit-profile',
      builder: (context, state) => const EditProfileScreen(),
    ),
    GoRoute(
      path: '/rating',
      builder: (context, state) {
        final bookingId = state.uri.queryParameters['bookingId'] ?? '';
        return RatingScreen(bookingId: bookingId);
      },
    ),

    // Other screens
    GoRoute(
      path: '/support',
      builder: (context, state) => const SupportScreen(),
    ),
    GoRoute(
      path: '/notifications',
      builder: (context, state) => const NotificationsScreen(),
    ),
    // Wishlist screen
    GoRoute(
      path: '/wishlist',
      builder: (context, state) => const WishlistScreen(),
    ),
    GoRoute(
      path: '/product-detail',
      builder: (context, state) {
        final productId = state.uri.queryParameters['productId'] ?? '';
        return ProductDetailScreen(productId: productId);
      },
    ),
    GoRoute(
      path: '/product-checkout',
      builder: (context, state) {
        final productId = state.uri.queryParameters['productId'] ?? '';
        final mode = state.uri.queryParameters['mode'] ?? 'buy-now';
        return ProductCheckoutScreen(productId: productId, mode: mode);
      },
    ),
    GoRoute(
      path: '/product-orders',
      builder: (context, state) => const ProductOrdersScreen(),
    ),
    GoRoute(
      path: '/product-confirmation',
      builder: (context, state) {
        final orderId = state.uri.queryParameters['orderId'] ?? '';
        return ProductConfirmationScreen(orderId: orderId);
      },
    ),
    GoRoute(
      path: '/cart',
      builder: (context, state) => const CartScreen(),
    ),

    // Admin dashboard (payments, refunds, callback logs)
    GoRoute(
      path: '/admin/payments',
      builder: (context, state) => const AdminPaymentsScreen(),
    ),

    // Debug route for Supabase verification
    GoRoute(
      path: '/debug/supabase-verification',
      builder: (context, state) => const SupabaseVerificationWidget(),
    ),
  ],
);
