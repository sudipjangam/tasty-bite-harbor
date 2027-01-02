import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';
import 'widgets/bill_cancellation_logs_sheet.dart';
import 'widgets/manager_pin_policy_sheet.dart';

class SecurityScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialLogs;

  const SecurityScreen({super.key, this.initialLogs});

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  static const _storage = FlutterSecureStorage();
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _logs = [];
  String _searchQuery = '';
  bool _biometricEnabled = false;
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _loadBiometricPref();
    if (widget.initialLogs != null) {
      _logs = widget.initialLogs!;
    } else {
      _loadLogs();
      _subscribeRealtime();
    }
  }

  Timer? _rtDebounce;

  @override
  void dispose() {
    _rtDebounce?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(SupabaseConfig.client.removeChannel(ch));
    }
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadBiometricPref() async {
    try {
      final raw = await _storage.read(key: 'biometric_lock_enabled');
      if (mounted) {
        setState(() => _biometricEnabled = raw == 'true');
      }
    } catch (_) {}
  }

  Future<void> _toggleBiometric(bool value) async {
    try {
      await _storage.write(
        key: 'biometric_lock_enabled',
        value: value ? 'true' : 'false',
      );
    } catch (_) {}
    if (mounted) setState(() => _biometricEnabled = value);
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('security_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'audit_logs',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) {
              // Non-resetting coalescing timer so continuous audit events never starve refreshes.
              if (_rtDebounce?.isActive ?? false) return;
              _rtDebounce = Timer(const Duration(milliseconds: 800), () {
                if (mounted) unawaited(_loadLogs(silent: true));
              });
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('[SecurityScreen] Realtime note: $e');
    }
  }

  Future<void> _loadLogs({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> rows = [];
    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('audit_logs')
              .select('*')
              .eq('restaurant_id', rid)
              .order('created_at', ascending: false)
              .limit(100),
        );
        rows = List<Map<String, dynamic>>.from(res);
        unawaited(OfflineSyncManager().saveSnapshot('audit_logs', rid, rows));
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (rows.isEmpty) {
      rows = await OfflineSyncManager().loadSnapshot('audit_logs', rid);
    }

    if (!mounted) return;
    setState(() {
      _logs = rows;
      _loading = false;
    });
  }

  Color _actionColor(String action) {
    final a = action.toUpperCase();
    if (a.contains('DELETE') || a.contains('FAIL')) return AppColors.destructive;
    if (a.contains('UPDATE')) return AppColors.warning;
    if (a.contains('INSERT') || a.contains('CREATE')) return AppColors.success;
    return AppColors.info;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _logs.where((l) {
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      return (l['action'] ?? '').toString().toLowerCase().contains(q) ||
          (l['table_name'] ?? '').toString().toLowerCase().contains(q) ||
          (l['description'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    final cols = ResponsiveBreakpoints.gridColumns(
      MediaQuery.sizeOf(context).width,
      minTileWidth: 165,
      minColumns: 2,
      maxColumns: 3,
    );

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Security & Audit Trail',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'LIVE',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Manager Cancel PIN & Policy',
            onPressed: () => ManagerPinPolicySheet.show(context),
            icon: const Icon(LucideIcons.keyRound, size: 19),
          ),
          IconButton(
            tooltip: 'Bill Cancellation Report',
            onPressed: () => BillCancellationLogsSheet.show(context),
            icon: const Icon(LucideIcons.fileWarning, size: 19),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadLogs,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: cols,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 2.1,
              children: [
                _SecStat(
                  label: 'Audit Events',
                  value: '${_logs.length}',
                  color: AppColors.primary,
                ),
                _SecStat(
                  label: 'Pending Sync',
                  value: '${OfflineSyncManager().pendingCount.value}',
                  color: AppColors.warning,
                ),
                _SecStat(
                  label: 'Terminal Lock',
                  value: _biometricEnabled ? 'ON' : 'OFF',
                  color: _biometricEnabled ? AppColors.success : AppColors.secondary,
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.borderColor),
            ),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _biometricEnabled,
              onChanged: _toggleBiometric,
              secondary: const Icon(LucideIcons.shield, color: AppColors.primary),
              title: Text(
                'Biometric Terminal Lock',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
              ),
              subtitle: Text(
                'Lock POS automatically on launch and resume',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: context.mutedTextColor,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => ManagerPinPolicySheet.show(context),
                    icon: const Icon(LucideIcons.lock, size: 15),
                    label: const Text(
                      'Cancel PIN Policy',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 8),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => BillCancellationLogsSheet.show(context),
                    icon: const Icon(LucideIcons.fileWarning,
                        size: 15, color: AppColors.destructive),
                    label: const Text(
                      'Cancel Report',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: AppColors.destructive),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.destructive),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 8),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: const InputDecoration(
                hintText: 'Filter audit logs by action, table, notes...',
                prefixIcon: Icon(LucideIcons.search, size: 17),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No audit entries recorded.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: context.mutedTextColor,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final l = filtered[idx];
                          final action = (l['action'] ?? 'EVENT').toString();
                          final color = _actionColor(action);
                          final dt = DateTime.tryParse(
                                  l['created_at']?.toString() ?? '')
                              ?.toLocal();
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: context.cardColor,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: context.borderColor),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    action.toUpperCase(),
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: color,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l['table_name']?.toString() ?? 'system',
                                        style: GoogleFonts.poppins(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: context.textColor,
                                        ),
                                      ),
                                      Text(
                                        '${l['description'] ?? 'Activity recorded'}'
                                        '${dt != null ? ' • ${DateFormat('dd MMM hh:mm a').format(dt)}' : ''}',
                                        style: GoogleFonts.inter(
                                          fontSize: 11,
                                          color: context.mutedTextColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _SecStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _SecStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
          ),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
