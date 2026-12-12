import 'package:beloli/core/theme/app_fonts.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/phone_number_utils.dart';
import '../../../shared/providers/providers.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  XFile? _avatarFile;
  String? _avatarUrl;
  bool _isSaving = false;

  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _cityController = TextEditingController();
  final _notesController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;

    final record = await Supabase.instance.client
        .from('users')
        .select()
        .eq('id', user.id)
        .maybeSingle();

    if (!mounted) return;

    if (record == null) {
      setState(() {
        _firstNameController.text = '';
        _lastNameController.text = '';
        _phoneController.text = '';
        _addressController.text = '';
        _cityController.text = '';
        _notesController.text = '';
        _avatarUrl = '';
      });
      return;
    }

    final fullName = (record['full_name'] ?? '').toString().trim();
    final parts = fullName.split(' ');
    final rawPhone = (record['phone'] ?? '').toString().trim();
    final selectedCountry = ref.read(countryProvider);
    final phone = rawPhone.isEmpty
        ? ''
        : PhoneNumberUtils.formatToE164(rawPhone, countryCode: selectedCountry) ?? rawPhone;

    setState(() {
      _firstNameController.text = parts.isNotEmpty ? parts.first : '';
      _lastNameController.text = parts.length > 1 ? parts.sublist(1).join(' ') : '';
      _phoneController.text = phone;
      _addressController.text = (record['delivery_address'] ?? '').toString();
      _cityController.text = (record['city'] ?? '').toString();
      _notesController.text = (record['address_notes'] ?? '').toString();
      _avatarUrl = (record['avatar_url'] ?? '').toString();
    });
  }

  Future<void> _pickImage(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 80,
    );
    if (picked == null) return;
    setState(() => _avatarFile = picked);
  }

  Future<String?> _uploadAvatar() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return _avatarUrl;
    final file = _avatarFile;
    if (file == null) return _avatarUrl;

    final ext = file.path.split('.').last.toLowerCase();
    final fileName = '${user.id}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final path = 'avatars/$fileName';

    await Supabase.instance.client.storage
        .from('avatars')
        .upload(path, File(file.path));

    final publicUrl = Supabase.instance.client.storage
        .from('avatars')
        .getPublicUrl(path);

    return publicUrl;
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) throw Exception('No authenticated user');

      final avatarUrl = await _uploadAvatar();

      final rawPhone = _phoneController.text.trim();
      final selectedCountry = ref.read(countryProvider);
      final formattedPhone = rawPhone.isEmpty
          ? null
          : PhoneNumberUtils.formatToE164(rawPhone, countryCode: selectedCountry) ?? rawPhone;
      debugPrint('EDIT_PROFILE: rawPhone=$rawPhone formattedPhone=${PhoneNumberUtils.mask(formattedPhone)} country=$selectedCountry');

      final phone = formattedPhone;
      final address = _addressController.text.trim();
      final city = _cityController.text.trim();
      final notes = _notesController.text.trim();

      final profilePayload = {
        'id': user.id,
        'email': user.email,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
        if (address.isNotEmpty) 'delivery_address': address,
        if (city.isNotEmpty) 'city': city,
        if (notes.isNotEmpty) 'address_notes': notes,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

      debugPrint('PROFILE_SAVE_PAYLOAD: $profilePayload');
      debugPrint('PROFILE_USER_ID: ${user.id}');

      await Supabase.instance.client
          .from('users')
          .upsert(profilePayload);

      // Refresh cached user/profile providers.
      try { ref.invalidate(currentUserProfileProvider); } catch (_) {}
      try { ref.invalidate(userProvider); } catch (_) {}

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile updated'),
          backgroundColor: Color(0xFF10B981),
        ),
      );

      context.pop();
    } catch (e) {
      debugPrint('PROFILE_SAVE_ERROR: ${e.toString()}');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save: ${e.toString()}'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final header = _buildHeader();
    final previewImage = _avatarFile != null || _avatarUrl != null
        ? ClipOval(
            child: _avatarFile != null
                ? Image.file(
                    File(_avatarFile!.path),
                    width: 100.w,
                    height: 100.w,
                    fit: BoxFit.cover,
                  )
                : _avatarUrl != null && _avatarUrl!.isNotEmpty
                    ? Image.network(
                        _avatarUrl!,
                        width: 100.w,
                        height: 100.w,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _buildPlaceholderAvatar(),
                      )
                    : _buildPlaceholderAvatar(),
          )
        : null;

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      extendBodyBehindAppBar: true,
      body: Column(
        children: [
          header,
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 20.h),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: 24.h),
                    if (previewImage != null)
                      Center(child: SizedBox(width: 100.w, height: 100.w, child: previewImage)),
                    SizedBox(height: 24.h),
                    _buildSectionTitle('Personal Information'),
                    SizedBox(height: 12.h),
                    _buildNameFields(),
                    SizedBox(height: 20.h),
                    _buildSectionTitle('Contact'),
                    SizedBox(height: 12.h),
                    _buildPhoneField(),
                    SizedBox(height: 20.h),
                    _buildSectionTitle('Delivery Address'),
                    SizedBox(height: 12.h),
                    _buildAddressFields(),
                    SizedBox(height: 32.h),
                    SizedBox(
                      width: double.infinity,
                      height: 58.h,
                      child: ElevatedButton(
                        onPressed: _isSaving ? null : _saveProfile,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF3B82F6),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(30.r),
                          ),
                        ),
                        child: _isSaving
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                'Save Profile',
                                style: AppFonts.poppins(
                                  fontSize: 18.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                      ),
                    ),
                    SizedBox(height: 24.h),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildHeader() {
    return AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_rounded),
        onPressed: () => context.pop(),
      ),
      title: Text(
        'Edit Profile',
        style: AppFonts.poppins(fontWeight: FontWeight.w700),
      ),
      actions: [
        IconButton(
          onPressed: _isSaving ? null : () => _pickImage(ImageSource.gallery),
          icon: const Icon(Icons.photo_library),
          tooltip: 'Pick from gallery',
        ),
        IconButton(
          onPressed: _isSaving ? null : () => _pickImage(ImageSource.camera),
          icon: const Icon(Icons.camera_alt),
          tooltip: 'Take photo',
        ),
      ],
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: AppFonts.poppins(
        fontSize: 16.sp,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF1E293B),
      ),
    );
  }

  Widget _buildNameFields() {
    return Row(
      children: [
        Expanded(child: _buildTextFormField(label: 'First Name', controller: _firstNameController)),
        SizedBox(width: 12.w),
        Expanded(child: _buildTextFormField(label: 'Last Name', controller: _lastNameController)),
      ],
    );
  }

  Widget _buildPhoneField() {
    return _buildTextFormField(
      label: 'Phone Number',
      controller: _phoneController,
      keyboardType: TextInputType.phone,
      required: true,
    );
  }

  Widget _buildAddressFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTextFormField(
          label: 'Delivery Address',
          controller: _addressController,
          required: true,
          maxLines: 2,
        ),
        SizedBox(height: 14.h),
        _buildTextFormField(
          label: 'City',
          controller: _cityController,
          required: true,
        ),
        SizedBox(height: 14.h),
        _buildTextFormField(
          label: 'Additional Notes (optional)',
          controller: _notesController,
          maxLines: 2,
        ),
      ],
    );
  }

  Widget _buildTextFormField({
    required String label,
    required TextEditingController controller,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
    bool required = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        maxLines: maxLines,
        validator: (value) {
          if (required && (value == null || value.trim().isEmpty)) {
            return 'This field is required';
          }
          if (label.toLowerCase().contains('phone') && value != null && value.trim().isNotEmpty) {
            final selectedCountry = ref.read(countryProvider);
            final phoneError = PhoneNumberUtils.validate(value.trim(), countryCode: selectedCountry);
            if (phoneError != null) return phoneError;
          }
          if (label.toLowerCase().contains('address') && value != null && value.trim().isNotEmpty) {
            if (value.trim().length < 5) return 'Address is too short';
          }
          return null;
        },
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16.r),
            borderSide: BorderSide(color: Colors.grey.shade200),
          ),
          contentPadding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
          labelStyle: AppFonts.poppins(fontSize: 13.sp, color: Colors.grey[600]),
        ),
      ),
    );
  }

  Widget _buildPlaceholderAvatar() {
    return Container(
      width: 100.w,
      height: 100.w,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
        ),
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.person, size: 50.w, color: Colors.white),
    );
  }
}
