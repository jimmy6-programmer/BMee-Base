import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers/providers.dart';
import 'cupertino_service_filter_sheet.dart';

class SearchBarWithFilter extends ConsumerStatefulWidget {
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final VoidCallback? onFilterTap;
  final int activeFilterCount;

  const SearchBarWithFilter({
    super.key,
    this.onSubmitted,
    this.onClear,
    this.onFilterTap,
    this.activeFilterCount = 0,
  });

  @override
  ConsumerState<SearchBarWithFilter> createState() => _SearchBarWithFilterState();
}

class _SearchBarWithFilterState extends ConsumerState<SearchBarWithFilter> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  String _lastSyncedQuery = '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode();
    _lastSyncedQuery = '';
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFromProvider();
  }

  void _syncFromProvider() {
    final filter = ref.read(serviceFilterProvider);
    final query = filter.searchQuery;
    if (_lastSyncedQuery != query && !_focusNode.hasFocus) {
      _controller.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
      _lastSyncedQuery = query;
    }
  }

  void _handleSubmitted(String value) {
    widget.onSubmitted?.call(value);
    _lastSyncedQuery = value;
  }

  void _handleClear() {
    _controller.clear();
    widget.onClear?.call();
    _lastSyncedQuery = '';
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(serviceFilterProvider);

    return Container(
      decoration: const BoxDecoration(
        color: CupertinoColors.systemBackground,
        borderRadius: BorderRadius.all(Radius.circular(30)),
      ),
      child: Row(
        children: [
          Expanded(
            child: CupertinoTextField(
              controller: _controller,
              focusNode: _focusNode,
              placeholder: 'Search services...',
              placeholderStyle: AppFonts.poppins(
                fontSize: 15.sp,
                color: CupertinoColors.placeholderText.resolveFrom(context),
              ),
              prefix: Padding(
                padding: EdgeInsets.only(left: 16.w),
                child: Icon(
                  CupertinoIcons.search,
                  color: CupertinoColors.placeholderText.resolveFrom(context),
                  size: 22.sp,
                ),
              ),
              suffix: _controller.text.isNotEmpty
                  ? CupertinoButton(
                      padding: EdgeInsets.only(right: 8.w),
                      onPressed: _handleClear,
                      child: Icon(
                        CupertinoIcons.clear_circled,
                        color: CupertinoColors.systemGrey,
                        size: 20.sp,
                      ),
                    )
                  : null,
              style: AppFonts.poppins(fontSize: 15.sp),
              onSubmitted: _handleSubmitted,
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
              decoration: BoxDecoration(
                color: CupertinoColors.systemBackground.resolveFrom(context),
                borderRadius: BorderRadius.circular(30.r),
              ),
            ),
          ),
          CupertinoButton(
            onPressed: widget.onFilterTap ?? () {
              showCupertinoModalPopup(
                context: context,
                builder: (context) => const CupertinoServiceFilterSheet(),
              );
            },
            padding: EdgeInsets.symmetric(horizontal: 16.w),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  CupertinoIcons.slider_horizontal_3,
                  color: const Color(0xFF3B82F6),
                  size: 24.sp,
                ),
                if (widget.activeFilterCount > 0)
                  Positioned(
                    top: -6,
                    right: -6,
                    child: Container(
                      padding: EdgeInsets.all(4.sp),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3B82F6),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: CupertinoColors.systemBackground.resolveFrom(context),
                          width: 2,
                        ),
                      ),
                      child: Text(
                        '${widget.activeFilterCount}',
                        style: AppFonts.poppins(
                          fontSize: 10.sp,
                          fontWeight: FontWeight.w600,
                          color: CupertinoColors.white,
                        ),
                      ),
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
