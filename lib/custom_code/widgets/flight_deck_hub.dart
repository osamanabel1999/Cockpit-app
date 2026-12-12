// Automatic FlutterFlow imports
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/widgets/index.dart'; // Imports other custom widgets
import 'package:flutter/material.dart' hide RepeatMode;
// Begin custom widget code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

import 'index.dart'; // Imports other custom widgets
import 'package:flutter/material.dart';

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

enum _HubPage { home, cockpit, ecam, crosswind, licenses, paywall }

class FlightDeckHub extends StatefulWidget {
  const FlightDeckHub({
    super.key,
    this.width,
    this.height,
    this.cockpitUrl,
    this.ecamUrl,
    this.onPrivacyTap,
    this.onTermsTap,
    this.onContactTap,
  });

  final double? width;
  final double? height;
  final String? cockpitUrl;
  final String? ecamUrl;
  final Future Function()? onPrivacyTap;
  final Future Function()? onTermsTap;
  final Future Function()? onContactTap;

  @override
  State<FlightDeckHub> createState() => _FlightDeckHubState();
}

class _FlightDeckHubState extends State<FlightDeckHub> {
  static const String _kAppleApiKey = 'appl_wVOZTnRCNWbfTDEkVbbsihpyOzr';
  static const String _kProEntitlementId = 'a320_cockpit_pro';
  static const String _kDefaultLifetimePackageId = r'$rc_lifetime';

  _HubPage _currentPage = _HubPage.home;
  _HubPage? _pendingTargetPage;
  int _webReloadTick = 0;
  int _crosswindResetTick = 0;

  // RevenueCat State
  bool _isPro = false;
  bool _isLoadingOfferings = false;
  bool _isPurchasing = false;
  bool _isRestoring = false;
  Package? _lifetimePackage;
  String? _livePriceString;

  // Subtle Status Banner State
  String? _toastMessage;
  Color _toastAccent = const Color(0xFFFFFFFF);
  IconData _toastIcon = Icons.info_outline_rounded;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _initRevenueCatCheck();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  // ==================== REVENUECAT BACKGROUND SYNC & ACTIONS ====================
  Future<bool> _ensureConfigured() async {
    if (kIsWeb) return false;
    try {
      final bool configured = await Purchases.isConfigured;
      if (!configured) {
        await Purchases.configure(
          PurchasesConfiguration(_kAppleApiKey),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _initRevenueCatCheck() async {
    if (kIsWeb) return;
    if (!await _ensureConfigured()) return;
    await Future.wait([
      _refreshEntitlementStatus(),
      _loadLifetimeOffering(),
    ]);
  }

  Future<bool> _refreshEntitlementStatus() async {
    if (!await _ensureConfigured()) return _isPro;
    try {
      final CustomerInfo info = await Purchases.getCustomerInfo();
      final bool hasPro =
          info.entitlements.active.containsKey(_kProEntitlementId);
      if (mounted) {
        setState(() => _isPro = hasPro);
      }
      return hasPro;
    } catch (_) {
      return _isPro;
    }
  }

  Future<void> _loadLifetimeOffering() async {
    if (!await _ensureConfigured()) return;
    if (mounted) {
      setState(() => _isLoadingOfferings = true);
    }
    try {
      final Offerings offerings = await Purchases.getOfferings();
      final Offering? current = offerings.current;
      if (current != null) {
        final Package? pkg = current.lifetime ??
            current.getPackage(_kDefaultLifetimePackageId) ??
            (current.availablePackages.isNotEmpty
                ? current.availablePackages.first
                : null);

        if (pkg != null && mounted) {
          setState(() {
            _lifetimePackage = pkg;
            _livePriceString = pkg.storeProduct.priceString;
          });
        }
      }
    } catch (_) {
      // Handled silently; user can retry seamlessly
    } finally {
      if (mounted) {
        setState(() => _isLoadingOfferings = false);
      }
    }
  }

  Future<void> _handlePurchaseLifetime() async {
    if (_isPurchasing || _isRestoring) return;

    if (kIsWeb) {
      _showToast('Purchases are available on iOS devices.');
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _isPurchasing = true);

    try {
      if (_lifetimePackage == null) {
        await _loadLifetimeOffering();
      }

      final Package? pkg = _lifetimePackage;
      if (pkg == null) {
        if (mounted) {
          _showToast(
            'Unable to load product right now. Please try again.',
            isError: true,
          );
        }
        return;
      }

      await Purchases.purchasePackage(pkg);
      final bool hasPro = await _refreshEntitlementStatus();

      if (!mounted) return;

      if (hasPro) {
        HapticFeedback.heavyImpact();
        final _HubPage destination = _pendingTargetPage ?? _HubPage.home;
        setState(() {
          _isPro = true;
          _pendingTargetPage = null;
          _currentPage = destination;
        });
        _showToast(
          'Lifetime Pro unlocked. Welcome aboard.',
          isSuccess: true,
        );
      }
    } on PlatformException catch (e) {
      final PurchasesErrorCode code = PurchasesErrorHelper.getErrorCode(e);
      if (code != PurchasesErrorCode.purchaseCancelledError && mounted) {
        _showToast(
          'Purchase could not be completed. Please try again.',
          isError: true,
        );
      }
    } catch (_) {
      if (mounted) {
        _showToast(
          'Something went wrong. Please try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPurchasing = false);
      }
    }
  }

  Future<void> _handleRestorePurchases() async {
    if (_isRestoring || _isPurchasing) return;

    if (kIsWeb) {
      _showToast('Restore is available on iOS devices.');
      return;
    }

    HapticFeedback.lightImpact();
    setState(() => _isRestoring = true);

    try {
      if (!await _ensureConfigured()) return;
      final CustomerInfo info = await Purchases.restorePurchases();
      final bool hasPro =
          info.entitlements.active.containsKey(_kProEntitlementId);

      if (!mounted) return;

      if (hasPro) {
        HapticFeedback.heavyImpact();
        final _HubPage destination = _currentPage == _HubPage.paywall
            ? (_pendingTargetPage ?? _HubPage.home)
            : _currentPage;
        setState(() {
          _isPro = true;
          _pendingTargetPage = null;
          _currentPage = destination;
        });
        _showToast(
          'Purchase restored. Full access unlocked.',
          isSuccess: true,
        );
      } else {
        _showToast('No previous purchase found for this account.');
      }
    } catch (_) {
      if (mounted) {
        _showToast(
          'Restore failed. Check your connection and try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRestoring = false);
      }
    }
  }

  void _showToast(
    String message, {
    bool isSuccess = false,
    bool isError = false,
  }) {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _toastMessage = message;
      _toastAccent = isSuccess
          ? const Color(0xFF00E676)
          : isError
              ? const Color(0xFFFF5252)
              : const Color(0xFFD6E2F0);
      _toastIcon = isSuccess
          ? Icons.check_circle_outline_rounded
          : isError
              ? Icons.error_outline_rounded
              : Icons.info_outline_rounded;
    });
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  // ==================== NAVIGATION & GATING ====================
  void _openPage(_HubPage page) {
    setState(() {
      _currentPage = page;
    });
  }

  void _goHome() {
    setState(() {
      _currentPage = _HubPage.home;
    });
  }

  void _openPaywall({_HubPage? targetPage}) {
    if (targetPage != null) {
      _pendingTargetPage = targetPage;
    }
    if (_livePriceString == null && !_isLoadingOfferings && !kIsWeb) {
      _loadLifetimeOffering();
    }
    setState(() {
      _currentPage = _HubPage.paywall;
    });
  }

  Future<void> _handleProtectedFeatureTap(_HubPage targetPage) async {
    if (_isPro) {
      _openPage(targetPage);
      return;
    }

    if (_livePriceString == null && !_isLoadingOfferings && !kIsWeb) {
      _loadLifetimeOffering();
    }

    HapticFeedback.lightImpact();
    _pendingTargetPage = targetPage;
    await _showUnlockPromptDialog(targetPage);
  }

  // ==================== CLEAN APPLE-GRADE UNLOCK DIALOG ====================
  Future<void> _showUnlockPromptDialog(_HubPage targetPage) async {
    final bool isCockpit = targetPage == _HubPage.cockpit;
    final String title =
        isCockpit ? 'Home Cockpit & MCDU' : 'ECAM & Hydraulics';
    final String description = isCockpit
        ? 'Unlock the interactive overhead panel, PFD/ND, EFB and full gate-to-gate MCDU trainer.'
        : 'Unlock live hydraulic loops, PTU logic and interactive ECAM failure monitoring.';

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Unlock Pro',
      barrierColor: const Color(0xB803060B),
      transitionDuration: const Duration(milliseconds: 210),
      pageBuilder: (dialogContext, anim1, anim2) {
        return BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 26, 24, 18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E1522),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: const Color(0xFF1F2D42),
                        width: 1,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x99000000),
                          blurRadius: 32,
                          offset: Offset(0, 14),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0xFF152033),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFF25354E),
                              ),
                            ),
                            child: const Icon(
                              Icons.lock_outline_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          description,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF8E9FB5),
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 22),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            onPressed: () {
                              Navigator.of(dialogContext).pop();
                              _openPaywall(targetPage: targetPage);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF080D16),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                            child: const Text(
                              'Unlock Lifetime',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.1,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF7D90A8),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          child: const Text(
                            'Not Now',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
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
      transitionBuilder: (ctx, anim, secondaryAnim, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  // ==================== BUILD ROOT ====================
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width ?? double.infinity,
      height: widget.height ?? double.infinity,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF060A12),
              Color(0xFF0C1424),
              Color(0xFF080E18),
              Color(0xFF05080F),
            ],
            stops: [0.0, 0.35, 0.72, 1.0],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _AmbientBackdropPainter(),
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: _buildCurrentView(),
              ),
            ),
            if (_toastMessage != null)
              Positioned(
                left: 20,
                right: 20,
                top: MediaQuery.of(context).padding.top + 12,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xF5111A29),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: _toastAccent.withAlpha(90),
                            width: 1,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 18,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _toastIcon,
                              color: _toastAccent,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                _toastMessage!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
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
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentView() {
    switch (_currentPage) {
      case _HubPage.home:
        return _buildHomeScreen();
      case _HubPage.cockpit:
        return _buildSubPageShell(
          key: const ValueKey('page_cockpit'),
          title: 'HOME COCKPIT & MCDU',
          accentColor: const Color(0xFF00D2FF),
          trailingIcon: Icons.refresh_rounded,
          onTrailingTap: () => setState(() => _webReloadTick++),
          body: _LockedSimWebView(
            key: ValueKey('web_cockpit_$_webReloadTick'),
            initialUrl: widget.cockpitUrl ?? '',
          ),
        );
      case _HubPage.ecam:
        return _buildSubPageShell(
          key: const ValueKey('page_ecam'),
          title: 'ECAM & HYDRAULICS',
          accentColor: const Color(0xFF00E676),
          trailingIcon: Icons.refresh_rounded,
          onTrailingTap: () => setState(() => _webReloadTick++),
          body: _LockedSimWebView(
            key: ValueKey('web_ecam_$_webReloadTick'),
            initialUrl: widget.ecamUrl ?? '',
          ),
        );
      case _HubPage.crosswind:
        return _buildSubPageShell(
          key: const ValueKey('page_crosswind'),
          title: 'CROSSWIND CALCULATOR',
          accentColor: const Color(0xFFFFB300),
          trailingIcon: Icons.restart_alt_rounded,
          onTrailingTap: () => setState(() => _crosswindResetTick++),
          body: _CrosswindCalculatorView(
            key: ValueKey('cw_$_crosswindResetTick'),
          ),
        );
      case _HubPage.licenses:
        return _buildSubPageShell(
          key: const ValueKey('page_licenses'),
          title: 'OPEN SOURCE LICENSES',
          accentColor: const Color(0xFF8FA8C8),
          body: const _LicensesView(),
        );
      case _HubPage.paywall:
        return _buildPaywallScreen();
    }
  }

  // ==================== CLEAN MINIMALIST PAYWALL SCREEN ====================
  Widget _buildPaywallScreen() {
    return SafeArea(
      key: const ValueKey('page_paywall'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bool isTablet = constraints.maxWidth >= 650;

          return CustomScrollView(
            physics: const ClampingScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isTablet ? 36 : 24,
                    12,
                    isTablet ? 36 : 24,
                    20,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Minimal Top Close Button
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: _goHome,
                                  borderRadius: BorderRadius.circular(20),
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: const Color(0x18FFFFFF),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0x22FFFFFF),
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      color: Color(0xFFB4C3D6),
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const Spacer(flex: 2),

                          // Clean App Mark & Headline
                          Center(
                            child: Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: const Color(0xFF101929),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFF22334C),
                                  width: 1,
                                ),
                              ),
                              child: const Icon(
                                Icons.flight_takeoff_rounded,
                                color: Colors.white,
                                size: 26,
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          const Text(
                            'A320 Flight Suite Pro',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 27,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Pay once. Own it forever.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFF8C9EB5),
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),

                          const SizedBox(height: 32),

                          // 4 Clean Compact Feature Lines
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Column(
                              children: [
                                _buildCleanFeatureLine(
                                  'Interactive Overhead, PFD/ND & EFB panels',
                                ),
                                const SizedBox(height: 15),
                                _buildCleanFeatureLine(
                                  'Key-by-key MCDU gate-to-gate trainer',
                                ),
                                const SizedBox(height: 15),
                                _buildCleanFeatureLine(
                                  'Live ECAM & hydraulic failure simulations',
                                ),
                                const SizedBox(height: 15),
                                _buildCleanFeatureLine(
                                  'One-time payment — all future updates free',
                                ),
                              ],
                            ),
                          ),

                          const Spacer(flex: 3),
                          const SizedBox(height: 28),

                          // Single Clean Lifetime Summary Strip
                          InkWell(
                            onTap: (_livePriceString == null &&
                                    !_isLoadingOfferings &&
                                    !kIsWeb)
                                ? _loadLifetimeOffering
                                : null,
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 16,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0E1624),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFF23324A),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Lifetime Access',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                        SizedBox(height: 3),
                                        Text(
                                          'One-time purchase • No subscription',
                                          style: TextStyle(
                                            color: Color(0xFF7D90A8),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  if (_isLoadingOfferings)
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Color(0xFF8C9EB5),
                                        ),
                                      ),
                                    )
                                  else if (_livePriceString != null)
                                    Text(
                                      _livePriceString!,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                      ),
                                    )
                                  else
                                    const Text(
                                      'Once',
                                      style: TextStyle(
                                        color: Color(0xFFB4C3D6),
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),

                          const SizedBox(height: 14),

                          // Crisp Pure-White Primary CTA Button
                          SizedBox(
                            height: 54,
                            child: ElevatedButton(
                              onPressed: _isPurchasing
                                  ? null
                                  : _handlePurchaseLifetime,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                disabledBackgroundColor:
                                    const Color(0xCCFFFFFF),
                                foregroundColor: const Color(0xFF070B12),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                              child: _isPurchasing
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Color(0xFF070B12),
                                        ),
                                      ),
                                    )
                                  : Text(
                                      _livePriceString != null
                                          ? 'Unlock Lifetime • $_livePriceString'
                                          : 'Unlock Lifetime',
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                            ),
                          ),

                          const SizedBox(height: 18),

                          // Quiet Minimal Footer Links
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 2,
                            runSpacing: 4,
                            children: [
                              _buildPaywallFooterAction(
                                label: _isRestoring
                                    ? 'Restoring...'
                                    : 'Restore Purchase',
                                onTap: _isRestoring
                                    ? () {}
                                    : _handleRestorePurchases,
                              ),
                              _buildLegalDot(),
                              _buildPaywallFooterAction(
                                label: 'Privacy Policy',
                                onTap: () async {
                                  if (widget.onPrivacyTap != null) {
                                    await widget.onPrivacyTap!();
                                  }
                                },
                              ),
                              _buildLegalDot(),
                              _buildPaywallFooterAction(
                                label: 'Terms of Use',
                                onTap: () async {
                                  if (widget.onTermsTap != null) {
                                    await widget.onTermsTap!();
                                  }
                                },
                              ),
                              _buildLegalDot(),
                              _buildPaywallFooterAction(
                                label: 'Contact Us',
                                onTap: () async {
                                  if (widget.onContactTap != null) {
                                    await widget.onContactTap!();
                                  }
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCleanFeatureLine(String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: const Color(0x16FFFFFF),
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0x28FFFFFF),
              width: 1,
            ),
          ),
          child: const Icon(
            Icons.check_rounded,
            color: Colors.white,
            size: 13,
          ),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Color(0xFFDCE5F0),
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              height: 1.3,
              letterSpacing: -0.1,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPaywallFooterAction({
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFF6F829B),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  // ==================== HOME SCREEN ====================
  Widget _buildHomeScreen() {
    return SafeArea(
      key: const ValueKey('page_home'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double w = constraints.maxWidth;
          final double h = constraints.maxHeight;
          final bool isTablet = w >= 650;
          final bool isLandscape = w > h;
          final double hPad = isTablet ? 32 : 18;
          final double vPad = isTablet ? 22 : 14;

          if (h < 540) {
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(isTablet: isTablet, compact: true),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 165,
                    child: _buildCockpitHeroCard(isTablet: isTablet),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 145,
                          child: _buildModuleCard(
                            title: 'ECAM & Hydraulics',
                            badge: 'SYSTEMS',
                            subtitle:
                                'Green, Blue & Yellow loops, PTU & failure drills.',
                            icon: Icons.tune_rounded,
                            accentColor: const Color(0xFF00E676),
                            gradientColors: const [
                              Color(0xFF10221E),
                              Color(0xFF0C141E),
                            ],
                            onTap: () =>
                                _handleProtectedFeatureTap(_HubPage.ecam),
                            compact: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 145,
                          child: _buildModuleCard(
                            title: 'Crosswind Calc',
                            badge: 'PERFORMANCE',
                            subtitle:
                                'Runway vector, headwind & crosswind limits.',
                            icon: Icons.air_rounded,
                            accentColor: const Color(0xFFFFB300),
                            gradientColors: const [
                              Color(0xFF211B11),
                              Color(0xFF0E131D),
                            ],
                            onTap: () => _openPage(_HubPage.crosswind),
                            compact: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildFooterRow(),
                ],
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(isTablet: isTablet, compact: false),
                SizedBox(height: isTablet ? 24 : 18),
                Expanded(
                  child: isTablet && isLandscape
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 6,
                              child: _buildCockpitHeroCard(isTablet: true),
                            ),
                            const SizedBox(width: 18),
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: _buildModuleCard(
                                      title: 'ECAM & Hydraulics',
                                      badge: 'SYSTEMS SIM',
                                      subtitle:
                                          'Interactive Green, Blue & Yellow hydraulic circuits, PTU logic & ECAM fault monitoring.',
                                      icon: Icons.tune_rounded,
                                      accentColor: const Color(0xFF00E676),
                                      gradientColors: const [
                                        Color(0xFF10231F),
                                        Color(0xFF0C1522),
                                      ],
                                      onTap: () => _handleProtectedFeatureTap(
                                          _HubPage.ecam),
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  Expanded(
                                    child: _buildModuleCard(
                                      title: 'Crosswind Calculator',
                                      badge: 'PERFORMANCE',
                                      subtitle:
                                          'Live runway wind rose, headwind/tailwind readout & crosswind component limits.',
                                      icon: Icons.air_rounded,
                                      accentColor: const Color(0xFFFFB300),
                                      gradientColors: const [
                                        Color(0xFF221C11),
                                        Color(0xFF0D1420),
                                      ],
                                      onTap: () =>
                                          _openPage(_HubPage.crosswind),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : isTablet
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 55,
                                  child: _buildCockpitHeroCard(isTablet: true),
                                ),
                                const SizedBox(height: 18),
                                Expanded(
                                  flex: 45,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                        child: _buildModuleCard(
                                          title: 'ECAM & Hydraulics',
                                          badge: 'SYSTEMS SIM',
                                          subtitle:
                                              'Green, Blue & Yellow hydraulic circuits, PTU logic & ECAM failure drills.',
                                          icon: Icons.tune_rounded,
                                          accentColor: const Color(0xFF00E676),
                                          gradientColors: const [
                                            Color(0xFF10231F),
                                            Color(0xFF0C1522),
                                          ],
                                          onTap: () =>
                                              _handleProtectedFeatureTap(
                                                  _HubPage.ecam),
                                        ),
                                      ),
                                      const SizedBox(width: 18),
                                      Expanded(
                                        child: _buildModuleCard(
                                          title: 'Crosswind Calculator',
                                          badge: 'PERFORMANCE',
                                          subtitle:
                                              'Live runway wind rose, headwind/tailwind & crosswind limits.',
                                          icon: Icons.air_rounded,
                                          accentColor: const Color(0xFFFFB300),
                                          gradientColors: const [
                                            Color(0xFF221C11),
                                            Color(0xFF0D1420),
                                          ],
                                          onTap: () =>
                                              _openPage(_HubPage.crosswind),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 44,
                                  child: _buildCockpitHeroCard(isTablet: false),
                                ),
                                const SizedBox(height: 14),
                                Expanded(
                                  flex: 28,
                                  child: _buildModuleCard(
                                    title: 'ECAM & Hydraulics',
                                    badge: 'SYSTEMS SIM',
                                    subtitle:
                                        'Green, Blue & Yellow loops, PTU & failure monitoring.',
                                    icon: Icons.tune_rounded,
                                    accentColor: const Color(0xFF00E676),
                                    gradientColors: const [
                                      Color(0xFF10231F),
                                      Color(0xFF0C1522),
                                    ],
                                    onTap: () => _handleProtectedFeatureTap(
                                        _HubPage.ecam),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Expanded(
                                  flex: 28,
                                  child: _buildModuleCard(
                                    title: 'Crosswind Calculator',
                                    badge: 'PERFORMANCE',
                                    subtitle:
                                        'Live runway wind vector, headwind & crosswind limits.',
                                    icon: Icons.air_rounded,
                                    accentColor: const Color(0xFFFFB300),
                                    gradientColors: const [
                                      Color(0xFF221C11),
                                      Color(0xFF0D1420),
                                    ],
                                    onTap: () => _openPage(_HubPage.crosswind),
                                  ),
                                ),
                              ],
                            ),
                ),
                SizedBox(height: isTablet ? 20 : 14),
                _buildFooterRow(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader({required bool isTablet, required bool compact}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: isTablet ? 48 : 42,
          height: isTablet ? 48 : 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF15314B), Color(0xFF0B1626)],
            ),
            border: Border.all(color: const Color(0xFF244A6E), width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x2800D2FF),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: const Icon(
            Icons.flight_takeoff_rounded,
            color: Color(0xFF00D2FF),
            size: 22,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'A320 FLIGHT SUITE',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isTablet ? 22 : (compact ? 17 : 19),
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'COCKPIT  •  SYSTEMS  •  PERFORMANCE',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xFF7B93B2),
                  fontSize: isTablet ? 11.5 : 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.3,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF0E1D2B),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFF1D3A4F)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: Color(0xFF00E676),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x9900E676),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Text(
                'READY',
                style: TextStyle(
                  color: Color(0xFFB8D4EC),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCockpitHeroCard({required bool isTablet}) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: () => _handleProtectedFeatureTap(_HubPage.cockpit),
        borderRadius: BorderRadius.circular(22),
        splashColor: const Color(0x2600D2FF),
        highlightColor: const Color(0x1400D2FF),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF12263E),
                Color(0xFF0D1A2D),
                Color(0xFF09111E),
              ],
            ),
            border: Border.all(color: const Color(0xFF234B72), width: 1.25),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
              BoxShadow(
                color: Color(0x1400D2FF),
                blurRadius: 20,
                offset: Offset(0, 0),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _CockpitCardAccentPainter(),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(isTablet ? 26 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x2400D2FF),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0x5500D2FF),
                              ),
                            ),
                            child: const Text(
                              'FULL FLIGHT DECK',
                              style: TextStyle(
                                color: Color(0xFF4BE0FF),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ),
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: const Color(0x1F00D2FF),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: const Color(0x4400D2FF),
                              ),
                            ),
                            child: const Icon(
                              Icons.dashboard_customize_rounded,
                              color: Color(0xFF00D2FF),
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Home Cockpit & MCDU',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: isTablet ? 28 : 23,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Interactive Overhead, PFD/ND, EFB, guided flows & key-by-key MCDU gate-to-gate trainer.',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF9EB5CF),
                              fontSize: isTablet ? 14 : 12.5,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF00B4E6), Color(0xFF0088CC)],
                              ),
                              borderRadius: BorderRadius.circular(11),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x4400B4E6),
                                  blurRadius: 12,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'LAUNCH COCKPIT',
                                  style: TextStyle(
                                    color: Color(0xFF04101A),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.9,
                                  ),
                                ),
                                SizedBox(width: 6),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  color: Color(0xFF04101A),
                                  size: 15,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModuleCard({
    required String title,
    required String badge,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required List<Color> gradientColors,
    required VoidCallback onTap,
    bool compact = false,
  }) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        splashColor: accentColor.withAlpha(42),
        highlightColor: accentColor.withAlpha(22),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
            border: Border.all(
              color: accentColor.withAlpha(78),
              width: 1.15,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x2B000000),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(compact ? 14 : 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accentColor.withAlpha(36),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: accentColor.withAlpha(90),
                        ),
                      ),
                      child: Text(
                        badge,
                        style: TextStyle(
                          color: accentColor,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    Container(
                      width: compact ? 34 : 38,
                      height: compact ? 34 : 38,
                      decoration: BoxDecoration(
                        color: accentColor.withAlpha(32),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: accentColor.withAlpha(72),
                        ),
                      ),
                      child: Icon(
                        icon,
                        color: accentColor,
                        size: compact ? 18 : 20,
                      ),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: compact ? 16 : 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF94A9C2),
                              fontSize: compact ? 11.5 : 12.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: const Color(0x16FFFFFF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        color: accentColor,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==================== SMART BOTTOM LEGAL / RESTORE ROW ====================
  Widget _buildFooterRow() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
      decoration: BoxDecoration(
        color: const Color(0x880B121F),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1A2638)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _buildLegalLink(
            label: 'Privacy Policy',
            onTap: () async {
              if (widget.onPrivacyTap != null) {
                await widget.onPrivacyTap!();
              }
            },
          ),
          _buildLegalDot(),
          _buildLegalLink(
            label: 'Terms of Use',
            onTap: () async {
              if (widget.onTermsTap != null) {
                await widget.onTermsTap!();
              }
            },
          ),
          _buildLegalDot(),
          if (_isPro)
            _buildLegalLink(
              label: 'Licenses',
              onTap: () => _openPage(_HubPage.licenses),
            )
          else
            _buildLegalLink(
              label: _isRestoring ? 'Restoring...' : 'Restore Purchase',
              onTap: _isRestoring ? () {} : _handleRestorePurchases,
            ),
        ],
      ),
    );
  }

  Widget _buildLegalLink({
    required String label,
    required VoidCallback onTap,
  }) {
    return Flexible(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF8FA6C2),
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLegalDot() {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 2),
      child: Text(
        '•',
        style: TextStyle(
          color: Color(0xFF3E526B),
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  // ==================== SUB-PAGE SHELL WITH SLIM TOP BANNER ====================
  Widget _buildSubPageShell({
    required Key key,
    required String title,
    required Color accentColor,
    required Widget body,
    IconData? trailingIcon,
    VoidCallback? onTrailingTap,
  }) {
    return SafeArea(
      key: key,
      bottom: false,
      child: Column(
        children: [
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              color: Color(0xFF0A101B),
              border: Border(
                bottom: BorderSide(color: Color(0xFF1D2B3E), width: 1),
              ),
            ),
            child: Row(
              children: [
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: _goHome,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131E2E),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF23344A)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.arrow_back_ios_new_rounded,
                            color: Colors.white,
                            size: 14,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'Back',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: accentColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (trailingIcon != null && onTrailingTap != null)
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: onTrailingTap,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color(0xFF131E2E),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF23344A)),
                        ),
                        child: Icon(
                          trailingIcon,
                          color: const Color(0xFF9EB5CF),
                          size: 18,
                        ),
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 36),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

// ==================== ZOOM-LOCKED WEBVIEW (PURE BLACK IN TEST MODE) ====================
class _LockedSimWebView extends StatefulWidget {
  const _LockedSimWebView({
    super.key,
    required this.initialUrl,
  });

  final String initialUrl;

  @override
  State<_LockedSimWebView> createState() => _LockedSimWebViewState();
}

class _LockedSimWebViewState extends State<_LockedSimWebView> {
  WebViewController? _controller;
  double _progress = 0.0;

  @override
  void initState() {
    super.initState();

    if (kIsWeb) {
      return;
    }

    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final WebViewController controller =
        WebViewController.fromPlatformCreationParams(params);

    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF000000))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            if (mounted) {
              setState(() => _progress = progress / 100.0);
            }
          },
          onPageFinished: (String url) {
            if (mounted) {
              setState(() => _progress = 1.0);
            }
            controller.runJavaScript('''
              (function() {
                try {
                  var meta = document.querySelector('meta[name="viewport"]');
                  if (!meta) {
                    meta = document.createElement('meta');
                    meta.name = 'viewport';
                    document.head.appendChild(meta);
                  }
                  meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no';
                  document.documentElement.style.touchAction = 'manipulation';
                  document.addEventListener('gesturestart', function(e) { e.preventDefault(); }, { passive: false });
                  document.addEventListener('gesturechange', function(e) { e.preventDefault(); }, { passive: false });
                  document.addEventListener('gestureend', function(e) { e.preventDefault(); }, { passive: false });
                } catch (err) {}
              })();
            ''');
          },
          onWebResourceError: (WebResourceError error) {
            debugPrint('WebView Error');
          },
        ),
      );

    try {
      controller.enableZoom(false);
    } catch (_) {}

    if (controller.platform is AndroidWebViewController) {
      final androidController = controller.platform as AndroidWebViewController;
      androidController.setMediaPlaybackRequiresUserGesture(false);
    }

    final String cleanUrl = widget.initialUrl.trim();
    if (cleanUrl.isNotEmpty) {
      final Uri? uri = Uri.tryParse(cleanUrl);
      if (uri != null) {
        controller.loadRequest(uri);
      }
    }

    _controller = controller;
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || _controller == null) {
      return const SizedBox.expand(
        child: ColoredBox(
          color: Color(0xFF000000),
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: WebViewWidget(controller: _controller!),
        ),
        if (_progress > 0 && _progress < 1.0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              value: _progress,
              minHeight: 2.5,
              backgroundColor: Colors.transparent,
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFF00D2FF),
              ),
            ),
          ),
      ],
    );
  }
}

// ==================== NATIVE CROSSWIND CALCULATOR ====================
class _CrosswindCalculatorView extends StatefulWidget {
  const _CrosswindCalculatorView({super.key});

  @override
  State<_CrosswindCalculatorView> createState() =>
      _CrosswindCalculatorViewState();
}

class _CrosswindCalculatorViewState extends State<_CrosswindCalculatorView> {
  final TextEditingController _rwyController =
      TextEditingController(text: '35');
  final TextEditingController _windDirController =
      TextEditingController(text: '310');
  final TextEditingController _windSpdController =
      TextEditingController(text: '18');

  @override
  void dispose() {
    _rwyController.dispose();
    _windDirController.dispose();
    _windSpdController.dispose();
    super.dispose();
  }

  double _parseRunwayHeading() {
    final double raw = double.tryParse(_rwyController.text.trim()) ?? 0;
    if (raw >= 1 && raw <= 36) {
      return raw * 10;
    }
    if (raw > 360) {
      return raw % 360;
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final double rwyHdg = _parseRunwayHeading();
    final double windDir =
        (double.tryParse(_windDirController.text.trim()) ?? 0) % 360;
    final double windSpd =
        (double.tryParse(_windSpdController.text.trim()) ?? 0).clamp(0, 250);

    final double diff = (windDir - rwyHdg + 540) % 360 - 180;
    final double rad = diff * math.pi / 180.0;

    final double headwind = windSpd * math.cos(rad);
    final double crosswind = (windSpd * math.sin(rad)).abs();

    final bool isTailwind = headwind < -0.5;
    final bool isFromRight = diff > 0.5;
    final bool isFromLeft = diff < -0.5;

    final int rwyNum = (rwyHdg / 10).round();
    final String rwyLabel =
        (rwyNum == 0 ? 36 : rwyNum).toString().padLeft(2, '0');

    final Color xwindColor = crosswind >= 33
        ? const Color(0xFFFF5252)
        : crosswind >= 20
            ? const Color(0xFFFFB300)
            : const Color(0xFF00D2FF);
    final Color hwColor =
        isTailwind ? const Color(0xFFFF5252) : const Color(0xFF00E676);

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bool isWide = constraints.maxWidth >= 700;

          final Widget graphicCard = Container(
            height: isWide ? 360 : 230,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF121C2B), Color(0xFF0B111C)],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF213148)),
            ),
            child: CustomPaint(
              painter: _RunwayWindPainter(
                rwyLabel: rwyLabel,
                windSpd: windSpd,
                diffDeg: diff,
                xwindColor: xwindColor,
              ),
              child: const SizedBox.expand(),
            ),
          );

          final Widget controlsPanel = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _buildInputBox(
                      label: 'RUNWAY / HDG',
                      hint: '35 or 350',
                      suffix: '${rwyHdg.round().toString().padLeft(3, '0')}°',
                      controller: _rwyController,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildInputBox(
                      label: 'WIND DIR',
                      hint: '000-360',
                      suffix: '°',
                      controller: _windDirController,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildInputBox(
                      label: 'WIND SPD',
                      hint: 'KT',
                      suffix: 'KT',
                      controller: _windSpdController,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _buildResultCard(
                      title: 'CROSSWIND',
                      value: '${crosswind.toStringAsFixed(1)} KT',
                      subtitle: windSpd == 0
                          ? 'CALM'
                          : isFromRight
                              ? 'FROM RIGHT →'
                              : isFromLeft
                                  ? '← FROM LEFT'
                                  : 'ALIGNED',
                      accentColor: xwindColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildResultCard(
                      title: isTailwind ? 'TAILWIND' : 'HEADWIND',
                      value: '${headwind.abs().toStringAsFixed(1)} KT',
                      subtitle: isTailwind ? 'CAUTION' : 'FAVORABLE',
                      accentColor: hwColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  color: const Color(0xFF111A28),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF213148)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'RELATIVE WIND ANGLE',
                      style: TextStyle(
                        color: Color(0xFF8CA2BE),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    Text(
                      '${diff.abs().round()}° ${isFromRight ? 'RIGHT' : isFromLeft ? 'LEFT' : ''}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D1522),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF1C293D)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TYPICAL DRY XWIND LIMIT',
                      style: TextStyle(
                        color: Color(0xFF778DA9),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                    Text(
                      crosswind > 38 ? 'EXCEEDS 38 KT' : 'WITHIN 38 KT (REF)',
                      style: TextStyle(
                        color: crosswind > 38
                            ? const Color(0xFFFF5252)
                            : const Color(0xFF00E676),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isWide ? 28 : 16,
              isWide ? 24 : 16,
              isWide ? 28 : 16,
              32,
            ),
            child: isWide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: graphicCard),
                      const SizedBox(width: 22),
                      Expanded(flex: 6, child: controlsPanel),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      graphicCard,
                      const SizedBox(height: 16),
                      controlsPanel,
                    ],
                  ),
          );
        },
      ),
    );
  }

  Widget _buildInputBox({
    required String label,
    required String hint,
    required String suffix,
    required TextEditingController controller,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF111A28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF23344C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF849CB8),
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    hintText: hint,
                    hintStyle: const TextStyle(
                      color: Color(0xFF42546B),
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              Text(
                suffix,
                style: const TextStyle(
                  color: Color(0xFF00D2FF),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResultCard({
    required String title,
    required String value,
    required String subtitle,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF131D2D), Color(0xFF0E1522)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accentColor.withAlpha(82),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF8CA2BE),
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              color: accentColor,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

// ==================== OPEN SOURCE LICENSES VIEW ====================
class _LicensesView extends StatelessWidget {
  const _LicensesView();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildLicenseCard(
                title: 'DISCLAIMER',
                accent: const Color(0xFFFFB300),
                body:
                    'This application is an independent flight simulation and educational tool designed for aviation enthusiasts. It is not an approved training device, official checklist, or source of operational flight data, and must never be used for real-world flight operations or navigation.\n\n'
                    'Not affiliated with, endorsed, or sponsored by Airbus or Laminar Research. Airbus, A320, and A330 are trademarks of Airbus. X-Plane is a trademark of Laminar Research. All other trademarks belong to their respective owners.',
              ),
              const SizedBox(height: 14),
              _buildLicenseCard(
                title: 'OPEN SOURCE LICENSES (MIT)',
                accent: const Color(0xFF00D2FF),
                body: '1. A320 Home Cockpit\n'
                    'Copyright (c) 2026 onatcakici\n\n'
                    '2. A320 Hydraulics & ECAM Simulation\n'
                    'Copyright (c) 2024 JoaoOliveira85\n\n'
                    'Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:\n\n'
                    'The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.\n\n'
                    'THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.',
              ),
              const SizedBox(height: 14),
              _buildLicenseCard(
                title: 'TYPOGRAPHY & ASSETS',
                accent: const Color(0xFF00E676),
                body:
                    'B612 and B612 Mono typefaces by the B612 Project Authors, and Inter by the Inter Project Authors, licensed under the SIL Open Font License 1.1.\n\n'
                    'Checklist reference photographs originate from Wikimedia Commons under their respective Creative Commons / Public Domain licenses with original attributions preserved.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLicenseCard({
    required String title,
    required Color accent,
    required String body,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1725),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF203047)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 16,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 9),
              Text(
                title,
                style: TextStyle(
                  color: accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            body,
            style: const TextStyle(
              color: Color(0xFFB4C5DA),
              fontSize: 12.5,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}

// ==================== CUSTOM PAINTERS ====================
class _AmbientBackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint topGlow = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.75, -0.85),
        radius: 0.95,
        colors: [Color(0x1E00C2FF), Color(0x0000C2FF)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), topGlow);

    final Paint bottomGlow = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.85, 0.9),
        radius: 0.9,
        colors: [Color(0x1400E676), Color(0x0000E676)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bottomGlow);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CockpitCardAccentPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width * 0.86, size.height * 0.56);
    final Paint arcPaint = Paint()
      ..color = const Color(0x1600D2FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    canvas.drawCircle(center, size.height * 0.42, arcPaint);
    canvas.drawCircle(center, size.height * 0.62, arcPaint);

    final Paint horizonPaint = Paint()
      ..color = const Color(0x14FFFFFF)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(center.dx - 70, center.dy),
      Offset(center.dx + 70, center.dy),
      horizonPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _RunwayWindPainter extends CustomPainter {
  _RunwayWindPainter({
    required this.rwyLabel,
    required this.windSpd,
    required this.diffDeg,
    required this.xwindColor,
  });

  final String rwyLabel;
  final double windSpd;
  final double diffDeg;
  final Color xwindColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) * 0.41;

    final Paint ringPaint = Paint()
      ..color = const Color(0xFF25354B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, radius, ringPaint);

    final Paint tickPaint = Paint()
      ..color = const Color(0xFF334966)
      ..strokeWidth = 1.4;
    for (int i = 0; i < 12; i++) {
      final double a = i * 30 * math.pi / 180.0;
      final Offset p1 = Offset(
        center.dx + (radius - 7) * math.cos(a),
        center.dy + (radius - 7) * math.sin(a),
      );
      final Offset p2 = Offset(
        center.dx + radius * math.cos(a),
        center.dy + radius * math.sin(a),
      );
      canvas.drawLine(p1, p2, tickPaint);
    }

    const double rwyW = 38;
    final double rwyH = radius * 1.66;
    final Rect rwyRect = Rect.fromCenter(
      center: center,
      width: rwyW,
      height: rwyH,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rwyRect, const Radius.circular(5)),
      Paint()..color = const Color(0xFF212B3A),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rwyRect, const Radius.circular(5)),
      Paint()
        ..color = const Color(0xFF374861)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    final Paint keyPaint = Paint()
      ..color = Colors.white70
      ..strokeWidth = 2;
    for (double dx = -12; dx <= 12; dx += 6) {
      canvas.drawLine(
        Offset(center.dx + dx, rwyRect.bottom - 6),
        Offset(center.dx + dx, rwyRect.bottom - 14),
        keyPaint,
      );
    }

    final Paint linePaint = Paint()
      ..color = Colors.white54
      ..strokeWidth = 2;
    for (double y = rwyRect.top + 16; y < rwyRect.bottom - 38; y += 14) {
      canvas.drawLine(
        Offset(center.dx, y),
        Offset(center.dx, y + 7),
        linePaint,
      );
    }

    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: rwyLabel,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, rwyRect.bottom - tp.height - 17),
    );

    if (windSpd > 0) {
      final double rad = diffDeg * math.pi / 180.0;
      final Offset windUnit = Offset(math.sin(rad), -math.cos(rad));
      final Offset start = center + windUnit * (radius + 8);
      final Offset end = center + windUnit * 20;

      final Paint glowPaint = Paint()
        ..color = xwindColor.withAlpha(72)
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(start, end, glowPaint);

      final Paint arrowPaint = Paint()
        ..color = xwindColor
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(start, end, arrowPaint);

      final double angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
      const double headLen = 11;
      final Offset p1 = Offset(
        end.dx - headLen * math.cos(angle - 0.5),
        end.dy - headLen * math.sin(angle - 0.5),
      );
      final Offset p2 = Offset(
        end.dx - headLen * math.cos(angle + 0.5),
        end.dy - headLen * math.sin(angle + 0.5),
      );
      canvas.drawLine(end, p1, arrowPaint);
      canvas.drawLine(end, p2, arrowPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RunwayWindPainter oldDelegate) {
    return oldDelegate.rwyLabel != rwyLabel ||
        oldDelegate.diffDeg != diffDeg ||
        oldDelegate.windSpd != windSpd ||
        oldDelegate.xwindColor != xwindColor;
  }
}
