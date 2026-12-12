import 'package:beloli/core/constants/countries.dart';
import 'package:beloli/core/utils/product_money.dart';
import 'package:beloli/shared/models/models.dart' as models;
import 'package:beloli/shared/models/product_category.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class ProductPromoCodeValidator {
  Future<Map<String, dynamic>?> validateProductPromoCode(
    String productId,
    String promoCode, {
    int quantity = 1,
  });
}

class ProductService implements ProductPromoCodeValidator {
  static final ProductService _instance = ProductService._internal();
  factory ProductService() => _instance;
  ProductService._internal();
  final _supabase = Supabase.instance.client;

  Future<List<models.Product>> getActiveProducts({
    int limit = 5,
    String? country,
  }) async {
    try {
      var query = _supabase
          .from('products')
          .select()
          .eq('is_active', true)
          .eq('country', country ?? 'RW')
          .order('created_at', ascending: false);

      if (limit > 0) {
        query = query.limit(limit);
      }

      final response = await query;
      return response.map<models.Product>((p) => _parseProduct(p)).toList();
    } catch (e) {
      return [];
    }
  }

  Future<List<models.Product>> getAllProducts({
    String? searchQuery,
    int page = 1,
    int pageSize = 20,
    String? country,
    String? categoryId,
  }) async {
    try {
      var query = _supabase
          .from('products')
          .select()
          .eq('is_active', true)
          .eq('country', country ?? 'RW');
      if (categoryId != null) {
        query = query.eq('category_id', categoryId);
      }

      final from = (page - 1) * pageSize;
      final to = from + pageSize - 1;
      final rangedQuery = query
          .order('created_at', ascending: false)
          .range(from, to);

      final response = await rangedQuery;
      var products = response
          .map<models.Product>((p) => _parseProduct(p))
          .toList();

      if (searchQuery != null && searchQuery.isNotEmpty) {
        final q = searchQuery.toLowerCase();
        products = products.where((p) {
          return p.name.toLowerCase().contains(q) ||
              p.description.toLowerCase().contains(q);
        }).toList();
      }

      return products;
    } catch (e) {
      return [];
    }
  }

  Future<List<ProductCategory>> getProductCategories() async {
    final response = await _supabase
        .from('product_categories')
        .select()
        .eq('is_active', true)
        .eq('status', 'active')
        .order('sort_order', ascending: true)
        .order('created_at', ascending: true);

    return (response as List)
        .map(
          (category) =>
              ProductCategory.fromJson(category as Map<String, dynamic>),
        )
        .toList();
  }

  Future<models.Product?> getProductById(
    String productId, {
    String? country,
  }) async {
    try {
      var query = _supabase
          .from('products')
          .select()
          .eq('id', productId)
          .eq('country', country ?? 'RW');

      final response = await query.maybeSingle();

      if (response == null) return null;
      return _parseProduct(response);
    } catch (e) {
      return null;
    }
  }

  Future<models.Product> createProduct({
    required String name,
    required double price,
    String description = '',
    String ingredients = '',
    String usageInstructions = '',
    String? imageUrl,
    double originalPrice = 0,
    int stockQuantity = 0,
    String country = 'RW',
    String? currency,
    String? categoryId,
  }) async {
    final countryConfig = countryByCode(country);
    if (countryConfig == null) {
      throw ArgumentError.value(country, 'country', 'Unsupported market');
    }
    final productCurrency = currency ?? countryConfig.currencyCode;
    if (!countryConfig.supportedCurrencies.contains(productCurrency)) {
      throw ArgumentError.value(
        productCurrency,
        'currency',
        'Unsupported currency for $country',
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final data = {
      'name': name,
      'description': description,
      'ingredients': ingredients,
      'usage_instructions': usageInstructions,
      'image_url': imageUrl,
      'price': price,
      'original_price': originalPrice > 0 ? originalPrice : null,
      'stock_quantity': stockQuantity,
      'is_active': true,
      'country': country,
      'currency': productCurrency,
      'category_id': categoryId,
      'created_at': now,
      'updated_at': now,
    };

    final response = await _supabase
        .from('products')
        .insert(data)
        .select()
        .single();

    return _parseProduct(response);
  }

  Future<models.Product> updateProduct(
    String productId,
    Map<String, dynamic> updates,
  ) async {
    final safeUpdates = Map<String, dynamic>.from(updates);
    safeUpdates['updated_at'] = DateTime.now().toUtc().toIso8601String();

    final response = await _supabase
        .from('products')
        .update(safeUpdates)
        .eq('id', productId)
        .select()
        .single();

    return _parseProduct(response);
  }

  Future<void> deleteProduct(String productId) async {
    await _supabase.from('products').delete().eq('id', productId);
  }

  Future<void> toggleProductActive(String productId, bool isActive) async {
    await _supabase
        .from('products')
        .update({
          'is_active': isActive,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', productId);
  }

  Future<models.ProductOrder> createProductOrder({
    required String userId,
    required double totalAmount,
    required String currency,
    required String country,
    required String paymentMethod,
    required List<Map<String, dynamic>> items,
    String? appliedPromoCode,
    double discountAmount = 0,
    double subtotal = 0,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();

    final orderData = {
      'user_id': userId,
      'total_amount': totalAmount,
      'currency': currency,
      'country': country,
      'payment_method': paymentMethod,
      'status': 'pending',
      'payment_status': 'pending',
      'created_at': now,
      'updated_at': now,
      'applied_promo_code': appliedPromoCode,
      'discount_amount': discountAmount,
      'subtotal': subtotal > 0 ? subtotal : totalAmount,
    };

    final orderResponse = await _supabase
        .from('product_orders')
        .insert(orderData)
        .select()
        .single();

    final orderId = orderResponse['id'];
    final derivedOrderNumber = 'PO-${orderId.substring(0, 8).toUpperCase()}';

    final orderItems = items.map((item) {
      return {
        'order_id': orderId,
        'product_id': item['product_id'],
        'quantity': item['quantity'],
        'unit_price': item['unit_price'],
        'subtotal': item['subtotal'],
      };
    }).toList();

    await _supabase.from('product_order_items').insert(orderItems);

    return models.ProductOrder(
      id: orderId,
      userId: userId,
      orderNumber: derivedOrderNumber,
      totalAmount: totalAmount,
      currency: currency,
      country: country,
      paymentMethod: paymentMethod,
      status: 'pending',
      items: [],
      createdAt: DateTime.parse(now),
      updatedAt: DateTime.parse(now),
      appliedPromoCode: appliedPromoCode,
      discountAmount: discountAmount,
      subtotal: subtotal > 0 ? subtotal : totalAmount,
    );
  }

  /// Atomically deduct stock for an order.
  ///
  /// Uses a SQL-level check (`stock_quantity >= ?`) so concurrent purchases
  /// cannot drive the stock negative. Returns true if stock was deducted,
  /// false if there was insufficient stock.
  Future<bool> deductStock(String productId, int quantity) async {
    final result = await _supabase.rpc(
      'deduct_product_stock',
      params: {'p_product_id': productId, 'p_quantity': quantity},
    );
    return result != null && result == true;
  }

  /// Create a product order with server-side promo validation.
  ///
  /// Uses the `create_validated_product_order` RPC to ensure the discount
  /// calculation is authoritative and cannot be tampered with by the client.
  Future<String> createValidatedProductOrder({
    required String userId,
    required String productId,
    required int quantity,
    required String deliveryAddress,
    required String deliveryCity,
    String? deliveryNotes,
    required String contactPhone,
    String? promoCode,
    String currency = 'RWF',
    String country = 'RW',
    String paymentMethod = 'mobile_money',
  }) async {
    final result = await _supabase.rpc(
      'create_validated_product_order',
      params: {
        'p_user_id': userId,
        'p_product_id': productId,
        'p_quantity': quantity,
        'p_delivery_address': deliveryAddress.trim(),
        'p_delivery_city': deliveryCity.trim(),
        'p_delivery_notes': deliveryNotes?.trim(),
        'p_contact_phone': contactPhone.trim(),
        'p_promo_code': promoCode?.trim(),
        'p_currency': currency,
        'p_country': country,
        'p_payment_method': paymentMethod,
      },
    );
    if (result == null) throw Exception('Failed to create order');
    return result as String;
  }

  Future<ProductOrderPaymentDetails> getProductOrderPaymentDetails(
    String orderId,
  ) async {
    final row = await _supabase
        .from('product_orders')
        .select('id,total_amount,currency,country')
        .eq('id', orderId)
        .single();
    return ProductOrderPaymentDetails(
      id: row['id'] as String,
      totalAmount: (row['total_amount'] as num).toDouble(),
      currency: row['currency'] as String,
      country: row['country'] as String,
    );
  }

  /// Validate a product promo code server-side and return the authoritative
  /// discount calculation.
  @override
  Future<Map<String, dynamic>?> validateProductPromoCode(
    String productId,
    String promoCode, {
    int quantity = 1,
  }) async {
    try {
      final result = await _supabase.rpc(
        'validate_product_promo_code',
        params: {
          'p_product_id': productId,
          'p_promo_code': promoCode.trim(),
          'p_quantity': quantity,
        },
      );
      if (result == null || result.isEmpty) return null;
      return Map<String, dynamic>.from(result[0]);
    } catch (e) {
      return null;
    }
  }

  /// Restore stock (e.g. for refunds).
  Future<void> restoreStock(String productId, int quantity) async {
    await _supabase.rpc(
      'restore_product_stock',
      params: {'p_product_id': productId, 'p_quantity': quantity},
    );
  }

  Future<void> updateOrderStatus(String orderId, String status) async {
    await _supabase
        .from('product_orders')
        .update({
          'status': status,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', orderId);
  }

  Future<List<models.ProductOrder>> getAllOrders({int limit = 50}) async {
    try {
      final response = await _supabase
          .from('product_orders')
          .select('*, product_order_items(*, products(name, image_url))')
          .order('created_at', ascending: false)
          .limit(limit);

      return _parseOrders(response);
    } catch (e) {
      return [];
    }
  }

  Future<List<models.ProductOrder>> getUserOrders(String userId) async {
    try {
      final response = await _supabase
          .from('product_orders')
          .select('*, product_order_items(*, products(name, image_url))')
          .eq('user_id', userId)
          .order('created_at', ascending: false);

      return _parseOrders(response);
    } catch (e) {
      return [];
    }
  }

  List<models.ProductOrder> _parseOrders(List<dynamic> orders) {
    return orders.map<models.ProductOrder>((order) {
      final itemsData = order['product_order_items'] as List<dynamic>? ?? [];
      final items = itemsData.map<models.ProductOrderItem>((item) {
        return models.ProductOrderItem(
          id: item['id'] as String,
          orderId: item['order_id'] as String,
          productId: item['product_id'] as String,
          productName: item['products']?['name'] as String? ?? '',
          productImageUrl: item['products']?['image_url'] as String? ?? '',
          quantity: item['quantity'] as int,
          unitPrice: (item['unit_price'] as num).toDouble(),
          subtotal: (item['subtotal'] as num).toDouble(),
        );
      }).toList();

      return models.ProductOrder(
        id: order['id'] as String,
        userId: order['user_id'] as String,
        orderNumber:
            'PO-${order['id'].toString().substring(0, 8).toUpperCase()}',
        totalAmount: (order['total_amount'] as num).toDouble(),
        currency: order['currency'] as String? ?? 'RWF',
        country: order['country'] as String? ?? 'RW',
        paymentMethod: order['payment_method'] as String? ?? 'mobile_money',
        status: order['status'] as String? ?? 'pending',
        items: items,
        createdAt: DateTime.parse(order['created_at'] as String),
        updatedAt: DateTime.parse(order['updated_at'] as String),
        appliedPromoCode: order['applied_promo_code'] as String?,
        discountAmount: (order['discount_amount'] as num?)?.toDouble() ?? 0,
        subtotal: (order['subtotal'] as num?)?.toDouble() ?? 0,
      );
    }).toList();
  }

  static List<String> _parseImageUrls(dynamic raw, String? fallback) {
    final urls = <String>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is String && item.trim().isNotEmpty) urls.add(item.trim());
      }
    }
    if (urls.isEmpty && fallback != null && fallback.trim().isNotEmpty) {
      urls.add(fallback.trim());
    }
    return urls;
  }

  models.Product _parseProduct(Map<String, dynamic> data) {
    return models.Product(
      id: data['id'] as String,
      name: data['name'] as String,
      categoryId: data['category_id'] as String?,
      description: data['description'] as String? ?? '',
      ingredients: data['ingredients'] as String? ?? '',
      usageInstructions: data['usage_instructions'] as String? ?? '',
      imageUrl: data['image_url'] as String? ?? '',
      imageUrls: _parseImageUrls(
        data['image_urls'],
        data['image_url'] as String?,
      ),
      price: (data['price'] as num).toDouble(),
      originalPrice: data['original_price'] != null
          ? (data['original_price'] as num).toDouble()
          : 0,
      stockQuantity: data['stock_quantity'] as int? ?? 0,
      isActive: data['is_active'] as bool? ?? true,
      country: data['country'] as String? ?? 'RW',
      currency: data['currency'] as String? ?? 'RWF',
      createdAt: data['created_at'] != null
          ? DateTime.parse(data['created_at'] as String)
          : null,
      updatedAt: data['updated_at'] != null
          ? DateTime.parse(data['updated_at'] as String)
          : null,
      isDiscountActive: data['is_discount_active'] as bool? ?? false,
      discountType: data['discount_type'] as String?,
      discountValue: data['discount_value'] != null
          ? (data['discount_value'] as num).toDouble()
          : null,
      promoCode: data['promo_code'] as String?,
      startDate: data['start_date'] != null
          ? DateTime.parse(data['start_date'] as String)
          : null,
      endDate: data['end_date'] != null
          ? DateTime.parse(data['end_date'] as String)
          : null,
    );
  }
}

class ProductOrderPaymentDetails {
  const ProductOrderPaymentDetails({
    required this.id,
    required this.totalAmount,
    required this.currency,
    required this.country,
  });

  final String id;
  final double totalAmount;
  final String currency;
  final String country;

  int get totalMinorUnits => ProductMoney.minorUnits(totalAmount, currency);
}
