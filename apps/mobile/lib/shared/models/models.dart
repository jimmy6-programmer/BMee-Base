class User {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String? avatarUrl;

  User({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    this.avatarUrl,
  });

  User copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? avatarUrl,
  }) {
    return User(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      avatarUrl: avatarUrl ?? this.avatarUrl,
    );
  }
}

class ServiceCategory {
  final String id;
  final String name;
  final String? imageUrl;
  final String? description;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  ServiceCategory({
    required this.id,
    required this.name,
    this.imageUrl,
    this.description,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  ServiceCategory copyWith({
    String? id,
    String? name,
    String? imageUrl,
    String? description,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ServiceCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      imageUrl: imageUrl ?? this.imageUrl,
      description: description ?? this.description,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class Service {
  final String id;
  final String categoryId;
  final String category;
  final String name;
  final String description;
  final String imageUrl;
  final double rating;
  final int reviewCount;
  final Duration duration;
  final bool hasGlobalPromotion; // Whether there's an active global promotion

  Service({
    required this.id,
    required this.categoryId,
    required this.category,
    required this.name,
    required this.description,
    required this.imageUrl,
    required this.rating,
    required this.reviewCount,
    required this.duration,
    this.hasGlobalPromotion = false,
  });
}

class Provider {
  final String id;
  final String name;
  final String imageUrl;
  final double rating;
  final int reviewCount;
  final double distance; // in km
  final String experience; // e.g., "5 years"
  final String? country; // ISO country code (e.g., 'RW' | 'CM')
  final List<String> services; // service ids they offer

  // New: Per-service pricing (this is what we use in BookingMaterialsScreen)
  final List<ProviderService> servicesPrices;
  final List<Material> materials; // materials they provide

  // New: Provider-specific discounts
  final List<ProviderDiscount> discounts;

  Provider({
    required this.id,
    required this.name,
    required this.imageUrl,
    required this.rating,
    required this.reviewCount,
    required this.distance,
    required this.experience,
    this.country,
    required this.services,
    required this.servicesPrices, // ← Added
    required this.materials,
    this.discounts = const [],
  });

  // Helper method to get price for a specific service
  double getPriceForService(String serviceId) {
    final providerService = servicesPrices.firstWhere(
      (ps) => ps.serviceId == serviceId,
      orElse: () => ProviderService(
        id: '',
        providerId: id,
        serviceId: serviceId,
        price: 45.0, // fallback price
        currency: 'RWF',
        isAvailable: true,
      ),
    );
    return providerService.price;
  }

  // Get provider service for a specific service
  ProviderService? getProviderServiceForService(String serviceId) {
    try {
      return servicesPrices.firstWhere(
        (ps) => ps.serviceId == serviceId,
      );
    } on StateError {
      // No element found - this is expected when provider doesn't offer the service
      return null;
    } catch (e) {
      // Log unexpected errors - in production, use proper logging
      print('Unexpected error getting provider service for $serviceId: $e');
      return null;
    }
  }

  // Get active discount for a specific service
  ProviderDiscount? getActiveDiscountForService(String serviceId) {
    for (final discount in discounts) {
      if (discount.serviceId == serviceId && discount.isValid) {
        return discount;
      }
    }
    return null;
  }
}

class ProviderService {
  final String id;
  final String providerId;
  final String serviceId;
  final double price;
  final String currency;
  final bool isAvailable;
  final String? discountType; // 'percentage' or 'fixed_amount'
  final double? discountValue;
  final String? promoCode;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isDiscountActive;

  ProviderService({
    required this.id,
    required this.providerId,
    required this.serviceId,
    required this.price,
    required this.currency,
    required this.isAvailable,
    this.discountType,
    this.discountValue,
    this.promoCode,
    this.startDate,
    this.endDate,
    this.isDiscountActive = true,
  }) {
    // Validation
    if (price <= 0) {
      throw ArgumentError('Price must be greater than 0');
    }
    if (discountType != null && discountType != 'percentage' && discountType != 'fixed_amount') {
      throw ArgumentError('Discount type must be either "percentage" or "fixed_amount"');
    }

    // Extract nullable discountValue to local variable for safe operations
    final discount = discountValue;
    if (discount != null) {
      if (discount <= 0) {
        throw ArgumentError('Discount value must be greater than 0');
      }
      if (discountType == 'percentage' && discount > 100) {
        throw ArgumentError('Percentage discount cannot exceed 100%');
      }
    }
  }

  // Calculate the final price after applying discount
  double get finalPrice {
    if (!hasValidDiscount) return price;

    // Since hasValidDiscount is true, discountValue is guaranteed to be non-null
    final discount = discountValue!;

    if (discountType == 'percentage') {
      return price - (price * discount / 100);
    } else if (discountType == 'fixed_amount') {
      return price - discount;
    }
    return price;
  }

  // Check if service has a valid active discount
  bool get hasValidDiscount {
    if (!isDiscountActive || discountType == null || discountValue == null) return false;

    final now = DateTime.now();
    if (startDate != null && now.isBefore(startDate!)) return false;
    if (endDate != null && now.isAfter(endDate!)) return false;

    return true;
  }

  // Check if promo code is valid
  bool isValidPromoCode(String? code) {
    if (promoCode == null || code == null) return false;
    return promoCode!.toLowerCase() == code.toLowerCase() && hasValidDiscount;
  }
}

class Material {
  final String id;
  final String name;
  final double price;
  final String description;
  final bool isAvailable;

  Material({
    required this.id,
    required this.name,
    required this.price,
    required this.description,
    required this.isAvailable,
  });
}

class BookingMaterial {
  final String id;
  final String name;
  final double price;
  final bool isRequired;
  final bool isSelected;

  BookingMaterial({
    required this.id,
    required this.name,
    required this.price,
    required this.isRequired,
    required this.isSelected,
  });

  BookingMaterial copyWith({
    String? id,
    String? name,
    double? price,
    bool? isRequired,
    bool? isSelected,
  }) {
    return BookingMaterial(
      id: id ?? this.id,
      name: name ?? this.name,
      price: price ?? this.price,
      isRequired: isRequired ?? this.isRequired,
      isSelected: isSelected ?? this.isSelected,
    );
  }
}

enum BookingStatus { pending, completed, cancelled }

class Booking {
  final String id;
  final String userId;
  final String serviceId;
  final String providerId;
  final DateTime dateTime;
  final List<BookingMaterial> materials;
  final double totalPrice;
  final BookingStatus status;
  final String? notes;
  final DateTime createdAt;

  Booking({
    required this.id,
    required this.userId,
    required this.serviceId,
    required this.providerId,
    required this.dateTime,
    required this.materials,
    required this.totalPrice,
    required this.status,
    this.notes,
    required this.createdAt,
  });

  Booking copyWith({
    String? id,
    String? userId,
    String? serviceId,
    String? providerId,
    DateTime? dateTime,
    List<BookingMaterial>? materials,
    double? totalPrice,
    BookingStatus? status,
    String? notes,
    DateTime? createdAt,
  }) {
    return Booking(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      serviceId: serviceId ?? this.serviceId,
      providerId: providerId ?? this.providerId,
      dateTime: dateTime ?? this.dateTime,
      materials: materials ?? this.materials,
      totalPrice: totalPrice ?? this.totalPrice,
      status: status ?? this.status,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class Promotion {
  final String id;
  final String title;
  final String? description;
  final String? promoCode;
  final String discountType; // 'percentage' or 'fixed_amount'
  final double discountValue;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isActive;
  final String applicableTo; // 'all', 'services', 'providers'
  final List<String>? applicableIds;
  final String? currency;

  Promotion({
    required this.id,
    required this.title,
    this.description,
    this.promoCode,
    required this.discountType,
    required this.discountValue,
    this.startDate,
    this.endDate,
    required this.isActive,
    required this.applicableTo,
    this.applicableIds,
    this.currency,
  });

  // Check if promotion is currently valid (used for promo cards display)
  bool get isValid {
    if (!isActive) return false;
    if (promoCode == null || promoCode!.isEmpty) return false;

    // Use UTC to match the Supabase query filtering in promotionsProvider
    final now = DateTime.now().toUtc();
    if (startDate != null && now.isBefore(startDate!)) return false;
    if (endDate != null && now.isAfter(endDate!)) return false;

    return true;
  }

// Check if promotion applies to a specific service
  bool appliesToService(String serviceId) {
    if (applicableTo == 'all') return true;
    if (applicableTo == 'services' && applicableIds != null) {
      return applicableIds!.contains(serviceId);
    }
    return false;
  }

  // Convert Promotion to ProviderDiscount for use in BookingState
  ProviderDiscount toProviderDiscount() {
    return ProviderDiscount(
      id: id,
      serviceId: '',
      providerId: '',
      promoCode: promoCode,
      discountType: discountType,
      discountValue: discountValue,
      startDate: startDate,
      endDate: endDate,
      isActive: isActive,
    );
  }

  // Calculate discounted price from a given base price
  double calculateDiscountedPrice(double basePrice) {
    if (!isValid) return basePrice;
    if (discountType == 'percentage') {
      return basePrice - (basePrice * discountValue / 100);
    } else {
      // fixed_amount
      final discounted = basePrice - discountValue;
      return discounted < 0 ? 0 : discounted;
    }
  }

// Get the discount amount from a given base price
   double getDiscountAmount(double basePrice) {
     if (!isValid) return 0.0;
     if (discountType == 'percentage') {
       return basePrice * discountValue / 100;
     } else {
       return discountValue > basePrice ? basePrice : discountValue;
     }
   }
}

class ProviderDiscount {
  final String id;
  final String serviceId;
  final String providerId;
  final String? promoCode;
  final String? discountType; // 'percentage' or 'fixed_amount'
  final double? discountValue;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isActive;

  ProviderDiscount({
    required this.id,
    required this.serviceId,
    required this.providerId,
    this.promoCode,
    this.discountType,
    this.discountValue,
this.startDate,
     this.endDate,
     this.isActive = true,
   });

  // Check if discount is currently valid
  bool get isValid {
    if (!isActive) return false;
    if (discountType == null || discountValue == null) return false;
    if (discountValue! <= 0) return false;

    // Use UTC to match Supabase query conventions
    final now = DateTime.now().toUtc();
    if (startDate != null && now.isBefore(startDate!)) return false;
    if (endDate != null && now.isAfter(endDate!)) return false;

    return true;
  }

  // Get the discount amount from a given base price
  double getDiscountAmount(double basePrice) {
    if (!isValid) return 0.0;
    if (discountType == 'percentage') {
      return basePrice * discountValue! / 100;
    } else {
      return discountValue! > basePrice ? basePrice : discountValue!;
    }
  }

  // Calculate discounted price
  double calculateDiscountedPrice(double basePrice) {
    if (!isValid) return basePrice;
    if (discountType == 'percentage') {
      return basePrice - (basePrice * discountValue! / 100);
    } else {
      final discounted = basePrice - discountValue!;
      return discounted < 0 ? 0 : discounted;
    }
  }
}

class Review {
  final String id;
  final String bookingId;
  final String userId;
  final String providerId;
  final double rating;
  final String comment;
  final DateTime createdAt;

  Review({
    required this.id,
    required this.bookingId,
    required this.userId,
    required this.providerId,
    required this.rating,
    required this.comment,
    required this.createdAt,
  });
}

class ServiceRatingSummary {
  final double averageRating;
  final int reviewCount;

  const ServiceRatingSummary({
    this.averageRating = 0.0,
    this.reviewCount = 0,
  });

  ServiceRatingSummary copyWith({
    double? averageRating,
    int? reviewCount,
  }) {
    return ServiceRatingSummary(
      averageRating: averageRating ?? this.averageRating,
      reviewCount: reviewCount ?? this.reviewCount,
    );
  }
}

class ServiceAddon {
  final String id;
  final String serviceId;
  final String title;
  final String? description;
  final double price;
  final String currency;
  final bool isRequired;
  final bool isActive;
  final String? imageUrl;

  ServiceAddon({
    required this.id,
    required this.serviceId,
    required this.title,
    this.description,
    required this.price,
    required this.currency,
    required this.isRequired,
    required this.isActive,
    this.imageUrl,
  });
}

class BookingAddon {
  final String id;
  final String bookingId;
  final String addonId;
  final int quantity;
  final double addonPrice;

  BookingAddon({
    required this.id,
    required this.bookingId,
    required this.addonId,
    required this.quantity,
    required this.addonPrice,
  });
}

class BookingAddonSelection {
  final ServiceAddon addon;
  final int quantity;
  final bool isSelected;

  BookingAddonSelection({
    required this.addon,
    this.quantity = 1,
    this.isSelected = false,
  });

  BookingAddonSelection copyWith({
    ServiceAddon? addon,
    int? quantity,
    bool? isSelected,
  }) {
    return BookingAddonSelection(
      addon: addon ?? this.addon,
      quantity: quantity ?? this.quantity,
      isSelected: isSelected ?? this.isSelected,
    );
  }

  double get totalPrice => addon.price * quantity;
}

class Product {
  final String id;
  final String name;
  final String? categoryId;
  final String description;
  final String ingredients;
  final String usageInstructions;
  final String imageUrl;
  final List<String> imageUrls;
  final double price;
  final double originalPrice;
  final int stockQuantity;
  final bool isActive;
  final String country;
  final String currency;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool isDiscountActive;
  final String? discountType;
  final double? discountValue;
  final String? promoCode;
  final DateTime? startDate;
  final DateTime? endDate;

  Product({
    required this.id,
    required this.name,
    this.categoryId,
    this.description = '',
    this.ingredients = '',
    this.usageInstructions = '',
    this.imageUrl = '',
    this.imageUrls = const [],
    required this.price,
    this.originalPrice = 0,
    required this.stockQuantity,
    this.isActive = true,
    this.country = 'RW',
    this.currency = 'RWF',
    this.createdAt,
    this.updatedAt,
    this.isDiscountActive = false,
    this.discountType,
    this.discountValue,
    this.promoCode,
    this.startDate,
    this.endDate,
  });

  bool get isInStock => stockQuantity > 0;
  double get discountPercentage {
    if (originalPrice <= 0 || originalPrice <= price) return 0;
    return ((originalPrice - price) / originalPrice * 100).roundToDouble();
  }

  bool get hasActivePromotion =>
      isDiscountActive &&
      promoCode != null &&
      promoCode!.trim().isNotEmpty &&
      discountType != null &&
      discountValue != null &&
      discountValue! > 0;

  double getPromoDiscountAmount(double basePrice) {
    if (!hasActivePromotion) return 0.0;
    final now = DateTime.now().toUtc();
    if (startDate != null && now.isBefore(startDate!)) return 0.0;
    if (endDate != null && now.isAfter(endDate!)) return 0.0;
    if (discountType == 'percentage') {
      return basePrice * discountValue! / 100;
    } else {
      return discountValue! > basePrice ? basePrice : discountValue!;
    }
  }

  double getPromoDiscountedPrice(double basePrice) {
    return basePrice - getPromoDiscountAmount(basePrice);
  }

  Product copyWith({
    String? id,
    String? name,
    String? categoryId,
    String? description,
    String? ingredients,
    String? usageInstructions,
    String? imageUrl,
    List<String>? imageUrls,
    double? price,
    double? originalPrice,
    int? stockQuantity,
    bool? isActive,
    String? country,
    String? currency,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isDiscountActive,
    String? discountType,
    double? discountValue,
    String? promoCode,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      categoryId: categoryId ?? this.categoryId,
      description: description ?? this.description,
      ingredients: ingredients ?? this.ingredients,
      usageInstructions: usageInstructions ?? this.usageInstructions,
      imageUrl: imageUrl ?? this.imageUrl,
      imageUrls: imageUrls ?? this.imageUrls,
      price: price ?? this.price,
      originalPrice: originalPrice ?? this.originalPrice,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      isActive: isActive ?? this.isActive,
      country: country ?? this.country,
      currency: currency ?? this.currency,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDiscountActive: isDiscountActive ?? this.isDiscountActive,
      discountType: discountType ?? this.discountType,
      discountValue: discountValue ?? this.discountValue,
      promoCode: promoCode ?? this.promoCode,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
    );
  }
}

class Notification {
  final String id;
  final String userId;
  final String title;
  final String message;
  final String type;
  final bool isRead;
  final String? bookingId;
  final String? orderId;
  final Map<String, dynamic>? data;
  final DateTime createdAt;
  final DateTime? updatedAt;

  Notification({
    required this.id,
    required this.userId,
    required this.title,
    required this.message,
    required this.type,
    required this.isRead,
    this.bookingId,
    this.orderId,
    this.data,
    required this.createdAt,
    this.updatedAt,
  });

  factory Notification.fromJson(Map<String, dynamic> json) {
    return Notification(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      title: json['title'] as String,
      message: json['message'] as String,
      type: json['type'] as String,
      isRead: json['is_read'] as bool? ?? false,
      bookingId: json['booking_id'] as String?,
      orderId: json['order_id'] as String?,
      data: json['data'] as Map<String, dynamic>?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: json['updated_at'] != null ? DateTime.parse(json['updated_at'] as String) : null,
    );
  }

  Notification copyWith({
    String? id,
    String? userId,
    String? title,
    String? message,
    String? type,
    bool? isRead,
    String? bookingId,
    String? orderId,
    Map<String, dynamic>? data,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Notification(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      title: title ?? this.title,
      message: message ?? this.message,
      type: type ?? this.type,
      isRead: isRead ?? this.isRead,
      bookingId: bookingId ?? this.bookingId,
      orderId: orderId ?? this.orderId,
      data: data ?? this.data,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class ProductOrderItem {
  final String id;
  final String orderId;
  final String productId;
  final String productName;
  final String productImageUrl;
  final int quantity;
  final double unitPrice;
  final double subtotal;

  ProductOrderItem({
    required this.id,
    required this.orderId,
    required this.productId,
    this.productName = '',
    this.productImageUrl = '',
    required this.quantity,
    required this.unitPrice,
    required this.subtotal,
  });
}

class ProductOrder {
  final String id;
  final String userId;
  final String orderNumber;
  final double totalAmount;
  final String currency;
  final String country;
  final String paymentMethod;
  final String paymentStatus;
  final String status;
  final List<ProductOrderItem> items;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? userFullName;
  final String? userEmail;
  final String? appliedPromoCode;
  final double discountAmount;
  final double subtotal;

  ProductOrder({
    required this.id,
    required this.userId,
    this.orderNumber = '',
    required this.totalAmount,
    this.currency = 'RWF',
    this.country = 'RW',
    this.paymentMethod = 'mobile_money',
    this.paymentStatus = 'pending',
    this.status = 'pending',
    required this.items,
    required this.createdAt,
    required this.updatedAt,
    this.userFullName,
    this.userEmail,
    this.appliedPromoCode,
    this.discountAmount = 0,
    this.subtotal = 0,
  });
}

enum ProductOrderStatus {
  pending,
  paid,
  processing,
  shipped,
  delivered,
  cancelled,
  refunded;

  String get label {
    switch (this) {
      case ProductOrderStatus.pending:
        return 'Pending';
      case ProductOrderStatus.paid:
        return 'Paid';
      case ProductOrderStatus.processing:
        return 'Processing';
      case ProductOrderStatus.shipped:
        return 'Shipped';
      case ProductOrderStatus.delivered:
        return 'Delivered';
      case ProductOrderStatus.cancelled:
        return 'Cancelled';
      case ProductOrderStatus.refunded:
        return 'Refunded';
    }
  }
}