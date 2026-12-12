import '../models/models.dart';
// ─────────────────────────────────────────────────────────────────────────────
// BestDiscountResult — single source of truth for "which discount won"
// ─────────────────────────────────────────────────────────────────────────────

class BestDiscountResult {
  final double originalPrice;
  final double finalPrice;
  final double savings;

  /// 'provider', 'promo', or 'none'
  final String appliedSource;

  /// 'percentage' or 'fixed_amount'
  final String? discountType;

  /// The raw discount value (e.g. 15 for 15 %, or 3000 for RWF 3 000 off)
  final double? discountValue;

  /// Non-nullable promo code — always populated with a sensible fallback
  /// when promo wins so the UI can display it without null checks.
  final String promoCodeUsed;

  /// Whether any discount was applied at all.
  bool get hasDiscount => savings > 0;
  bool get hasProviderDiscount => appliedSource == 'provider';
  bool get hasPromoDiscount => appliedSource == 'promo';

  /// Label used for discount rows in a price breakdown.
  String get discountRowLabel {
    switch (appliedSource) {
      case 'provider':
        return 'Provider Discount';
      case 'promo':
        return 'Promo Code ($promoCodeUsed)';
      default:
        return '';
    }
  }

  /// Short helper message shown when applying a promo.
  String get helperMessage {
    switch (appliedSource) {
      case 'provider':
        return 'You already have the best available offer.';
      case 'promo':
        return 'You saved more with $promoCodeUsed.';
      default:
        return 'No discount available.';
    }
  }

  const BestDiscountResult({
    required this.originalPrice,
    required this.finalPrice,
    required this.savings,
    required this.appliedSource,
    this.discountType,
    this.discountValue,
    this.promoCodeUsed = '',
  });

  // ── named factories ──────────────────────────────────────────────────

  factory BestDiscountResult.none(double originalPrice) => BestDiscountResult(
        originalPrice: originalPrice,
        finalPrice: originalPrice,
        savings: 0.0,
        appliedSource: 'none',
        promoCodeUsed: '',
      );

  factory BestDiscountResult.providerWins({
    required double originalPrice,
    required double finalPrice,
    required double savings,
    String? discountType,
    double? discountValue,
  }) =>
      BestDiscountResult(
        originalPrice: originalPrice,
        finalPrice: finalPrice,
        savings: savings,
        appliedSource: 'provider',
        discountType: discountType,
        discountValue: discountValue,
        promoCodeUsed: '',
      );

  factory BestDiscountResult.promoWins({
    required double originalPrice,
    required double finalPrice,
    required double savings,
    required String promoCode,
    String? discountType,
    double? discountValue,
  }) =>
      BestDiscountResult(
        originalPrice: originalPrice,
        finalPrice: finalPrice,
        savings: savings,
        appliedSource: 'promo',
        discountType: discountType,
        discountValue: discountValue,
        promoCodeUsed: promoCode,
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// _ComparableDiscount — adapter so the resolver can compare a ProviderDiscount
// stub (from the booking-notifier) without needing a full Promotion object.
// ─────────────────────────────────────────────────────────────────────────────

/// Lightweight discount view that the resolver can compare side-by-side with a
/// [ProviderService] provider discount.  Built from a `ProviderDiscount` stub
/// that the booking flow stores in `BookingState.promoDiscount`.
///
/// Key design decisions:
/// - `.savings` always represents absolute saved dollars (never a fraction)
/// - `.discountFraction` is 0–1 (e.g. 15 % → 0.15), computed lazily
/// - `label` / `promoCode` are safe non-null strings, never exposed to UI as null
class _ComparableDiscount {
  final ProviderDiscount _stub;
  final double originalPrice;

  _ComparableDiscount({
    required ProviderDiscount stub,
    required this.originalPrice,
  }) : _stub = stub;

  /// Whether this discount should participate in the winner comparison.
  bool get isValid {
    if (!_stub.isActive) return false;
    if (_stub.discountValue == null || _stub.discountValue! <= 0) return false;
    if (savings <= 0) return false;
    return true;
  }

  /// Absolute saved dollars against [originalPrice].
  ///
  /// Stored value meaning:
  ///  - `fixed_amount`  → discountValue IS the saved-dollar amount directly
  ///  - `percentage`    → discountValue IS the saved-dollar amount
  ///                       (= originalPrice × fraction)
  double get savings => _stub.discountValue!.clamp(0.0, originalPrice);

  /// Discount expressed as a 0–1 fraction (used when we need the ratio).
  double get discountFraction =>
      (savings / originalPrice).clamp(0.0, 1.0);

  /// Human-readable label, never null.
  String get label => 'Promo Code (${_stub.promoCode ?? "PROMO"})';

  /// The promo code, never null — falls back to 'PROMO'.
  String get promoCode => (_stub.promoCode?.trim().isNotEmpty ?? false)
      ? _stub.promoCode!.trim()
      : 'PROMO';

  String? get discountType => _stub.discountType;
  double? get discountValue => _stub.discountValue;
}

// ─────────────────────────────────────────────────────────────────────────────
// BestDiscountResolver — "best savings wins, never both"
// ─────────────────────────────────────────────────────────────────────────────

class BestDiscountResolver {
  // ── Public API ──────────────────────────────────────────────────────────

  /// Compares the provider discount from [providerService] against a Supabase
  /// [Promotion] and returns the single best result.
  ///
  /// Use this when you have a live `Promotion` object (e.g. from the
  /// promotions provider / promotion carousel).
  static BestDiscountResult resolveBestDiscount({
    required double originalPrice,
    required ProviderService providerService,
    Promotion? promoPromotion,
    double addonTotal = 0.0,
  }) {
    final promo = promoPromotion != null && promoPromotion.isValid
        ? _ComparablePromo(promoPromotion, originalPrice)
        : null;
    return _compare(
      originalPrice: originalPrice,
      providerService: providerService,
      promo: promo,
      addonTotal: addonTotal,
    );
  }

  /// Compares the provider discount from [providerService] against a booking-
  /// flow `ProviderDiscount` stub (stored in `BookingState.promoDiscount`) and
  /// returns the single best result.
  ///
  /// Use this in the booking summary / payment screens where only the stub is
  /// available (the full `Promotion` was not re-hydrated from Supabase).
  static BestDiscountResult resolveBestDiscountFromStub({
    required double originalPrice,
    required ProviderService providerService,
    ProviderDiscount? promoStub,
    double addonTotal = 0.0,
  }) {
    final promo = promoStub != null && promoStub.isValid
        ? _ComparableDiscount(stub: promoStub, originalPrice: originalPrice)
        : null;
    return _compare(
      originalPrice: originalPrice,
      providerService: providerService,
      promo: promo,
      addonTotal: addonTotal,
    );
  }

  // ── Private implementation ─────────────────────────────────────────────

  /// Core comparison logic — shared by both public entry points.
  /// [promo] param is `dynamic` so it can be `_ComparableDiscount` (stub path) or
  /// `_ComparablePromo` (live Promotion path) without a shared base class.
  static BestDiscountResult _compare({
    required double originalPrice,
    required ProviderService providerService,
    dynamic promo,
    required double addonTotal,
  }) {

    // ── Compute provider savings ────────────────────────────────────────────
    final providerFinal = providerService.finalPrice;
    final providerSavings = providerFinal < originalPrice
        ? (originalPrice - providerFinal).clamp(0.0, double.infinity)
        : 0.0;

    // ── Compute promo savings ───────────────────────────────────────────────
    final promoSavings = promo != null ? (promo as dynamic).savings : 0.0;

    // ── No actual savings ──────────────────────────────────────────────────
    if (providerSavings == 0 && promoSavings == 0) {
      return BestDiscountResult.none(originalPrice + addonTotal);
    }

    // ── Tie-break: equal savings → prefer provider discount ─────────────────
    if ((providerSavings - promoSavings).abs() < 0.01) {
      return BestDiscountResult.providerWins(
        originalPrice: originalPrice,
        finalPrice: providerFinal + addonTotal,
        savings: providerSavings,
        discountType: providerService.discountType,
        discountValue: providerService.discountValue,
      );
    }

    // ── Promo wins ──────────────────────────────────────────────────────────
    if (promoSavings > providerSavings) {
      final promoPrice =
          (originalPrice - promoSavings).clamp(0.0, double.infinity);
      return BestDiscountResult.promoWins(
        originalPrice: originalPrice,
        finalPrice: promoPrice + addonTotal,
        savings: promoSavings,
        promoCode: promo!.promoCode,
        discountType: promo.discountType,
        discountValue: promo.discountValue,
      );
    }

    // ── Provider wins ───────────────────────────────────────────────────────
    return BestDiscountResult.providerWins(
      originalPrice: originalPrice,
      finalPrice: providerFinal + addonTotal,
      savings: providerSavings,
      discountType: providerService.discountType,
      discountValue: providerService.discountValue,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _ComparablePromo — thin adapter wrapping a Supabase Promotion so the
// resolver can work with it uniformly alongside _ComparableDiscount (stub).
// ─────────────────────────────────────────────────────────────────────────────

class _ComparablePromo {
  _ComparablePromo(this._promo, this._originalPrice);

  final Promotion _promo;
  final double _originalPrice;

  bool get isValid {
    if (!_promo.isActive) return false;
    if (_promo.promoCode == null || _promo.promoCode!.trim().isEmpty) return false;
    final now = DateTime.now().toUtc();
    if (_promo.startDate != null && now.isBefore(_promo.startDate!)) return false;
    if (_promo.endDate != null && now.isAfter(_promo.endDate!)) return false;
    return true;
  }

  /// Absolute saved dollars against [_originalPrice].
  double get savings =>
      _promo.getDiscountAmount(_originalPrice).clamp(0.0, _originalPrice);

  String get label => 'Promo Code (${_promo.promoCode ?? "PROMO"})';

  String get promoCode =>
      (_promo.promoCode?.trim().isNotEmpty ?? false)
          ? _promo.promoCode!.trim()
          : 'PROMO';

  String? get discountType => _promo.discountType;
  double? get discountValue => _promo.discountValue;
}
