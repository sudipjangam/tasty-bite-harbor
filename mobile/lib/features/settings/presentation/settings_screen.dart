import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/access/session_actions.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_theme.dart';
import '../data/settings_service.dart';
import 'widgets/settings_account_restaurant_tabs.dart';
import 'widgets/settings_business_tabs.dart';
import 'widgets/settings_shared.dart';
import 'widgets/settings_system_security_tabs.dart';

/// Gorgeous, spacious, zero-cropping 10-tab Flutter Settings Hub.
/// 1:1 parity with `src/pages/Settings.tsx` + native BT/LAN printer, theme & biometrics.
class SettingsScreen extends StatefulWidget {
  final SettingsTab initialTab;
  final SettingsBundle? initialBundle;

  const SettingsScreen({
    super.key,
    this.initialTab = SettingsTab.account,
    this.initialBundle,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _service = SettingsService();
  late SettingsTab _activeTab;
  SettingsBundle _bundle = const SettingsBundle();
  bool _loading = false;

  String get _rid => AccessController().restaurantId?.trim() ?? '';

  String get _restaurantName {
    final fromBundle = _bundle.restaurant?['name']?.toString().trim() ?? '';
    if (fromBundle.isNotEmpty) return fromBundle;
    final fromCtrl = AccessController().restaurantName?.trim() ?? '';
    return fromCtrl.isNotEmpty ? fromCtrl : 'SwadeshiPOS';
  }

  String? get _userId {
    try {
      return SupabaseConfig.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  String get _userEmail {
    try {
      return SupabaseConfig.client.auth.currentUser?.email ??
          _bundle.profile?['email']?.toString() ??
          '';
    } catch (_) {
      return _bundle.profile?['email']?.toString() ?? '';
    }
  }

  String? get _userCreatedAt {
    try {
      return SupabaseConfig.client.auth.currentUser?.createdAt ??
          _bundle.profile?['created_at']?.toString();
    } catch (_) {
      return _bundle.profile?['created_at']?.toString();
    }
  }

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    ConnectivityService().wakeRevision.addListener(_onWake);
    if (widget.initialBundle != null) {
      _bundle = widget.initialBundle!;
    } else {
      _loadAll();
    }
  }

  @override
  void dispose() {
    ConnectivityService().wakeRevision.removeListener(_onWake);
    super.dispose();
  }

  void _onWake() {
    if (mounted && widget.initialBundle == null) {
      unawaited(_loadAll(silent: true));
    }
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final b = await _service.fetchAll(
        userId: _userId,
        restaurantId: _rid,
      );
      if (mounted) setState(() => _bundle = b);
    } finally {
      if (!silent && mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshAuditLogs() async {
    final rid = _rid.isNotEmpty
        ? _rid
        : (_bundle.profile?['restaurant_id']?.toString().trim() ?? '');
    if (rid.isEmpty) return;
    try {
      final logs = await SupabaseConfig.runRead(
        () => _service.fetchAuditLogs(rid),
      );
      if (!mounted) return;
      setState(() {
        _bundle = SettingsBundle(
          profile: _bundle.profile,
          restaurant: _bundle.restaurant,
          subscription: _bundle.subscription,
          restaurantSettings: _bundle.restaurantSettings,
          paymentSettings: _bundle.paymentSettings,
          scheduledReport: _bundle.scheduledReport,
          managerPinConfigured: _bundle.managerPinConfigured,
          activeQrCount: _bundle.activeQrCount,
          totalQrScans: _bundle.totalQrScans,
          auditLogs: logs,
        );
      });
    } catch (_) {}
  }

  Future<void> _handleSignOut() async {
    await confirmAndSignOut(context);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? const [
                    Color(0xFF0F172A),
                    Color(0xFF1E1B4B),
                    Color(0xFF0F172A),
                  ]
                : const [
                    Color(0xFFEEF2FF),
                    Color(0xFFFAF5FF),
                    Color(0xFFFDF2F8),
                  ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _loadAll,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Elevated Header Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: context.borderColor),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF6366F1).withValues(alpha: 0.08),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF4F46E5),
                                    Color(0xFF9333EA),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(15),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF6366F1)
                                        .withValues(alpha: 0.3),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                LucideIcons.sparkles,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _restaurantName.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.9,
                                      color: context.mutedTextColor,
                                    ),
                                  ),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      ShaderMask(
                                        shaderCallback: (bounds) =>
                                            const LinearGradient(
                                          colors: [
                                            Color(0xFF4F46E5),
                                            Color(0xFF9333EA),
                                            Color(0xFFEC4899),
                                          ],
                                        ).createShader(bounds),
                                        child: Text(
                                          'Settings',
                                          style: GoogleFonts.poppins(
                                            fontSize: 22,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                            height: 1.15,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEEF2FF),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                            color: const Color(0xFFC7D2FE),
                                          ),
                                        ),
                                        child: const Text(
                                          'v1.0.0',
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF4338CA),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Manage account, restaurant, payments, printers & security',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: context.mutedTextColor,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: _handleSignOut,
                          icon: const Icon(LucideIcons.logOut, size: 15),
                          label: const Text('Sign Out from Terminal'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFE11D48),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 10 Labeled Tabs Grid (Zero hidden icons, zero clipping!)
                  SettingsTabBar(
                    active: _activeTab,
                    onSelect: (t) => setState(() => _activeTab = t),
                  ),
                  const SizedBox(height: 14),

                  if (_loading && widget.initialBundle == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 42),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: KeyedSubtree(
                        key: ValueKey(_activeTab),
                        child: _buildActiveTab(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveTab() {
    switch (_activeTab) {
      case SettingsTab.account:
        return AccountTabView(
          profile: _bundle.profile,
          email: _userEmail,
          createdAt: _userCreatedAt,
          appVersion: 'v1.0.0',
        );
      case SettingsTab.restaurant:
        return RestaurantTabView(
          restaurantId: _rid,
          restaurant: _bundle.restaurant,
          scheduledReport: _bundle.scheduledReport,
          service: _service,
          onSaved: () => unawaited(_loadAll(silent: true)),
        );
      case SettingsTab.subscription:
        return SubscriptionTabView(subscription: _bundle.subscription);
      case SettingsTab.payments:
        return PaymentsTabView(
          restaurantId: _rid,
          paymentSettings: _bundle.paymentSettings,
          service: _service,
          onSaved: () => unawaited(_loadAll(silent: true)),
        );
      case SettingsTab.location:
        return LocationTabView(
          restaurantId: _rid,
          restaurant: _bundle.restaurant,
          service: _service,
          onSaved: () => unawaited(_loadAll(silent: true)),
        );
      case SettingsTab.system:
        return SystemTabView(
          restaurantId: _rid,
          restaurantSettings: _bundle.restaurantSettings,
          service: _service,
          onSaved: () => unawaited(_loadAll(silent: true)),
        );
      case SettingsTab.audit:
        return AuditTabView(
          logs: _bundle.auditLogs,
          onRefresh: () => unawaited(_refreshAuditLogs()),
        );
      case SettingsTab.branding:
        return BrandingTabView(
          restaurantId: _rid,
          restaurantSettings: _bundle.restaurantSettings,
          service: _service,
          onSaved: () => unawaited(_loadAll(silent: true)),
        );
      case SettingsTab.qr:
        return QrMicrositeTabView(
          restaurantId: _rid,
          restaurantSettings: _bundle.restaurantSettings,
          service: _service,
          onSaved: () => unawaited(_loadAll(silent: true)),
        );
      case SettingsTab.security:
        return SecurityTabView(
          restaurantId: _rid,
          pinConfigured: _bundle.managerPinConfigured,
          restaurant: _bundle.restaurant,
          restaurantSettings: _bundle.restaurantSettings,
          service: _service,
          onSaved: () => unawaited(_loadAll(silent: true)),
        );
    }
  }
}
