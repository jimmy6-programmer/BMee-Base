import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final List<Map<String, dynamic>> _faqs = [
    {
      'question': 'How do I book a service?',
      'answer':
          'Browse services, select a provider, choose date/time, add materials, and complete payment.',
      'isExpanded': false,
    },
    {
      'question': 'Can I cancel or reschedule my booking?',
      'answer':
          'You can cancel or reschedule up to 24 hours before your appointment through the app.',
      'isExpanded': false,
    },
    {
      'question': 'What payment methods do you accept?',
      'answer':
          'We accept MTN Mobile Money, credit/debit cards, and cash on delivery for your convenience.',
      'isExpanded': false,
    },
    {
      'question': 'How do I contact my service provider?',
      'answer':
          'You cannot contact the service provider directly through the app. If you need to reach your service provider, please contact our support team using the support number provided on the Support page, and we will connect you with the service provider.',
      'isExpanded': false,
    },
    {
      'question': 'What if I\'m not satisfied with the service?',
      'answer':
          'Contact support within 24 hours and we\'ll help resolve any issues.',
      'isExpanded': false,
    },
  ];
  static const _whatsappSupportNumber = '15793027960';

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      extendBodyBehindAppBar: true,
      body: SingleChildScrollView(
        child: Column(
          children: [
            _buildHeader(),
            SizedBox(height: 20.h),
            _buildContactOptions(context),
            SizedBox(height: 32.h),
            _buildFaqSection(),
            SizedBox(height: 100.h),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(40),
          bottomRight: Radius.circular(40),
        ),
      ),
      padding: EdgeInsets.only(
        top: 60.h,
        left: 20.w,
        right: 20.w,
        bottom: 28.h,
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                onTap: () => context.go('/profile'),
                child: Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: const Icon(Icons.arrow_back, color: Colors.white),
                ),
              ),
              Text(
                "Support Center",
                style: AppFonts.poppins(
                  fontSize: 24.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              SizedBox(width: 40.w),
            ],
          ),
          SizedBox(height: 12.h),
          Text(
            "We're here to help you 24/7",
            style: AppFonts.poppins(
              fontSize: 14.sp,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContactOptions(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Contact Us",
            style: AppFonts.poppins(
              fontSize: 18.sp,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E293B),
            ),
          ),
          SizedBox(height: 16.h),
          _buildContactTile(
            icon: Icons.support_agent,
            title: "Submit Support Ticket",
            subtitle: "Create a support request",
            color: const Color(0xFF3B82F6),
            onTap: () => _showSupportTicketDialog(context),
          ),
          _buildContactTile(
            icon: Icons.message,
            title: "WhatsApp Us",
            subtitle: "Chat with our support team",
            color: const Color(0xFF25D366),
            onTap: () => _showWhatsAppDialog(context),
          ),
          _buildContactTile(
            icon: Icons.email,
            title: "Email Support",
            subtitle: "support@bmee.com",
            color: Colors.green[600]!,
            onTap: () => _launchEmail(),
          ),
          _buildContactTile(
            icon: Icons.phone,
            title: "Phone Support",
            subtitle: "+1 (579) 302-7960",
            color: Colors.orange[600]!,
            onTap: () => _launchPhone(),
          ),
        ],
      ),
    );
  }

  Widget _buildContactTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: EdgeInsets.only(bottom: 12.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ListTile(
        leading: Container(
          padding: EdgeInsets.all(10.w),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12.r),
          ),
          child: Icon(icon, color: color, size: 24.w),
        ),
        title: Text(
          title,
          style: AppFonts.poppins(
            fontSize: 16.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1E293B),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: AppFonts.poppins(fontSize: 14.sp, color: Colors.grey[600]),
        ),
        trailing: Icon(
          Icons.arrow_forward_ios,
          size: 16.w,
          color: Colors.grey[400],
        ),
        onTap: onTap,
      ),
    );
  }

  Widget _buildFaqSection() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Frequently Asked Questions",
            style: AppFonts.poppins(
              fontSize: 18.sp,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E293B),
            ),
          ),
          SizedBox(height: 16.h),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16.r),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16.r),
              child: ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _faqs.length,
                itemBuilder: (context, index) {
                  final faq = _faqs[index];
                  final isExpanded = faq['isExpanded'] as bool;

                  return Column(
                    children: [
                      if (index > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: Colors.grey[100],
                        ),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _faqs[index]['isExpanded'] = !isExpanded;
                          });
                        },
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16.w,
                            vertical: 16.h,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 8.w,
                                height: 8.w,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF3B82F6),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              SizedBox(width: 12.w),
                              Expanded(
                                child: Text(
                                  faq['question'],
                                  style: AppFonts.poppins(
                                    fontSize: 16.sp,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF1E293B),
                                  ),
                                ),
                              ),
                              AnimatedRotation(
                                turns: isExpanded ? 0.5 : 0.0,
                                duration: const Duration(milliseconds: 200),
                                child: Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20.w,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      AnimatedCrossFade(
                        firstChild: const SizedBox.shrink(),
                        secondChild: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16.w,
                            vertical: 16.h,
                          ),
                          margin: EdgeInsets.only(
                            left: 36.w,
                            right: 16.w,
                            bottom: 16.h,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8F9FA),
                            borderRadius: BorderRadius.circular(8.r),
                          ),
                          child: Text(
                            faq['answer'],
                            style: AppFonts.poppins(
                              fontSize: 14.sp,
                              color: Colors.grey[700],
                              height: 1.6,
                            ),
                          ),
                        ),
                        crossFadeState: isExpanded
                            ? CrossFadeState.showSecond
                            : CrossFadeState.showFirst,
                        duration: const Duration(milliseconds: 200),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _launchWhatsApp(BuildContext screenContext) async {
    final whatsappUri = Uri.parse('whatsapp://send?phone=$_whatsappSupportNumber');
    debugPrint('WHATSAPP: URI = $whatsappUri');
    debugPrint('WHATSAPP: attempting launch');

    try {
      final canLaunch = await canLaunchUrl(whatsappUri);
      debugPrint('WHATSAPP: canLaunch = $canLaunch');

      if (!canLaunch) {
        if (screenContext.mounted) {
          ScaffoldMessenger.of(screenContext).showSnackBar(
            SnackBar(
              content: Text(
                'WhatsApp is not installed. You can contact us using the phone number instead.',
                style: AppFonts.poppins(),
              ),
              backgroundColor: Colors.orange,
              action: SnackBarAction(
                label: 'Open Browser',
                textColor: Colors.white,
                onPressed: () {
                  final browserUri = Uri.parse('https://wa.me/$_whatsappSupportNumber');
                  launchUrl(browserUri, mode: LaunchMode.externalApplication);
                },
              ),
            ),
          );
        }
        return;
      }

      final launched = await launchUrl(
        whatsappUri,
        mode: LaunchMode.externalApplication,
      );
      debugPrint('WHATSAPP: launch result = $launched');

      if (!launched && screenContext.mounted) {
        ScaffoldMessenger.of(screenContext).showSnackBar(
          SnackBar(
            content: Text(
              'Could not open WhatsApp. Please try again or contact support another way.',
              style: AppFonts.poppins(),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      debugPrint('WHATSAPP: launch exception = $e');
      if (screenContext.mounted) {
        ScaffoldMessenger.of(screenContext).showSnackBar(
          SnackBar(
            content: Text(
              'Could not open WhatsApp. Please try again or contact support another way.',
              style: AppFonts.poppins(),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showWhatsAppDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
        ),
        title: Text(
          "WhatsApp Support",
          style: AppFonts.poppins(
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1E293B),
          ),
        ),
        content: Text(
          "Our support team is available 24/7 on WhatsApp. Start a conversation now?",
          style: AppFonts.poppins(color: Colors.grey[600]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              "Cancel",
              style: AppFonts.poppins(color: Colors.grey[600]),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _launchWhatsApp(context);
            },
            child: Text(
              "Open WhatsApp",
              style: AppFonts.poppins(
                color: const Color(0xFF25D366),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _launchEmail() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
        ),
        title: Text(
          "Email Support",
          style: AppFonts.poppins(
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1E293B),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Send us an email at:",
              style: AppFonts.poppins(color: Colors.grey[600]),
            ),
            SizedBox(height: 8.h),
            Text(
              "support@beloli.com",
              style: AppFonts.poppins(
                fontSize: 16.sp,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF3B82F6),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              "Close",
              style: AppFonts.poppins(color: const Color(0xFF3B82F6)),
            ),
          ),
        ],
      ),
    );
  }

  void _launchPhone() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
        ),
        title: Text(
          "Phone Support",
          style: AppFonts.poppins(
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1E293B),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Call our support line:",
              style: AppFonts.poppins(color: Colors.grey[600]),
            ),
            SizedBox(height: 8.h),
            Text(
              "+1 (579) 302-7960",
              style: AppFonts.poppins(
                fontSize: 16.sp,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF3B82F6),
              ),
            ),
            SizedBox(height: 12.h),
            Text(
              "Available 24/7",
              style: AppFonts.poppins(
                fontSize: 12.sp,
                color: Colors.grey[500],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              "Close",
              style: AppFonts.poppins(color: const Color(0xFF3B82F6)),
            ),
          ),
        ],
      ),
    );
  }

  void _showSupportTicketDialog(BuildContext context) {
    final subjectController = TextEditingController();
    final messageController = TextEditingController();
    String? selectedCategory;
    bool isSubmitting = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24.r),
            ),
            backgroundColor: Colors.white,
            title: Text(
              "Submit Support Ticket",
              style: AppFonts.poppins(
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1E293B),
                fontSize: 20.sp,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Subject",
                    style: AppFonts.poppins(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                  SizedBox(height: 8.h),
                  TextField(
                    controller: subjectController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: "Brief description of your issue",
                      hintStyle: AppFonts.poppins(
                        fontSize: 14.sp,
                        color: Colors.grey[500],
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: BorderSide(color: Colors.grey[300]!),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: const BorderSide(color: Color(0xFF3B82F6)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: BorderSide(color: Colors.grey[300]!),
                      ),
                      contentPadding: EdgeInsets.all(12.w),
                      filled: true,
                      fillColor: Colors.white,
                    ),
                    maxLength: 100,
                  ),
                  SizedBox(height: 16.h),
                  Text(
                    "Category",
                    style: AppFonts.poppins(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12.r),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: CupertinoButton(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12.w,
                        vertical: 14.h,
                      ),
                      borderRadius: BorderRadius.circular(12.r),
                      color: Colors.white,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            selectedCategory ?? "Select a category",
                            style: AppFonts.poppins(
                              fontSize: 14.sp,
                              color: selectedCategory != null
                                  ? const Color(0xFF1E293B)
                                  : Colors.grey[500],
                            ),
                          ),
                          const Icon(
                            Icons.arrow_drop_down,
                            color: Color(0xFF3B82F6),
                          ),
                        ],
                      ),
                      onPressed: () {
                        showCupertinoModalPopup(
                          context: context,
                          builder: (context) => Container(
                            height: 260.h,
                            color: Colors.white,
                            child: Column(
                              children: [
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 16.w,
                                    vertical: 12.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8F9FA),
                                    border: Border(
                                      bottom: BorderSide(
                                        color: Colors.grey[200]!,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      CupertinoButton(
                                        padding: EdgeInsets.zero,
                                        child: Text(
                                          "Cancel",
                                          style: AppFonts.poppins(
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                        onPressed: () => Navigator.of(context).pop(),
                                      ),
                                      CupertinoButton(
                                        padding: EdgeInsets.zero,
                                        child: Text(
                                          "Done",
                                          style: AppFonts.poppins(
                                            color: const Color(0xFF3B82F6),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        onPressed: () {
                                          Navigator.of(context).pop();
                                          setState(() {});
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: CupertinoPicker(
                                    backgroundColor: Colors.white,
                                    scrollController: FixedExtentScrollController(),
                                    itemExtent: 36.h,
                                    onSelectedItemChanged: (index) {
                                      selectedCategory = _supportCategories[index];
                                    },
                                    children: _supportCategories
                                        .map((cat) => Text(
                                              cat,
                                              style: AppFonts.poppins(
                                                fontSize: 16.sp,
                                                color: const Color(0xFF1E293B),
                                              ),
                                            ))
                                        .toList(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  SizedBox(height: 16.h),
                  Text(
                    "Message",
                    style: AppFonts.poppins(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF1E293B),
                    ),
                  ),
                  SizedBox(height: 8.h),
                  TextField(
                    controller: messageController,
                    onChanged: (_) => setState(() {}),
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: "Please provide details about your issue...",
                      hintStyle: AppFonts.poppins(
                        fontSize: 14.sp,
                        color: Colors.grey[500],
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: BorderSide(color: Colors.grey[300]!),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: const BorderSide(color: Color(0xFF3B82F6)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: BorderSide(color: Colors.grey[300]!),
                      ),
                      contentPadding: EdgeInsets.all(12.w),
                      filled: true,
                      fillColor: Colors.white,
                    ),
                    maxLength: 1000,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.of(dialogContext).pop(),
                child: Text(
                  "Cancel",
                  style: AppFonts.poppins(color: Colors.grey[600]),
                ),
              ),
              ElevatedButton(
                onPressed: (isSubmitting ||
                        subjectController.text.trim().isEmpty ||
                        messageController.text.trim().isEmpty ||
                        selectedCategory == null)
                    ? null
                    : () async {
                        setState(() => isSubmitting = true);

                        final navigator = Navigator.of(dialogContext);
                        final scaffoldMessenger = ScaffoldMessenger.of(context);
                        bool submissionSuccess = false;

                        try {
                          final authUser =
                              Supabase.instance.client.auth.currentUser;
                          if (authUser == null) {
                            throw Exception('User not authenticated');
                          }

                          await Supabase.instance.client
                              .from('support_tickets')
                              .insert({
                            'user_id': authUser.id,
                            'subject': subjectController.text.trim(),
                            'category': selectedCategory,
                            'description': messageController.text.trim(),
                            'priority': 'medium',
                          });
                          submissionSuccess = true;
                        } catch (e) {
                          if (!mounted) return;
                          scaffoldMessenger.showSnackBar(
                            SnackBar(
                              content: Text('Failed to submit ticket: ${e.toString()}'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }

                        setState(() => isSubmitting = false);

                        if (!mounted) return;
                        if (submissionSuccess) {
                          navigator.pop();
                          scaffoldMessenger.showSnackBar(
                            const SnackBar(
                              content: Text('Support ticket submitted successfully!'),
                              backgroundColor: Color(0xFF3B82F6),
                            ),
                          );
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      (subjectController.text.trim().isNotEmpty &&
                              messageController.text.trim().isNotEmpty &&
                              selectedCategory != null)
                          ? const Color(0xFF3B82F6)
                          : Colors.grey[300],
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: 24.w,
                    vertical: 12.h,
                  ),
                ),
                child: isSubmitting
                    ? SizedBox(
                        width: 20.w,
                        height: 20.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : Text(
                        "Submit Ticket",
                        style: AppFonts.poppins(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 14.sp,
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  static const _supportCategories = [
    'Booking Issues',
    'Payment Problems',
    'Service Quality',
    'Provider Concern',
    'Technical Support',
    'Other',
  ];
}