import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';

class HomeReviewCard extends StatefulWidget {
  final Map<String, dynamic> review;

  const HomeReviewCard({super.key, required this.review});

  @override
  State<HomeReviewCard> createState() => _HomeReviewCardState();
}

class _HomeReviewCardState extends State<HomeReviewCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final reviewerName = widget.review['reviewer_name'] ?? 'Customer';
    final reviewerAvatarUrl = widget.review['reviewer_avatar_url'] as String?;
    final providerName = widget.review['service_providers']?['business_name'] ?? '';
    final reviewText = widget.review['review_text'] as String? ?? '';
    final rating = (widget.review['rating'] as num?)?.toDouble() ?? 0.0;
    final createdAt = widget.review['created_at'] != null
        ? DateTime.parse(widget.review['created_at'] as String)
        : DateTime.now();

    final showToggle = reviewText.length > 120;

    return Container(
      width: 260.w,
      margin: EdgeInsets.only(right: 12.w),
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 12,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32.w,
                height: 32.w,
                decoration: BoxDecoration(
                  color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: reviewerAvatarUrl != null && reviewerAvatarUrl.isNotEmpty
                    ? ClipOval(
                        child: CachedNetworkImage(
                          imageUrl: reviewerAvatarUrl,
                          fit: BoxFit.cover,
                          width: 32.w,
                          height: 32.w,
                          placeholder: (context, url) => Center(
                            child: Text(
                              reviewerName.isNotEmpty ? reviewerName[0].toUpperCase() : '?',
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF3B82F6),
                              ),
                            ),
                          ),
                          errorWidget: (context, url, error) => Center(
                            child: Text(
                              reviewerName.isNotEmpty ? reviewerName[0].toUpperCase() : '?',
                              style: AppFonts.poppins(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF3B82F6),
                              ),
                            ),
                          ),
                        ),
                      )
                    : Center(
                        child: Text(
                          reviewerName.isNotEmpty ? reviewerName[0].toUpperCase() : '?',
                          style: AppFonts.poppins(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF3B82F6),
                          ),
                        ),
                      ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reviewerName,
                      style: AppFonts.poppins(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.sp,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: [
                        ...List.generate(5, (starIndex) {
                          return Icon(
                            starIndex < rating.round()
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            size: 12.sp,
                            color: const Color(0xFFF59E0B),
                          );
                        }),
                        SizedBox(width: 4.w),
                        Text(
                          DateFormat('MMM d, yyyy').format(createdAt),
                          style: AppFonts.poppins(
                            fontSize: 10.sp,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          Text(
            reviewText,
            style: AppFonts.poppins(
              fontSize: 13.sp,
              height: 1.4,
              color: Colors.black87,
            ),
            maxLines: showToggle ? (_isExpanded ? null : 3) : null,
            overflow: showToggle && !_isExpanded ? TextOverflow.ellipsis : TextOverflow.visible,
          ),
          if (showToggle) ...[
            SizedBox(height: 3.h),
            GestureDetector(
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              child: Text(
                _isExpanded ? 'Show less' : 'Read more',
                style: AppFonts.poppins(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF3B82F6),
                ),
              ),
            ),
          ],
          if (providerName.isNotEmpty) ...[
            SizedBox(height: 6.h),
            Row(
              children: [
                Icon(
                  Icons.storefront_rounded,
                  size: 12.sp,
                  color: Colors.grey[500],
                ),
                SizedBox(width: 4.w),
                Expanded(
                  child: Text(
                    "Reviewed: $providerName",
                    style: AppFonts.poppins(
                      fontSize: 11.sp,
                      color: Colors.grey[600],
                      fontStyle: FontStyle.italic,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
