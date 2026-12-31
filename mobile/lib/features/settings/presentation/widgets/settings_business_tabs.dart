import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/settings_service.dart';
import 'settings_shared.dart';
import 'venue_microsite_card.dart';

/// Tab 4: Payment Gateway / UPI QR (matching screenshot 4).
class PaymentsTabView extends StatefulWidget {
  final String restaurantId;
  final Map<String, dynamic>? paymentSettings;
  final SettingsService service;
  final VoidCallback onSaved;

  const PaymentsTabView({
    super.key,
    required this.restaurantId,
    required this.paymentSettings,
    required this.service,
    required this.onSaved,
  });

  @override
  State<PaymentsTabView> createState() => _PaymentsTabViewState();
}

class _PaymentsTabViewState extends State<PaymentsTabView> {
  final _upiCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  bool _isActive = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant PaymentsTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paymentSettings != widget.paymentSettings) _sync();
  }

  void _sync() {
    _upiCtrl.text = widget.paymentSettings?['upi_id']?.toString() ??
        AccessController().restaurantUpiVpa ??
        '';
    _nameCtrl.text = widget.paymentSettings?['upi_name']?.toString() ??
        AccessController().restaurantName ??
        '';
    _isActive = widget.paymentSettings?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _upiCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final upi = _upiCtrl.text.trim();
    if (widget.restaurantId.isEmpty || upi.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid UPI ID.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.service.upsertPaymentSettings(widget.restaurantId, {
        'gateway_type': 'upi',
        'upi_id': upi,
        'upi_name': _nameCtrl.text.trim(),
        'is_active': _isActive,
      });
      AccessController().updateRestaurantDetails(upiVpa: upi);
      widget.onSaved();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: Color(0xFF047857),
            content: Text('UPI payment settings saved ✓'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionCard(
          icon: LucideIcons.smartphone,
          iconGradient: const [Color(0xFF16A34A), Color(0xFF059669)],
          title: 'Payment Gateway',
          subtitle: 'Configure UPI payments for bills & QR ordering',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'UPI ID (VPA)',
                style: GoogleFonts.inter(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _upiCtrl,
                decoration: settingsInputDecoration(
                  context,
                  hint: 'yourname@upi',
                  prefixIcon: const Icon(LucideIcons.atSign, size: 16),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Business Name (Optional)',
                style: GoogleFonts.inter(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                decoration: settingsInputDecoration(
                  context,
                  hint: 'e.g., Swadeshi Cafe',
                  prefixIcon: const Icon(LucideIcons.store, size: 16),
                ),
              ),
              const SizedBox(height: 12),
              SettingsSwitchTile(
                icon: LucideIcons.qrCode,
                title: 'Enable UPI Payments',
                subtitle: 'Allow customers to pay via UPI QR codes',
                value: _isActive,
                activeColor: const Color(0xFF16A34A),
                bgTint: const Color(0xFFEFF6FF),
                onChanged: (v) => setState(() => _isActive = v),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(LucideIcons.save, size: 16),
                label: const Text('Save Settings'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const SettingsHowItWorksCard(
          title: 'How UPI QR Payments Work',
          steps: [
            (
              text: 'Customer scans QR code on bill or phone screen',
              color: Color(0xFF9333EA),
              bg: Color(0xFFFAF5FF),
            ),
            (
              text: 'UPI app opens with pre-filled bill amount',
              color: Color(0xFF2563EB),
              bg: Color(0xFFEFF6FF),
            ),
            (
              text: 'Payment completed instantly into your bank',
              color: Color(0xFF16A34A),
              bg: Color(0xFFF0FDF4),
            ),
          ],
        ),
      ],
    );
  }
}

/// Tab 5: Location Management (matching screenshot 5).
class LocationTabView extends StatefulWidget {
  final String restaurantId;
  final Map<String, dynamic>? restaurant;
  final SettingsService service;
  final VoidCallback onSaved;

  const LocationTabView({
    super.key,
    required this.restaurantId,
    required this.restaurant,
    required this.service,
    required this.onSaved,
  });

  @override
  State<LocationTabView> createState() => _LocationTabViewState();
}

class _LocationTabViewState extends State<LocationTabView> {
  final _mapLinkCtrl = TextEditingController();
  String _locationType = 'fixed';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant LocationTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restaurant != widget.restaurant) _sync();
  }

  void _sync() {
    _locationType = widget.restaurant?['location_type']?.toString() ?? 'fixed';
    _mapLinkCtrl.text =
        widget.restaurant?['current_location_link']?.toString() ?? '';
  }

  @override
  void dispose() {
    _mapLinkCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (widget.restaurantId.isEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.service.updateRestaurant(widget.restaurantId, {
        'location_type': _locationType,
        'current_location_link': _mapLinkCtrl.text.trim().isEmpty
            ? null
            : _mapLinkCtrl.text.trim(),
      });
      widget.onSaved();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: Color(0xFF047857),
            content: Text('Location settings saved ✓'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final address = widget.restaurant?['address']?.toString() ?? 'Not Set';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionCard(
          icon: LucideIcons.mapPin,
          iconGradient: const [Color(0xFFF97316), Color(0xFFEA580C)],
          title: 'Location Management',
          subtitle: 'Set business type & share your location with customers',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Business Type',
                style: GoogleFonts.inter(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              _typeCard(
                id: 'fixed',
                icon: LucideIcons.building2,
                title: 'Fixed Location',
                desc: 'Restaurant with a permanent address',
                color: const Color(0xFF2563EB),
              ),
              const SizedBox(height: 8),
              _typeCard(
                id: 'mobile',
                icon: LucideIcons.truck,
                title: 'Mobile / Food Truck',
                desc: 'Changes location regularly',
                color: const Color(0xFFEA580C),
              ),
              const SizedBox(height: 14),
              SettingsInfoTile(
                icon: LucideIcons.mapPin,
                label: 'Registered Address',
                value: address,
                accent: const Color(0xFF2563EB),
                bgTint: const Color(0xFFEFF6FF),
              ),
              const SizedBox(height: 12),
              Text(
                'Google Maps Link (Optional)',
                style: GoogleFonts.inter(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _mapLinkCtrl,
                decoration: settingsInputDecoration(
                  context,
                  hint: 'https://maps.google.com/...',
                  prefixIcon: const Icon(LucideIcons.link, size: 16),
                ),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(LucideIcons.save, size: 16),
                label: const Text('Save Location Settings'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const SettingsHowItWorksCard(
          title: 'How Location Sharing Works',
          steps: [
            (
              text: 'Set your current location & Google Maps link here',
              color: Color(0xFFEA580C),
              bg: Color(0xFFFFF7ED),
            ),
            (
              text: 'Customers see "Find Us Today" on your microsite',
              color: Color(0xFF2563EB),
              bg: Color(0xFFEFF6FF),
            ),
            (
              text: 'One tap opens maps to navigate directly to you',
              color: Color(0xFF16A34A),
              bg: Color(0xFFF0FDF4),
            ),
          ],
        ),
      ],
    );
  }

  Widget _typeCard({
    required String id,
    required IconData icon,
    required String title,
    required String desc,
    required Color color,
  }) {
    final active = _locationType == id;
    return InkWell(
      onTap: () => setState(() => _locationType = id),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.08) : context.cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? color : context.borderColor,
            width: active ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: active ? color : context.textColor,
                    ),
                  ),
                  Text(
                    desc,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
            ),
            if (active) Icon(LucideIcons.checkCircle2, size: 20, color: color),
          ],
        ),
      ),
    );
  }
}

/// Tab 9: QR Ordering Settings + Venue Microsite & NFC Landing (matching screenshot 6).
class QrMicrositeTabView extends StatefulWidget {
  final String restaurantId;
  final Map<String, dynamic>? restaurantSettings;
  final SettingsService service;
  final VoidCallback onSaved;

  const QrMicrositeTabView({
    super.key,
    required this.restaurantId,
    required this.restaurantSettings,
    required this.service,
    required this.onSaved,
  });

  @override
  State<QrMicrositeTabView> createState() => _QrMicrositeTabViewState();
}

class _QrMicrositeTabViewState extends State<QrMicrositeTabView> {
  final _serviceChargeCtrl = TextEditingController();
  bool _qrEnabled = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant QrMicrositeTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restaurantSettings != widget.restaurantSettings) _sync();
  }

  void _sync() {
    final s = widget.restaurantSettings?['settings'];
    final map = s is Map ? s : const {};
    _qrEnabled = map['qr_ordering_enabled'] as bool? ?? true;
    _serviceChargeCtrl.text = (map['service_charge_percentage'] ?? 0).toString();
  }

  @override
  void dispose() {
    _serviceChargeCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveQr() async {
    if (widget.restaurantId.isEmpty) return;
    setState(() => _saving = true);
    try {
      final rawSettings = widget.restaurantSettings?['settings'];
      final nextSettings = rawSettings is Map
          ? Map<String, dynamic>.from(rawSettings)
          : <String, dynamic>{};
      nextSettings['qr_ordering_enabled'] = _qrEnabled;
      nextSettings['service_charge_percentage'] =
          double.tryParse(_serviceChargeCtrl.text.trim()) ?? 0;

      await widget.service.upsertRestaurantSettings(
        widget.restaurantId,
        {'settings': nextSettings},
      );
      widget.onSaved();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: Color(0xFF047857),
            content: Text('QR Ordering settings saved ✓'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionCard(
          icon: LucideIcons.qrCode,
          iconGradient: const [Color(0xFF0284C7), Color(0xFF2563EB)],
          title: 'QR Ordering Settings',
          subtitle: 'Configure contactless ordering for tables and rooms',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSwitchTile(
                icon: LucideIcons.smartphone,
                title: 'Enable QR Ordering',
                subtitle: 'Allow customers to order via table/room QR codes',
                value: _qrEnabled,
                activeColor: const Color(0xFF2563EB),
                bgTint: const Color(0xFFEFF6FF),
                onChanged: (v) => setState(() => _qrEnabled = v),
              ),
              const SizedBox(height: 12),
              Text(
                'Service Charge (%)',
                style: GoogleFonts.inter(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _serviceChargeCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: settingsInputDecoration(context, hint: '0'),
              ),
              const SizedBox(height: 12),
              const SettingsInfoTile(
                icon: LucideIcons.lock,
                label: 'Payment Required (Security Feature)',
                value:
                    'All QR orders require payment before submission to prevent fake orders.',
                accent: Color(0xFF059669),
                bgTint: Color(0xFFECFDF5),
              ),
              const SizedBox(height: 8),
              const SettingsInfoTile(
                icon: LucideIcons.checkCircle2,
                label: 'Staff Approval Queue Enabled',
                value:
                    'Incoming QR & NFC table orders enter the staff approval queue before kitchen.',
                accent: Color(0xFF7C3AED),
                bgTint: Color(0xFFFAF5FF),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _saving ? null : _saveQr,
                icon: const Icon(LucideIcons.save, size: 16),
                label: const Text('Save Settings'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const VenueMicrositeCard(),
        const SizedBox(height: 14),
        const SettingsHowItWorksCard(
          title: 'How QR & NFC Ordering Works',
          steps: [
            (
              text: 'Customer taps NFC stand or scans QR code',
              color: Color(0xFF7C3AED),
              bg: Color(0xFFFAF5FF),
            ),
            (
              text: 'Explores venue microsite & multi-menu in their language',
              color: Color(0xFF2563EB),
              bg: Color(0xFFEFF6FF),
            ),
            (
              text: 'Places order & completes UPI payment if required',
              color: Color(0xFFEA580C),
              bg: Color(0xFFFFF7ED),
            ),
            (
              text: 'Staff approves in Orders queue & fires KOT to kitchen',
              color: Color(0xFF16A34A),
              bg: Color(0xFFF0FDF4),
            ),
          ],
        ),
      ],
    );
  }
}
