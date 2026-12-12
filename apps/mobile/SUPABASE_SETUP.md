// Supabase Configuration Guide for Mobile-Only Password Reset
//
// Follow these steps to configure Supabase for password reset that works entirely within your mobile app:

1. SUPABASE DASHBOARD CONFIGURATION:
   - Go to: https://supabase.com/dashboard/project/YOUR_PROJECT_ID/auth/settings
   - Under "Site URL": Enter your production domain (e.g., https://yourdomain.com)
   - Under "Redirect URLs": Add the following URLs:
      * com.bme.beloli://reset-password (for deep links)
     * https://yourdomain.com/reset-password (fallback for web testing)

2. EMAIL TEMPLATES:
   - Go to Authentication → Email Templates
   - Customize the "Reset Password" template
   - The reset link should point to your deep link URL
   - Example: Click here to reset your password: {{ .ConfirmationURL }}

3. AUTH SETTINGS:
   - Ensure "Enable email confirmations" is ON
   - Set appropriate token expiry times
   - Configure SMTP settings for email delivery

4. TESTING:
   - Use the Supabase Auth debug tools
   - Test email delivery
   - Verify deep link handling

// IMPORTANT: The deep link scheme 'com.bme.beloli' must match:
// - Android: android:scheme in AndroidManifest.xml
// - iOS: CFBundleURLSchemes in Info.plist
// - Flutter: appDeepLinkScheme in security_config.dart