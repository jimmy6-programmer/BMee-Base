import 'package:beloli/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:beloli/core/utils/product_money.dart';

import '../../../shared/providers/providers.dart';

class ProductConfirmationScreen extends ConsumerWidget {
  final String orderId;

  const ProductConfirmationScreen({super.key, required this.orderId});

  Future<Map<String, dynamic>?> _loadOrderData(String orderId) async {
    try {
      final orderResponse = await Supabase.instance.client
          .from('product_orders')
          .select('''
            *,
            product_order_items(*, products(name, image_url))
          ''')
          .eq('id', orderId)
          .maybeSingle();

      if (orderResponse == null) {
        return null;
      }

      Map<String, dynamic>? paymentResponse;
      try {
        paymentResponse = await Supabase.instance.client
            .from('payments')
            .select('*')
            .eq('product_order_id', orderId)
            .maybeSingle();
      } catch (e) {
        debugPrint('Error loading payment data for order $orderId: $e');
      }

      return {'order': orderResponse, 'payment': paymentResponse};
    } catch (e) {
      debugPrint('Error loading product order data: $e');
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder(
      future: _loadOrderData(orderId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: Color(0xFF3B82F6)),
            ),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(child: Text('Error loading order: ${snapshot.error}')),
          );
        }

        final orderData = snapshot.data;
        if (orderData == null) {
          return const Scaffold(body: Center(child: Text('Order not found')));
        }

        final order = orderData['order'];
        final payment = orderData['payment'];

        final orderNumber =
            order['order_number'] ??
            'PO-${orderId.substring(0, 8).toUpperCase()}';
        final totalAmount = (order['total_amount'] as num?)?.toDouble() ?? 0.0;
        final currency = order['currency'] ?? 'RWF';
        final status = order['status'] ?? 'pending';
        final paymentMethod = order['payment_method'] ?? 'mobile_money';
        final paymentStatus = order['payment_status'] ?? 'pending';
        final items = order['product_order_items'] as List<dynamic>? ?? [];
        final subtotal = (order['subtotal'] as num?)?.toDouble() ?? totalAmount;
        final discountAmount =
            (order['discount_amount'] as num?)?.toDouble() ?? 0.0;
        final appliedPromoCode = order['applied_promo_code'] as String?;

        final isCashOnDelivery = paymentMethod == 'cash';
        final paymentStatusLabel = paymentStatus == 'paid'
            ? 'Paid'
            : paymentStatus == 'failed'
                ? 'Failed'
                : paymentStatus == 'refunded'
                    ? 'Refunded'
                    : 'Pending';

        final formattedTotal = ProductMoney.format(totalAmount, currency);
        final formattedSubtotal = ProductMoney.format(subtotal, currency);
        final formattedDiscount = ProductMoney.format(discountAmount, currency);

        return Scaffold(
          backgroundColor: const Color(0xFFF8F9FA),
          body: SafeArea(
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(24.w),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: MediaQuery.of(context).size.height - 50.h,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 120.w,
                          height: 120.w,
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF10B981,
                            ).withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF10B501),
                            size: 80,
                          ),
                        ),

                        SizedBox(height: 32.h),

                        Text(
                          isCashOnDelivery
                              ? "Order Placed Successfully!"
                              : "Payment Successful!",
                          style: AppFonts.poppins(
                            fontSize: 28.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1E293B),
                          ),
                          textAlign: TextAlign.center,
                        ),

                        SizedBox(height: 12.h),

                        Text(
                          isCashOnDelivery
                              ? "Your order has been placed successfully\nCash on Delivery\nPayment will be collected upon delivery."
                              : "Your order has been placed successfully",
                          style: AppFonts.poppins(
                            fontSize: 16.sp,
                            color: Colors.grey[600],
                            height: 1.5,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        SizedBox(height: 40.h),

                        Container(
                          padding: EdgeInsets.all(24.w),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(28.r),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.06),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              _buildDetailRow("Order Number", orderNumber),
                              Divider(height: 28.h),
                              _buildDetailRow(
                                "Payment Method",
                                isCashOnDelivery
                                    ? "Cash on Delivery"
                                    : "Online Payment",
                              ),
                              if (isCashOnDelivery) ...[
                                Divider(height: 28.h),
                                Container(
                                  padding: EdgeInsets.all(12.w),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF7ED),
                                    borderRadius: BorderRadius.circular(12.r),
                                    border: Border.all(
                                      color: const Color(0xFFFDBA74),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.info_outline,
                                        color: Colors.orange.shade700,
                                        size: 20.sp,
                                      ),
                                      SizedBox(width: 12.w),
                                      Expanded(
                                        child: Text(
                                          "Payment will be collected upon delivery. Your order status will remain pending until payment is confirmed.",
                                          style: AppFonts.poppins(
                                            fontSize: 13.sp,
                                            color: Colors.orange.shade700,
                                            height: 1.4,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              Divider(height: 28.h),
                              _buildDetailRow(
                                "Status",
                                status[0].toUpperCase() + status.substring(1),
                              ),
                              _buildDetailRow(
                                "Payment Status",
                                paymentStatusLabel,
                              ),
                              if (items.isNotEmpty) ...[
                                Divider(height: 28.h),
                                ...items.map((item) {
                                  final productName =
                                      item['products']?['name'] ?? 'Product';
                                  final qty = item['quantity'];
                                  final itemSubtotal = (item['subtotal'] as num)
                                      .toDouble();
                                  return Padding(
                                    padding: EdgeInsets.only(bottom: 8.h),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '$productName x$qty',
                                            style: AppFonts.poppins(
                                              fontSize: 14.sp,
                                              color: Colors.grey[600],
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '$currency ${ProductMoney.format(itemSubtotal, currency)}',
                                          style: AppFonts.poppins(
                                            fontSize: 14.sp,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                              if (discountAmount > 0) ...[
                                Divider(height: 28.h),
                                _buildDetailRow(
                                  "Subtotal",
                                  '$currency $formattedSubtotal',
                                ),
                                _buildDetailRow(
                                  "Discount${appliedPromoCode != null ? ' ($appliedPromoCode)' : ''}",
                                  '-$currency $formattedDiscount',
                                  valueColor: const Color(0xFF10B501),
                                ),
                              ],
                              Divider(height: 28.h),
                              _buildDetailRow(
                                "Total",
                                "$currency $formattedTotal",
                                isBold: true,
                              ),
                              if (payment != null) ...[
                                Divider(height: 28.h),
                                _buildDetailRow(
                                  "Payment Ref",
                                  payment['provider_reference'] ?? '-',
                                ),
                                if (payment['merchant_reference'] != null)
                                  _buildDetailRow(
                                    "Merchant Ref",
                                    payment['merchant_reference'],
                                  ),
                              ],
                            ],
                          ),
                        ),

                        SizedBox(height: 40.h),

                        Column(
                          children: [
                            OutlinedButton(
                              onPressed: () {
                                ref.read(cartProvider.notifier).clearCart();
                                context.go('/home');
                              },
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(
                                  color: Color(0xFF3B82F6),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 18,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(30.r),
                                ),
                                minimumSize: Size.zero,
                              ),
                              child: Text(
                                "Continue Shopping",
                                style: AppFonts.poppins(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF3B82F6),
                                ),
                              ),
                            ),
                            SizedBox(height: 12.h),
                            ElevatedButton(
                              onPressed: () {
                                ref.read(cartProvider.notifier).clearCart();
                                context.go('/product-orders');
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF3B82F6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 18,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(30.r),
                                ),
                                minimumSize: Size.zero,
                              ),
                              child: Text(
                                "View Orders",
                                style: AppFonts.poppins(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),

                        SizedBox(height: 24.h),

                        TextButton.icon(
                          onPressed: () => context.go('/support'),
                          icon: const Icon(
                            Icons.support_agent_rounded,
                            size: 20,
                          ),
                          label: Text(
                            "Need help? Contact support",
                            style: AppFonts.poppins(
                              fontSize: 14.sp,
                              color: Colors.grey[600],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDetailRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 1,
          child: Text(
            label,
            style: AppFonts.poppins(fontSize: 15.sp, color: Colors.grey[600]),
          ),
        ),
        SizedBox(width: 16.w),
        Expanded(
          flex: 2,
          child: Text(
            value,
            style: AppFonts.poppins(
              fontSize: 16.sp,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
              color:
                  valueColor ??
                  (isBold ? const Color(0xFF3B82F6) : Colors.black87),
            ),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }
}
