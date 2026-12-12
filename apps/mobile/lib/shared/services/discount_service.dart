import '../models/models.dart';

/// Service discount calculation utilities.
/// These operate on service_provider_services discounts only.

class ServiceDiscountCalculator {
  /// Calculate the final price after applying a provider/service discount
  static double calculateDiscountedPrice(double originalPrice, ProviderDiscount discount) {
    if (!discount.isValid) return originalPrice;

    final value = discount.discountValue ?? 0;
    if (discount.discountType == 'percentage') {
      return originalPrice - (originalPrice * value / 100);
    } else {
      // fixed_amount
      final discounted = originalPrice - value;
      return discounted < 0 ? 0 : discounted;
    }
  }

  /// Get the discount amount from original price
  static double getDiscountAmount(double originalPrice, ProviderDiscount discount) {
    if (!discount.isValid) return 0.0;

    final value = discount.discountValue ?? 0;
    if (discount.discountType == 'percentage') {
      return originalPrice * value / 100;
    } else {
      return value > originalPrice ? originalPrice : value;
    }
  }
}

/// Promo code validation and application.
/// These operate on the promotions table only.

class PromoCodeService {
  /// Validate a promo code against a list of active promotions.
  /// Returns the matching promotion if valid, null otherwise.
  static Promotion? validatePromoCode({
    required String promoCode,
    required List<Promotion> activePromotions,
    String? serviceId,
  }) {
    if (promoCode.trim().isEmpty) return null;

    for (final promotion in activePromotions) {
      if (promotion.promoCode == null || promotion.promoCode!.isEmpty) continue;
      if (promotion.promoCode!.toLowerCase() != promoCode.trim().toLowerCase()) continue;
      if (!promotion.isValid) continue;

      // If a serviceId is provided, check if the promotion applies to it
      if (serviceId != null && !promotion.appliesToService(serviceId)) continue;

      return promotion;
    }

    return null;
  }

  /// Calculate the discounted price after applying a promo code to a base price.
  /// The promo discount is applied ON TOP of any existing service discount.
  static double applyPromoCode(double basePrice, Promotion promotion) {
    if (!promotion.isValid) return basePrice;
    return promotion.calculateDiscountedPrice(basePrice);
  }

  /// Get the discount amount for a promo code on a given base price.
  static double getPromoDiscountAmount(double basePrice, Promotion promotion) {
    if (!promotion.isValid) return 0.0;
    return promotion.getDiscountAmount(basePrice);
  }
}

/// Promo code validation.
/// These operate on the promotions table only.