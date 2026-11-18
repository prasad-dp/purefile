import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/monetization/billing_service.dart';
import 'package:purefile/core/monetization/pro_limits.dart';
import 'package:purefile/core/monetization/pro_pricing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PfProLimits', () {
    test('resolves free tier limits correctly', () {
      expect(PfProLimits.maxFileBytes(isPro: false), 50 * 1024 * 1024);
      expect(PfProLimits.maxBatchFiles(isPro: false), 30);
      expect(PfProLimits.maxBatchBytes(isPro: false), 100 * 1024 * 1024);
      expect(PfProLimits.dpiPresets(isPro: false), [1.0, 2.0]);
      expect(PfProLimits.maxSavedSignatures(isPro: false), 1);
    });

    test('resolves Pro tier limits correctly', () {
      expect(PfProLimits.maxFileBytes(isPro: true), 500 * 1024 * 1024);
      expect(PfProLimits.maxBatchFiles(isPro: true), 100);
      expect(PfProLimits.maxBatchBytes(isPro: true), 500 * 1024 * 1024);
      expect(PfProLimits.dpiPresets(isPro: true), [1.0, 2.0, 3.0, 4.0]);
      expect(PfProLimits.maxSavedSignatures(isPro: true), 999);
    });
  });

  group('BillingService', () {
    late SharedPreferences prefs;
    late BillingService billing;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      billing = BillingService(prefs: prefs);
      await billing.initialize();
    });

    tearDown(() {
      billing.dispose();
    });

    test('starts as not pro by default', () {
      expect(billing.isPro, isFalse);
    });

    test('populates product options including lifetime and annual', () {
      expect(billing.products, isNotEmpty);
      final productIds = billing.products.map((p) => p.id).toList();
      expect(productIds, contains(PfProductIds.lifetime));
      expect(productIds, contains(PfProductIds.annual));
      expect(productIds, contains(PfProductIds.monthly));
    });

    test('setProStatus updates entitlement and stream', () async {
      final statuses = <bool>[];
      final sub = billing.proStatusStream.listen(statuses.add);

      await billing.setProStatus(true);
      expect(billing.isPro, isTrue);
      expect(prefs.getBool(BillingService.prefKeyIsPro), isTrue);

      await billing.setProStatus(false);
      expect(billing.isPro, isFalse);

      await pumpEventQueue();
      await sub.cancel();
      expect(statuses, contains(true));
      expect(statuses, contains(false));
    });

    test('detects India locale correctly', () {
      expect(BillingService.isIndiaLocale('en_IN'), isTrue);
      expect(BillingService.isIndiaLocale('hi_IN'), isTrue);
      expect(BillingService.isIndiaLocale('en_US'), isFalse);
      expect(BillingService.isIndiaLocale('en_GB'), isFalse);
    });
  });

  group('ProPricing PPP and Discount Math', () {
    test('India (INR) plans match requested prices and offer discounts', () {
      final plans = ProPricing.getFallbackProducts('en_IN');
      expect(plans.length, 3);

      final lifetime = plans.firstWhere((p) => p.id == PfProductIds.lifetime);
      expect(lifetime.price, '₹399');
      expect(lifetime.originalPrice, '₹799');
      expect(lifetime.discountBadge, '50% OFF');
      expect(lifetime.isPopular, isTrue);

      final annual = plans.firstWhere((p) => p.id == PfProductIds.annual);
      expect(annual.price, '₹149/yr');
      expect(annual.originalPrice, '₹349');
      expect(annual.discountBadge, '57% OFF');
      expect(annual.periodNote, contains('₹12.4/mo'));

      final monthly = plans.firstWhere((p) => p.id == PfProductIds.monthly);
      expect(monthly.price, '₹29/mo');
      expect(monthly.originalPrice, '₹59');
      expect(monthly.discountBadge, '51% OFF');
    });

    test('US & Global (\$) plans enforce maximum \$5 cap and high discounts', () {
      final plans = ProPricing.getFallbackProducts('en_US');
      expect(plans.length, 3);

      final lifetime = plans.firstWhere((p) => p.id == PfProductIds.lifetime);
      expect(lifetime.price, '\$4.99');
      expect(lifetime.originalPrice, '\$9.99');
      expect(lifetime.discountBadge, '50% OFF');

      final annual = plans.firstWhere((p) => p.id == PfProductIds.annual);
      expect(annual.price, '\$2.99/yr');
      expect(annual.originalPrice, '\$5.99');
      expect(annual.discountBadge, '50% OFF');
      expect(annual.periodNote, contains('\$0.25/mo'));

      final monthly = plans.firstWhere((p) => p.id == PfProductIds.monthly);
      expect(monthly.price, '\$0.99/mo');
      expect(monthly.originalPrice, '\$1.99');
      expect(monthly.discountBadge, '50% OFF');
    });

    test('Eurozone and UK plans have correct currencies and discounts under \$5', () {
      final ukPlans = ProPricing.getFallbackProducts('en_GB');
      expect(ukPlans.firstWhere((p) => p.id == PfProductIds.lifetime).price, '£3.99');
      expect(ukPlans.firstWhere((p) => p.id == PfProductIds.annual).price, '£2.49/yr');
      expect(ukPlans.firstWhere((p) => p.id == PfProductIds.monthly).price, '£0.89/mo');

      final dePlans = ProPricing.getFallbackProducts('de_DE');
      expect(dePlans.firstWhere((p) => p.id == PfProductIds.lifetime).price, '€4.99');
      expect(dePlans.firstWhere((p) => p.id == PfProductIds.annual).price, '€2.99/yr');
      expect(dePlans.firstWhere((p) => p.id == PfProductIds.monthly).price, '€0.99/mo');
    });

    test('Emerging markets (Brazil, Indonesia, Japan) have calibrated PPP plans', () {
      final brPlans = ProPricing.getFallbackProducts('pt_BR');
      expect(brPlans.firstWhere((p) => p.id == PfProductIds.lifetime).price, 'R\$24.90');

      final idPlans = ProPricing.getFallbackProducts('id_ID');
      expect(idPlans.firstWhere((p) => p.id == PfProductIds.lifetime).price, 'Rp 75.000');

      final jpPlans = ProPricing.getFallbackProducts('ja_JP');
      expect(jpPlans.firstWhere((p) => p.id == PfProductIds.lifetime).price, '¥750');
    });
  });
}
