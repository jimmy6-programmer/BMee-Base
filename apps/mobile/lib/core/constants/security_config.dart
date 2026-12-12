// Security Configuration
//
// IMPORTANT: Never commit sensitive keys to version control

// App deep link scheme (must match your app's package name/bundle ID)
// This should match your Android package name and iOS URL scheme
const String appDeepLinkScheme = 'com.bme.beloli';

// Supabase redirect URL for password reset (mobile-only app)
const String supabaseRedirectUrl = '$appDeepLinkScheme://reset-password';

// Alternative redirect URLs for Supabase (use these in dashboard)
const List<String> supabaseRedirectUrls = [
  '$appDeepLinkScheme://reset-password', // Primary: Deep link for mobile
  'https://gyvrgmpwaebbbcmvvhix.supabase.co/auth/v1/callback', // Fallback: Supabase auth callback
];
