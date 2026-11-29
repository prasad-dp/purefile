import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pro_pricing.dart';

/// Product IDs registered in Google Play Console / Apple App Store.
abstract final class PfProductIds {
  static const String lifetime = 'purefile_pro_lifetime';
  static const String annual = 'purefile_pro_annual';
  static const String monthly = 'purefile_pro_monthly';

  static const Set<String> all = {lifetime, annual, monthly};
}

/// Normalized product display model.
class PfProductItem {
  const PfProductItem({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    this.originalPrice,
    this.discountBadge,
    this.periodNote,
    this.rawDetails,
    this.isPopular = false,
  });

  final String id;
  final String title;
  final String description;
  final String price;
  final String? originalPrice;
  final String? discountBadge;
  final String? periodNote;
  final ProductDetails? rawDetails;
  final bool isPopular;
}

/// Billing service managing In-App Purchases and Pro entitlement state.
class BillingService {
  BillingService({this.prefs, InAppPurchase? iap})
      : _isPro = prefs?.getBool(prefKeyIsPro) ?? false {
    _iap = iap;
  }

  static const String prefKeyIsPro = 'pf.monetization.is_pro';

  SharedPreferences? prefs;
  InAppPurchase? _iap;
  InAppPurchase get _store => _iap ??= InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  final _proStatusController = StreamController<bool>.broadcast();
  Stream<bool> get proStatusStream => _proStatusController.stream;

  bool _isPro;
  bool get isPro => _isPro;

  List<PfProductItem> _products = ProPricing.getFallbackProducts();
  List<PfProductItem> get products => _products;

  bool _isAvailable = false;
  bool get isAvailable => _isAvailable;

  /// Initializes billing, listens to purchase stream, and loads cached entitlement.
  Future<void> initialize() async {
    prefs ??= await SharedPreferences.getInstance();
    _isPro = prefs?.getBool(prefKeyIsPro) ?? false;
    _proStatusController.add(_isPro);

    try {
      _isAvailable = await _store.isAvailable();
      if (_isAvailable) {
        _subscription = _store.purchaseStream.listen(
          _handlePurchaseUpdates,
          onError: (Object error) {
            debugPrint('[BillingService] Purchase stream error: $error');
          },
        );
        await loadProducts();
      } else {
        _populateFallbackProducts();
      }
    } catch (e) {
      debugPrint('[BillingService] Initialization error: $e');
      _populateFallbackProducts();
    }
  }

  /// Loads registered products from store or populates fallbacks.
  Future<void> loadProducts() async {
    try {
      final response = await _store.queryProductDetails(PfProductIds.all);
      if (response.productDetails.isNotEmpty) {
        _products = response.productDetails.map((details) {
          final isLifetime = details.id == PfProductIds.lifetime;
          final config = ProPricing.resolveForProductDetails(
            details,
            allDetails: response.productDetails,
          );
          return PfProductItem(
            id: details.id,
            title: config.title,
            description: config.description,
            price: details.price,
            originalPrice: config.originalPrice,
            discountBadge: config.discountBadge,
            periodNote: config.periodNote,
            rawDetails: details,
            isPopular: isLifetime,
          );
        }).toList();

        // Sort so Lifetime is featured first
        _products.sort((a, b) {
          if (a.id == PfProductIds.lifetime) return -1;
          if (b.id == PfProductIds.lifetime) return 1;
          return 0;
        });
      } else {
        _populateFallbackProducts();
      }
    } catch (_) {
      _populateFallbackProducts();
    }
  }

  void _populateFallbackProducts([String? overrideLocale]) {
    _products = ProPricing.getFallbackProducts(overrideLocale);
  }

  /// Detects whether the current device is in the India region.
  static bool isIndiaLocale([String? overrideLocale]) {
    return ProPricing.detectCountryCode(overrideLocale) == 'IN';
  }

  /// Initiates purchase flow.
  Future<bool> purchase(PfProductItem item) async {
    if (!_isAvailable) {
      if (kDebugMode) {
        // In debug/simulator/test environments, toggle Pro directly for testing.
        await setProStatus(true);
        return true;
      }
      return false;
    }

    var target = item;
    if (target.rawDetails == null) {
      await loadProducts();
      target = _products.firstWhere(
        (p) => p.id == item.id,
        orElse: () => item,
      );
      if (target.rawDetails == null) {
        if (kDebugMode) {
          await setProStatus(true);
          return true;
        }
        return false;
      }
    }

    final purchaseParam = PurchaseParam(productDetails: target.rawDetails!);
    return await _store.buyNonConsumable(purchaseParam: purchaseParam);
  }

  /// Restores previous purchases for existing users.
  Future<void> restorePurchases() async {
    if (!_isAvailable) {
      return;
    }
    try {
      await _store.restorePurchases();
    } catch (e) {
      debugPrint('[BillingService] Restore purchases error: $e');
    }
  }

  Future<void> _handlePurchaseUpdates(List<PurchaseDetails> purchaseDetailsList) async {
    for (final purchaseDetails in purchaseDetailsList) {
      if (purchaseDetails.status == PurchaseStatus.pending) {
        // Pending transaction
      } else if (purchaseDetails.status == PurchaseStatus.error) {
        debugPrint('[BillingService] Purchase failed: ${purchaseDetails.error}');
      } else if (purchaseDetails.status == PurchaseStatus.purchased ||
          purchaseDetails.status == PurchaseStatus.restored) {
        if (PfProductIds.all.contains(purchaseDetails.productID)) {
          await setProStatus(true);
        }
        if (purchaseDetails.pendingCompletePurchase) {
          await _store.completePurchase(purchaseDetails);
        }
      }
    }
  }

  /// Updates Pro status and persists to SharedPreferences.
  Future<void> setProStatus(bool isPro) async {
    _isPro = isPro;
    prefs ??= await SharedPreferences.getInstance();
    await prefs?.setBool(prefKeyIsPro, isPro);
    _proStatusController.add(isPro);
  }

  void dispose() {
    _subscription?.cancel();
    _proStatusController.close();
  }
}
