import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:beloli/core/utils/product_money.dart';
import 'package:beloli/core/utils/navigation_utils.dart';
import 'package:beloli/shared/providers/providers.dart';
import 'package:beloli/shared/models/models.dart';

class ProductOrdersScreen extends ConsumerWidget {
  const ProductOrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(userProductOrdersProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'My Orders',
          style: AppFonts.poppins(fontWeight: FontWeight.w600),
        ),
        leading: IconButton(
          onPressed: () => safePop(context),
          icon: const Icon(Icons.arrow_back_ios_rounded),
        ),
      ),
      body: ordersAsync.when(
        data: (orders) {
          if (orders.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.shopping_bag_outlined, size: 64, color: Colors.grey[300]),
                  SizedBox(height: 16.h),
                  Text(
                    'No orders yet',
                    style: AppFonts.poppins(fontSize: 16.sp, color: Colors.grey[500]),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'Browse products and place your first order',
                    style: AppFonts.poppins(fontSize: 13.sp, color: Colors.grey[400]),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 140.h),
            itemCount: orders.length,
            itemBuilder: (context, index) {
              final order = orders[index];
              return _OrderCard(order: order);
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFF3B82F6))),
        error: (error, stack) => Center(
          child: Text('Error loading orders: $error'),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final ProductOrder order;

  const _OrderCard({required this.order});

  Color get _statusColor {
    switch (order.status) {
      case 'pending':
        return const Color(0xFFF59E0B);
      case 'paid':
        return const Color(0xFF3B82F6);
      case 'processing':
        return const Color(0xFF8B5CF6);
      case 'shipped':
        return const Color(0xFF06B6D4);
      case 'delivered':
        return const Color(0xFF10B981);
      case 'cancelled':
        return const Color(0xFFEF4444);
      case 'refunded':
        return const Color(0xFFF97316);
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('MMM d, yyyy · hh:mm a');
    final currency = order.currency.isNotEmpty ? order.currency : 'RWF';

    return Container(
      margin: EdgeInsets.only(bottom: 12.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: ExpansionTile(
        tilePadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
        childrenPadding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
        leading: Container(
          width: 44.w,
          height: 44.w,
          decoration: BoxDecoration(
            color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(14.r),
          ),
          child: const Icon(Icons.shopping_bag_rounded, color: Color(0xFF3B82F6), size: 24),
        ),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              order.orderNumber,
              style: AppFonts.poppins(fontSize: 14.sp, fontWeight: FontWeight.w600, color: const Color(0xFF1E293B)),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
              decoration: BoxDecoration(
                color: _statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20.r),
              ),
              child: Text(
                order.status.toUpperCase(),
                style: AppFonts.poppins(fontSize: 11.sp, fontWeight: FontWeight.w700, color: _statusColor),
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 4.h),
            Text(
              '${order.items.length} item(s) · $currency ${ProductMoney.format(order.totalAmount, currency)}',
              style: AppFonts.poppins(fontSize: 12.sp, color: Colors.grey[500]),
            ),
            Text(
              'Payment: ${order.paymentMethod == 'cash' ? 'Cash on Delivery' : 'Mobile Money'} · ${order.paymentStatus[0].toUpperCase()}${order.paymentStatus.substring(1)}',
              style: AppFonts.poppins(fontSize: 11.sp, color: Colors.grey[400]),
            ),
            Text(
              dateFormat.format(order.createdAt),
              style: AppFonts.poppins(fontSize: 11.sp, color: Colors.grey[400]),
            ),
          ],
        ),
        children: [
          Divider(height: 16.h),
          ...order.items.map((item) => Padding(
            padding: EdgeInsets.only(bottom: 8.h),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8.r),
                  child: item.productImageUrl.isNotEmpty
                      ? Image.network(
                          item.productImageUrl,
                          width: 40.w,
                          height: 40.h,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 40.w,
                            height: 40.h,
                            color: Colors.grey[200],
                            child: const Icon(Icons.inventory_2_rounded, size: 20, color: Color(0xFF94A3B8)),
                          ),
                        )
                      : Container(
                          width: 40.w,
                          height: 40.h,
                          color: Colors.grey[200],
                          child: const Icon(Icons.inventory_2_rounded, size: 20, color: Color(0xFF94A3B8)),
                        ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.productName,
                        style: AppFonts.poppins(fontSize: 13.sp, fontWeight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Qty: ${item.quantity} × $currency ${ProductMoney.format(item.unitPrice, currency)}',
                        style: AppFonts.poppins(fontSize: 12.sp, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                ),
                Text(
                  '$currency ${ProductMoney.format(item.subtotal, currency)}',
                  style: AppFonts.poppins(fontSize: 13.sp, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }
}
