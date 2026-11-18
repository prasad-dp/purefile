import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'billing_service.dart';

/// Configuration and display details for a Pro subscription or lifetime product.
class ProPlanConfig {
  const ProPlanConfig({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    required this.originalPrice,
    required this.discountBadge,
    required this.periodNote,
    this.isPopular = false,
  });

  final String id;
  final String title;
  final String description;
  final String price;
  final String originalPrice;
  final String discountBadge;
  final String periodNote;
  final bool isPopular;
}

/// Comprehensive Purchasing Power Parity (PPP) pricing manager.
/// Capped at a maximum of ~$5 USD across all permanent / lifetime tiers.
abstract final class ProPricing {
  static const Set<String> _eurozone = {
    'AT', 'BE', 'CY', 'EE', 'FI', 'FR', 'DE', 'GR', 'IE', 'IT',
    'LV', 'LT', 'LU', 'MT', 'NL', 'PT', 'SK', 'SI', 'ES',
  };

  /// Detects the 2-letter ISO country code from system locale or override.
  static String detectCountryCode([String? overrideLocale]) {
    try {
      final raw = (overrideLocale ?? (kIsWeb ? '' : Platform.localeName)).trim();
      if (raw.isEmpty) return 'US';
      final parts = raw.split(RegExp(r'[-_]'));
      if (parts.length >= 2) {
        final code = parts.last.toUpperCase();
        if (code.length == 2) return code;
      }
      if (raw.length == 2) return raw.toUpperCase();
      return 'US';
    } catch (_) {
      return 'US';
    }
  }

  /// Returns the country-calibrated pricing plans under Purchasing Power Parity.
  static List<PfProductItem> getFallbackProducts([String? overrideLocale]) {
    final country = detectCountryCode(overrideLocale);
    final plans = _getPlansForCountry(country);

    return plans.map((plan) {
      return PfProductItem(
        id: plan.id,
        title: plan.title,
        description: plan.description,
        price: plan.price,
        originalPrice: plan.originalPrice,
        discountBadge: plan.discountBadge,
        periodNote: plan.periodNote,
        isPopular: plan.isPopular,
      );
    }).toList();
  }

  /// Resolves strikethrough original prices and discount badges for live store products.
  static ProPlanConfig resolveForProductDetails(
    ProductDetails details, {
    List<ProductDetails> allDetails = const [],
    String? overrideLocale,
  }) {
    final isLifetime = details.id == PfProductIds.lifetime;
    final isAnnual = details.id == PfProductIds.annual;

    final country = detectCountryCode(overrideLocale);
    final countryPlans = _getPlansForCountry(country);
    final matchingFallback = countryPlans.firstWhere(
      (p) => p.id == details.id,
      orElse: () => countryPlans.first,
    );

    // Compute dynamic strikethrough and discount if rawPrice is available
    String original = matchingFallback.originalPrice;
    String badge = matchingFallback.discountBadge;
    String periodNote = matchingFallback.periodNote;

    if (details.rawPrice > 0) {
      final currency = details.currencySymbol.isNotEmpty
          ? details.currencySymbol
          : (details.currencyCode.isNotEmpty ? details.currencyCode : '');

      if (isLifetime) {
        final origVal = (details.rawPrice * 2.0).round();
        original = '$currency$origVal';
        badge = '50% OFF';
        periodNote = 'One-time payment · Never pay again';
      } else if (isAnnual) {
        // Find monthly details to calculate real yearly savings if possible
        final monthly = allDetails.firstWhere(
          (d) => d.id == PfProductIds.monthly,
          orElse: () => details,
        );

        if (monthly.id == PfProductIds.monthly && monthly.rawPrice > 0) {
          final yearlyIfMonthly = monthly.rawPrice * 12.0;
          final savedPct =
              (((yearlyIfMonthly - details.rawPrice) / yearlyIfMonthly) * 100)
                  .clamp(20, 80)
                  .round();
          original = '$currency${yearlyIfMonthly.round()}';
          badge = '$savedPct% OFF';
          final perMonth = (details.rawPrice / 12.0).toStringAsFixed(2);
          periodNote = 'Just $currency$perMonth/mo · Save $savedPct%';
        } else {
          final origVal = (details.rawPrice * 2.0).round();
          original = '$currency$origVal';
          badge = '50% OFF';
        }
      } else {
        // Monthly
        final origVal = (details.rawPrice * 2.0).round();
        original = '$currency$origVal';
        badge = '50% OFF';
        periodNote = 'Flexible monthly billing · Cancel anytime';
      }
    }

    return ProPlanConfig(
      id: details.id,
      title: isLifetime
          ? 'Lifetime Unlock'
          : isAnnual
              ? 'Annual Plan'
              : 'Monthly Plan',
      description: isLifetime
          ? 'Pay once, own PureFile Pro forever · All features'
          : isAnnual
              ? 'Best value: 12 months with 3-day free trial'
              : 'Flexible monthly billing · Cancel anytime',
      price: details.price,
      originalPrice: original,
      discountBadge: badge,
      periodNote: periodNote,
      isPopular: isLifetime,
    );
  }

  static List<ProPlanConfig> _getPlansForCountry(String country) {
    if (country == 'IN') {
      // India (INR): ₹29/mo, ₹149/yr (57% off vs monthly), ₹399 Lifetime (50% off)
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pay once, own PureFile Pro forever · All features',
          price: '₹399',
          originalPrice: '₹799',
          discountBadge: '50% OFF',
          periodNote: '🔥 One-time payment · Never pay again',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Just ₹12.4/month · Billed annually with 3-day trial',
          price: '₹149/yr',
          originalPrice: '₹349',
          discountBadge: '57% OFF',
          periodNote: '⚡ ₹12.4/mo · Save 57% vs monthly',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Flexible monthly billing · Cancel anytime',
          price: '₹29/mo',
          originalPrice: '₹59',
          discountBadge: '51% OFF',
          periodNote: 'Billed monthly · Cancel anytime',
          isPopular: false,
        ),
      ];
    }

    if (country == 'GB') {
      // United Kingdom (GBP): £0.89/mo, £2.49/yr, £3.99 Lifetime (under $5)
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pay once, own PureFile Pro forever · All features',
          price: '£3.99',
          originalPrice: '£7.99',
          discountBadge: '50% OFF',
          periodNote: '🔥 One-time payment · Never pay again',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Just £0.20/month · Billed annually with 3-day trial',
          price: '£2.49/yr',
          originalPrice: '£4.99',
          discountBadge: '50% OFF',
          periodNote: '⚡ £0.20/mo · Save 76% vs monthly',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Flexible monthly billing · Cancel anytime',
          price: '£0.89/mo',
          originalPrice: '£1.79',
          discountBadge: '50% OFF',
          periodNote: 'Billed monthly · Cancel anytime',
          isPopular: false,
        ),
      ];
    }

    if (_eurozone.contains(country)) {
      // Eurozone (EUR): €0.99/mo, €2.99/yr, €4.99 Lifetime (maximum €5)
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pay once, own PureFile Pro forever · All features',
          price: '€4.99',
          originalPrice: '€9.99',
          discountBadge: '50% OFF',
          periodNote: '🔥 One-time payment · Never pay again',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Just €0.25/month · Billed annually with 3-day trial',
          price: '€2.99/yr',
          originalPrice: '€5.99',
          discountBadge: '50% OFF',
          periodNote: '⚡ €0.25/mo · Save 75% vs monthly',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Flexible monthly billing · Cancel anytime',
          price: '€0.99/mo',
          originalPrice: '€1.99',
          discountBadge: '50% OFF',
          periodNote: 'Billed monthly · Cancel anytime',
          isPopular: false,
        ),
      ];
    }

    if (country == 'CA') {
      // Canada (CAD): C$1.29/mo, C$3.99/yr, C$6.49 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pay once, own PureFile Pro forever · All features',
          price: 'C\$6.49',
          originalPrice: 'C\$12.99',
          discountBadge: '50% OFF',
          periodNote: '🔥 One-time payment · Never pay again',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Just C\$0.33/month · Billed annually with 3-day trial',
          price: 'C\$3.99/yr',
          originalPrice: 'C\$7.99',
          discountBadge: '50% OFF',
          periodNote: '⚡ C\$0.33/mo · Save 74% vs monthly',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Flexible monthly billing · Cancel anytime',
          price: 'C\$1.29/mo',
          originalPrice: 'C\$2.49',
          discountBadge: '48% OFF',
          periodNote: 'Billed monthly · Cancel anytime',
          isPopular: false,
        ),
      ];
    }

    if (country == 'AU' || country == 'NZ') {
      // Australia (AUD): A$1.49/mo, A$4.49/yr, A$6.99 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pay once, own PureFile Pro forever · All features',
          price: 'A\$6.99',
          originalPrice: 'A\$13.99',
          discountBadge: '50% OFF',
          periodNote: '🔥 One-time payment · Never pay again',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Just A\$0.37/month · Billed annually with 3-day trial',
          price: 'A\$4.49/yr',
          originalPrice: 'A\$8.99',
          discountBadge: '50% OFF',
          periodNote: '⚡ A\$0.37/mo · Save 75% vs monthly',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Flexible monthly billing · Cancel anytime',
          price: 'A\$1.49/mo',
          originalPrice: 'A\$2.99',
          discountBadge: '50% OFF',
          periodNote: 'Billed monthly · Cancel anytime',
          isPopular: false,
        ),
      ];
    }

    if (country == 'BR') {
      // Brazil (BRL): R$3.90/mo, R$14.90/yr, R$24.90 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pague uma vez, tenha o PureFile Pro para sempre',
          price: 'R\$24.90',
          originalPrice: 'R\$49.90',
          discountBadge: '50% OFF',
          periodNote: '🔥 Pagamento único · Vitalício',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Apenas R\$1,24/mês · Cobrado anualmente com 3 dias grátis',
          price: 'R\$14.90/ano',
          originalPrice: 'R\$29.90',
          discountBadge: '50% OFF',
          periodNote: '⚡ R\$1,24/mês · Economize 68%',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Cobrança mensal flexível · Cancele quando quiser',
          price: 'R\$3.90/mês',
          originalPrice: 'R\$7.90',
          discountBadge: '50% OFF',
          periodNote: 'Cobrado mensalmente',
          isPopular: false,
        ),
      ];
    }

    if (country == 'MX') {
      // Mexico (MXN): $15/mo, $59/yr, $99 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Paga una vez, obtén PureFile Pro para siempre',
          price: '\$99',
          originalPrice: '\$199',
          discountBadge: '50% OFF',
          periodNote: '🔥 Pago único · De por vida',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Solo \$4.9/mes · Facturación anual con 3 días gratis',
          price: '\$59/año',
          originalPrice: '\$119',
          discountBadge: '50% OFF',
          periodNote: '⚡ \$4.9/mes · Ahorra 67%',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Facturación mensual flexible · Cancela cuando quieras',
          price: '\$15/mes',
          originalPrice: '\$29',
          discountBadge: '48% OFF',
          periodNote: 'Cobrado mensualmente',
          isPopular: false,
        ),
      ];
    }

    if (country == 'ID') {
      // Indonesia (IDR): Rp 12.000/mo, Rp 45.000/yr, Rp 75.000 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Bayar sekali, miliki PureFile Pro selamanya',
          price: 'Rp 75.000',
          originalPrice: 'Rp 150.000',
          discountBadge: '50% OFF',
          periodNote: '🔥 Sekali bayar · Selamanya',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Hanya Rp 3.750/bulan · Ditagih tahunan',
          price: 'Rp 45.000/thn',
          originalPrice: 'Rp 90.000',
          discountBadge: '50% OFF',
          periodNote: '⚡ Hemat 68% vs bulanan',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Penagihan bulanan fleksibel · Batalkan kapan saja',
          price: 'Rp 12.000/bln',
          originalPrice: 'Rp 24.000',
          discountBadge: '50% OFF',
          periodNote: 'Ditagih bulanan',
          isPopular: false,
        ),
      ];
    }

    if (country == 'PH') {
      // Philippines (PHP): ₱39/mo, ₱149/yr, ₱249 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pay once, own PureFile Pro forever · All features',
          price: '₱249',
          originalPrice: '₱499',
          discountBadge: '50% OFF',
          periodNote: '🔥 One-time payment · Never pay again',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Just ₱12.4/month · Billed annually with 3-day trial',
          price: '₱149/yr',
          originalPrice: '₱299',
          discountBadge: '50% OFF',
          periodNote: '⚡ ₱12.4/mo · Save 68% vs monthly',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Flexible monthly billing · Cancel anytime',
          price: '₱39/mo',
          originalPrice: '₱79',
          discountBadge: '50% OFF',
          periodNote: 'Billed monthly · Cancel anytime',
          isPopular: false,
        ),
      ];
    }

    if (country == 'JP') {
      // Japan (JPY): ¥140/mo, ¥450/yr, ¥750 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: '買い切りでPureFile Proを永久利用 · 全機能解放',
          price: '¥750',
          originalPrice: '¥1,500',
          discountBadge: '50% OFF',
          periodNote: '🔥 一括払い · 永久ライセンス',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: '月額わずか¥37 · 年間プラン（3日間無料体験付き）',
          price: '¥450/年',
          originalPrice: '¥900',
          discountBadge: '50% OFF',
          periodNote: '⚡ 月額¥37 · 73%お得',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: '柔軟な月額プラン · いつでも解約可能',
          price: '¥140/月',
          originalPrice: '¥280',
          discountBadge: '50% OFF',
          periodNote: '月額課金',
          isPopular: false,
        ),
      ];
    }

    if (country == 'PK') {
      // Pakistan (PKR): Rs 99/mo, Rs 449/yr, Rs 899 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pay once, own PureFile Pro forever · All features',
          price: 'Rs 899',
          originalPrice: 'Rs 1,799',
          discountBadge: '50% OFF',
          periodNote: '🔥 One-time payment · Never pay again',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Just Rs 37/month · Billed annually',
          price: 'Rs 449/yr',
          originalPrice: 'Rs 899',
          discountBadge: '50% OFF',
          periodNote: '⚡ Rs 37/mo · Save 62% vs monthly',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Flexible monthly billing · Cancel anytime',
          price: 'Rs 99/mo',
          originalPrice: 'Rs 199',
          discountBadge: '50% OFF',
          periodNote: 'Billed monthly · Cancel anytime',
          isPopular: false,
        ),
      ];
    }

    if (country == 'NG') {
      // Nigeria (NGN): ₦790/mo, ₦2,900/yr, ₦6,900 Lifetime
      return const [
        ProPlanConfig(
          id: PfProductIds.lifetime,
          title: 'Lifetime Unlock',
          description: 'Pay once, own PureFile Pro forever · All features',
          price: '₦6,900',
          originalPrice: '₦13,900',
          discountBadge: '50% OFF',
          periodNote: '🔥 One-time payment · Never pay again',
          isPopular: true,
        ),
        ProPlanConfig(
          id: PfProductIds.annual,
          title: 'Annual Plan',
          description: 'Just ₦241/month · Billed annually',
          price: '₦2,900/yr',
          originalPrice: '₦5,900',
          discountBadge: '50% OFF',
          periodNote: '⚡ ₦241/mo · Save 69% vs monthly',
          isPopular: false,
        ),
        ProPlanConfig(
          id: PfProductIds.monthly,
          title: 'Monthly Plan',
          description: 'Flexible monthly billing · Cancel anytime',
          price: '₦790/mo',
          originalPrice: '₦1,590',
          discountBadge: '50% OFF',
          periodNote: 'Billed monthly · Cancel anytime',
          isPopular: false,
        ),
      ];
    }

    // Default Tier-1 / United States (USD): Maximum $5!
    // $0.99/mo, $2.99/yr (just $0.25/mo), $4.99 Lifetime (MAXIMUM $5)
    return const [
      ProPlanConfig(
        id: PfProductIds.lifetime,
        title: 'Lifetime Unlock',
        description: 'Pay once, own PureFile Pro forever · All features',
        price: '\$4.99',
        originalPrice: '\$9.99',
        discountBadge: '50% OFF',
        periodNote: '🔥 One-time payment · Never pay again',
        isPopular: true,
      ),
      ProPlanConfig(
        id: PfProductIds.annual,
        title: 'Annual Plan',
        description: 'Just \$0.25/month · Billed annually with 3-day trial',
        price: '\$2.99/yr',
        originalPrice: '\$5.99',
        discountBadge: '50% OFF',
        periodNote: '⚡ \$0.25/mo · Save 75% vs monthly',
        isPopular: false,
      ),
      ProPlanConfig(
        id: PfProductIds.monthly,
        title: 'Monthly Plan',
        description: 'Flexible monthly billing · Cancel anytime',
        price: '\$0.99/mo',
        originalPrice: '\$1.99',
        discountBadge: '50% OFF',
        periodNote: 'Billed monthly · Cancel anytime',
        isPopular: false,
      ),
    ];
  }
}
