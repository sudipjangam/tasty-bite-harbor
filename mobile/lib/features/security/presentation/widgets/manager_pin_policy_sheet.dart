import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/network/supabase_config.dart';
import '../../../../core/offline/connectivity_service.dart';
import '../../../../core/security/manager_pin_helper.dart';
import '../../../../core/theme/app_theme.dart';
import 'bill_cancellation_logs_sheet.dart';

class ManagerPinPolicySheet extends StatefulWidget {
  const ManagerPinPolicySheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ManagerPinPolicySheet(),
    );
  }

  @override
  State<ManagerPinPolicySheet> createState() => _ManagerPinPolicySheetState();
}

class _ManagerPinPolicySheetState extends State<ManagerPinPolicySheet> {
  final _pinController = TextEditingController();
  final _phoneController = TextEditingController();

  bool _loading = true;
  bool _pinConfigured = false;
  bool _requirePin = true;
  bool _alertOwner = true;
  bool _savingPin = false;
  bool _savingPhone = false;

  bool get _isOwnerOrAdmin {
    final access = AccessController();
    return access.isAdmin || access.isSuperAdmin;
  }

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _pinController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _toast(String msg, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );
  }

  Future<void> _loadSettings() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) {
      setState(() => _loading = false);
      return;
    }

    if (!ConnectivityService().isOnline.value) {
      final cachedReq =
          await ManagerPinHelper.storage.read(key: ManagerPinHelper.reqKey(rid));
      final cachedDigest = await ManagerPinHelper.storage
          .read(key: ManagerPinHelper.digestKey(rid));
      if (!mounted) return;
      setState(() {
        _pinConfigured = cachedDigest != null && cachedDigest.isNotEmpty;
        if (cachedReq != null) _requirePin = cachedReq != 'false';
        _loading = false;
      });
      return;
    }

    try {
      final results = await Future.wait<dynamic>([
        SupabaseConfig.client.rpc(
          'check_manager_pin_exists',
          params: {'p_restaurant_id': rid},
        ),
        SupabaseConfig.client
            .from('restaurant_settings')
            .select('require_manager_pin_for_cancel, alert_owner_on_cancel')
            .eq('restaurant_id', rid)
            .maybeSingle(),
        SupabaseConfig.client
            .from('restaurants')
            .select('owner_phone')
            .eq('id', rid)
            .maybeSingle(),
      ]);

      final hasPin = results[0] == true;
      final settings = results[1] as Map<String, dynamic>?;
      final rest = results[2] as Map<String, dynamic>?;

      if (!mounted) return;
      setState(() {
        _pinConfigured = hasPin;
        if (settings != null) {
          _requirePin =
              (settings['require_manager_pin_for_cancel'] as bool?) ?? true;
          _alertOwner = (settings['alert_owner_on_cancel'] as bool?) ?? true;
        }
        _phoneController.text = rest?['owner_phone']?.toString() ?? '';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _saveManagerPin() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    final pin = _pinController.text.trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      _toast('Manager PIN must be 4 to 6 digits.', color: AppColors.destructive);
      return;
    }

    setState(() => _savingPin = true);
    try {
      await SupabaseConfig.client.rpc(
        'set_manager_pin_by_owner',
        params: {'p_restaurant_id': rid, 'p_pin': pin},
      );
      await ManagerPinHelper.cachePin(
        restaurantId: rid,
        pin: pin,
        requirePin: _requirePin,
      );
      if (!mounted) return;
      setState(() {
        _pinConfigured = true;
        _pinController.clear();
      });
      _toast(
        'Manager Cancel PIN saved & cached for offline POS ✓',
        color: AppColors.available,
      );
    } catch (e) {
      _toast('Failed to save PIN: $e', color: AppColors.destructive);
    } finally {
      if (mounted) setState(() => _savingPin = false);
    }
  }

  Future<void> _toggleSetting(String field, bool value) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;

    setState(() {
      if (field == 'require_manager_pin_for_cancel') {
        _requirePin = value;
      } else {
        _alertOwner = value;
      }
    });

    try {
      await SupabaseConfig.client.from('restaurant_settings').upsert(
        {
          'restaurant_id': rid,
          field: value,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'restaurant_id',
      );
      if (field == 'require_manager_pin_for_cancel') {
        await ManagerPinHelper.storage.write(
          key: ManagerPinHelper.reqKey(rid),
          value: value.toString(),
        );
      }
      _toast('Security preference updated ✓', color: AppColors.available);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (field == 'require_manager_pin_for_cancel') {
          _requirePin = !value;
        } else {
          _alertOwner = !value;
        }
      });
      _toast('Update failed: $e', color: AppColors.destructive);
    }
  }

  Future<void> _saveOwnerPhone() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _savingPhone = true);
    try {
      final cleaned = _phoneController.text.trim();
      await SupabaseConfig.client
          .from('restaurants')
          .update({'owner_phone': cleaned.isEmpty ? null : cleaned})
          .eq('id', rid);
      _toast('Owner Alert Phone saved ✓', color: AppColors.available);
    } catch (e) {
      _toast('Failed to save phone: $e', color: AppColors.destructive);
    } finally {
      if (mounted) setState(() => _savingPhone = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 18 + bottomInset),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: context.borderColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                const Icon(LucideIcons.lock, color: AppColors.destructive, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bill Cancel Anti-Theft Policy',
                    style: GoogleFonts.poppins(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (_pinConfigured
                            ? AppColors.available
                            : AppColors.destructive)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _pinConfigured ? 'PIN Active' : 'PIN Not Set',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _pinConfigured
                          ? AppColors.available
                          : AppColors.destructive,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (_isOwnerOrAdmin) ...[
                Text(
                  'Set / Update Manager Cancel PIN (4–6 digits)',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _pinController,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          hintText: 'Enter 4-6 digit PIN',
                          counterText: '',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _savingPin ? null : _saveManagerPin,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13),
                      ),
                      child: Text(_savingPin ? '...' : 'Save PIN'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _requirePin,
                  onChanged: (v) =>
                      _toggleSetting('require_manager_pin_for_cancel', v),
                  activeTrackColor: AppColors.primary,
                  title: Text(
                    'Require Manager PIN to Cancel',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: context.textColor,
                    ),
                  ),
                  subtitle: Text(
                    'Blocks staff from voiding completed or active bills without PIN',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: context.mutedTextColor,
                    ),
                  ),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _alertOwner,
                  onChanged: (v) =>
                      _toggleSetting('alert_owner_on_cancel', v),
                  activeTrackColor: AppColors.primary,
                  title: Text(
                    'WhatsApp Alert on Cancel / Variance',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: context.textColor,
                    ),
                  ),
                  subtitle: Text(
                    'Notifies owner immediately on bill cancellation or cash variance',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: context.mutedTextColor,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Owner Alert WhatsApp Phone',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          hintText: '+91 98XXXXXXXX',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _savingPhone ? null : _saveOwnerPhone,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 13),
                      ),
                      child: Text(_savingPhone ? '...' : 'Save'),
                    ),
                  ],
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.surfaceMutedColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Only Owner or Admin can change the Manager Cancel PIN. Require PIN: ${_requirePin ? "ON" : "OFF"} • Owner Alerts: ${_alertOwner ? "ON" : "OFF"}',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: context.mutedTextColor,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  BillCancellationLogsSheet.show(context);
                },
                icon: const Icon(LucideIcons.fileWarning, size: 16),
                label: const Text('Open Bill Cancellation Report'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.destructive,
                  side: const BorderSide(color: AppColors.destructive),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
