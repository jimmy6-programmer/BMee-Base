import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../shared/models/models.dart';
import '../../shared/providers/providers.dart';

class CupertinoServiceFilterSheet extends ConsumerStatefulWidget {
  const CupertinoServiceFilterSheet({super.key});

  @override
  ConsumerState<CupertinoServiceFilterSheet> createState() => _CupertinoServiceFilterSheetState();
}

class _CupertinoServiceFilterSheetState extends ConsumerState<CupertinoServiceFilterSheet> {
  String _selectedCategoryId = 'all';
  String _selectedRating = 'any';
  String _selectedSort = 'default';
  bool _showDiscountedOnly = true;

  @override
  void initState() {
    super.initState();
    _loadCurrentFilters();
  }

  void _loadCurrentFilters() {
    final filter = ref.read(serviceFilterProvider);
    _selectedCategoryId = filter.categoryId;
    _selectedRating = filter.minRating;
    _selectedSort = filter.sortBy;
    _showDiscountedOnly = filter.showAllServices;
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(categoriesProvider);

    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: BoxDecoration(
        color: CupertinoColors.systemGroupedBackground.resolveFrom(context),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      child: Column(
        children: [
          _buildHeader(context),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 20.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    categoriesAsync.when(
                      data: (categories) => _buildCategorySection(categories),
                      loading: () => _buildCategorySectionLoading(),
                      error: (error, stack) => _buildCategorySection([]),
                    ),
                    SizedBox(height: 24.h),
                    _buildRatingSection(),
                    SizedBox(height: 24.h),
                    _buildSortSection(),
                    SizedBox(height: 24.h),
                    _buildPromotionsSection(),
                  ],
                ),
              ),
            ),
          ),
          _buildActionButtons(),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 16.h),
      decoration: BoxDecoration(
        color: CupertinoColors.systemBackground.resolveFrom(context),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      child: Column(
        children: [
          Container(
            width: 40.w,
            height: 5.h,
            margin: EdgeInsets.only(bottom: 16.h),
            decoration: BoxDecoration(
              color: CupertinoColors.separator.resolveFrom(context),
              borderRadius: BorderRadius.circular(3.r),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20.w),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                DefaultTextStyle(
                  style: AppFonts.poppins(
                    fontSize: 22.sp,
                    fontWeight: FontWeight.w600,
                    color: CupertinoColors.label.resolveFrom(context),
                    decoration: TextDecoration.none,
                  ),
                  child: const Text('Filters'),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    setState(() {
                      _selectedCategoryId = 'all';
                      _selectedRating = 'any';
                      _selectedSort = 'default';
                      _showDiscountedOnly = true;
                    });
                  },
                  child: DefaultTextStyle(
                    style: AppFonts.poppins(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF3B82F6),
                      decoration: TextDecoration.none,
                    ),
                    child: const Text('Clear All'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategorySection(List<ServiceCategory> categories) {
    final screenWidth = MediaQuery.of(context).size.width;
    final crossAxisCount = screenWidth > 600 ? 3 : 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle(
          style: AppFonts.poppins(
            fontSize: 16.sp,
            fontWeight: FontWeight.w600,
            color: CupertinoColors.label.resolveFrom(context),
            decoration: TextDecoration.none,
          ),
          child: const Text('Category'),
        ),
        SizedBox(height: 12.h),
        categories.isEmpty
            ? DefaultTextStyle(
                style: AppFonts.poppins(
                  fontSize: 14.sp,
                  color: CupertinoColors.placeholderText.resolveFrom(context),
                  decoration: TextDecoration.none,
                ),
                child: const Text('No categories available'),
              )
            : GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 12.w,
                  mainAxisSpacing: 12.h,
                  childAspectRatio: 2.5,
                ),
                itemCount: categories.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _buildCategoryChip('all', 'All');
                  }
                  final category = categories[index - 1];
                  return _buildCategoryChip(category.id, category.name);
                },
              ),
      ],
    );
  }

  Widget _buildCategoryChip(String categoryId, String name) {
    final isSelected = _selectedCategoryId == categoryId;
    return GestureDetector(
      onTap: () {
        setState(() => _selectedCategoryId = categoryId);
      },
      child: Container(
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 6.h),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF3B82F6).withValues(alpha: 0.15)
              : CupertinoColors.systemGrey5.resolveFrom(context),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF3B82F6)
                : CupertinoColors.systemGrey3.resolveFrom(context),
            width: 1,
          ),
        ),
        child: DefaultTextStyle(
          style: AppFonts.poppins(
            fontSize: 13.sp,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected
                ? const Color(0xFF3B82F6)
                : CupertinoColors.label.resolveFrom(context),
            decoration: TextDecoration.none,
          ),
          child: Text(name),
        ),
      ),
    );
  }

  Widget _buildCategorySectionLoading() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle(
          style: AppFonts.poppins(
            fontSize: 16.sp,
            fontWeight: FontWeight.w600,
            color: CupertinoColors.label.resolveFrom(context),
            decoration: TextDecoration.none,
          ),
          child: const Text('Category'),
        ),
        SizedBox(height: 12.h),
        const Center(child: CupertinoActivityIndicator()),
      ],
    );
  }

  Widget _buildSegmentedPadding(String text, String key, {bool isSelected = false}) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      child: DefaultTextStyle(
        style: AppFonts.poppins(
          fontSize: 14.sp,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          color: isSelected
              ? CupertinoColors.white
              : CupertinoColors.label.resolveFrom(context),
          decoration: TextDecoration.none,
        ),
        child: Text(text),
      ),
    );
  }

  Widget _buildRatingSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle(
          style: AppFonts.poppins(
            fontSize: 16.sp,
            fontWeight: FontWeight.w600,
            color: CupertinoColors.label.resolveFrom(context),
            decoration: TextDecoration.none,
          ),
          child: const Text('Minimum Rating'),
        ),
        SizedBox(height: 12.h),
        CupertinoSegmentedControl<String>(
          groupValue: _selectedRating,
          selectedColor: const Color(0xFF3B82F6),
          borderColor: const Color(0xFF3B82F6).withValues(alpha: 0.3),
          padding: EdgeInsets.zero,
          onValueChanged: (value) {
            setState(() => _selectedRating = value);
          },
          children: {
            'any': _buildSegmentedPadding('Any Rating', 'any', isSelected: _selectedRating == 'any'),
            '4': _buildSegmentedPadding('4★+', '4', isSelected: _selectedRating == '4'),
            '3': _buildSegmentedPadding('3★+', '3', isSelected: _selectedRating == '3'),
          },
        ),
      ],
    );
  }

  Widget _buildSortSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle(
          style: AppFonts.poppins(
            fontSize: 16.sp,
            fontWeight: FontWeight.w600,
            color: CupertinoColors.label.resolveFrom(context),
            decoration: TextDecoration.none,
          ),
          child: const Text('Price Sorting'),
        ),
        SizedBox(height: 12.h),
        CupertinoSegmentedControl<String>(
          groupValue: _selectedSort,
          selectedColor: const Color(0xFF3B82F6),
          borderColor: const Color(0xFF3B82F6).withValues(alpha: 0.3),
          padding: EdgeInsets.zero,
          onValueChanged: (value) {
            setState(() => _selectedSort = value);
          },
          children: {
            'default': _buildSegmentedPadding('Default', 'default', isSelected: _selectedSort == 'default'),
            'price_low': _buildSegmentedPadding('Lowest First', 'price_low', isSelected: _selectedSort == 'price_low'),
            'price_high': _buildSegmentedPadding('Highest First', 'price_high', isSelected: _selectedSort == 'price_high'),
          },
        ),
      ],
    );
  }

  Widget _buildPromotionsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle(
          style: AppFonts.poppins(
            fontSize: 16.sp,
            fontWeight: FontWeight.w600,
            color: CupertinoColors.label.resolveFrom(context),
            decoration: TextDecoration.none,
          ),
          child: const Text('Promotions'),
        ),
        SizedBox(height: 12.h),
        Row(
          children: [
            CupertinoSwitch(
              value: !_showDiscountedOnly,
              onChanged: (isEnabled) {
                setState(() {
                  _showDiscountedOnly = !isEnabled;
                });
              },
              activeTrackColor: const Color(0xFF3B82F6),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: DefaultTextStyle(
                style: AppFonts.poppins(
                  fontSize: 16.sp,
                  color: CupertinoColors.label.resolveFrom(context),
                  decoration: TextDecoration.none,
                ),
                child: const Text('Show Discounted Only'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildActionButtons() {
    return Container(
      padding: EdgeInsets.all(20.w),
      decoration: BoxDecoration(
        color: CupertinoColors.systemBackground.resolveFrom(context),
        border: Border(
          top: BorderSide(
            color: CupertinoColors.separator.resolveFrom(context),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: CupertinoButton(
              padding: EdgeInsets.symmetric(vertical: 18.h),
              color: CupertinoColors.systemGrey5.resolveFrom(context),
              borderRadius: BorderRadius.circular(16.r),
              onPressed: () => Navigator.pop(context),
              child: DefaultTextStyle(
                style: AppFonts.poppins(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w600,
                  color: CupertinoColors.label.resolveFrom(context),
                  decoration: TextDecoration.none,
                ),
                child: const Text('Cancel'),
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: CupertinoButton(
              padding: EdgeInsets.symmetric(vertical: 18.h),
              color: const Color(0xFF3B82F6),
              borderRadius: BorderRadius.circular(16.r),
              onPressed: () {
                ref.read(serviceFilterProvider.notifier).updateFilters(
                  categoryId: _selectedCategoryId,
                  minRating: _selectedRating,
                  sortBy: _selectedSort,
                  showAllServices: _showDiscountedOnly,
                );
                Navigator.pop(context);
              },
              child: DefaultTextStyle(
                style: AppFonts.poppins(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w600,
                  color: CupertinoColors.white,
                  decoration: TextDecoration.none,
                ),
                child: const Text('Apply'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}