import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../financial/data/financial_models.dart';
import '../../data/settings_service.dart';
import 'settings_shared.dart';

final _fullDateFmt = DateFormat('EEEE, MMMM d, yyyy');

String _fmtFullDate(dynamic raw) {
  final dt = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
  if (dt == null) return 'Not Set';
  return _fullDateFmt.format(dt);
}

/// Tab 1: Account Information (matching screenshot 1, zero truncation).
class AccountTabView extends StatelessWidget {
  final Map<String, dynamic>? profile;
  final String email;
  final String? createdAt;
  final String appVersion;

  const AccountTabView({
    super.key,
    required this.profile,
    required this.email,
    required this.createdAt,
    required this.appVersion,
  });

  @override
  Widget build(BuildContext context) {
    final role = (profile?['role']?.toString() ?? 'N/A').trim();
    final firstName = profile?['first_name']?.toString() ?? '';
    final lastName = profile?['last_name']?.toString() ?? '';

    return SettingsSectionCard(
      icon: LucideIcons.user,
      iconGradient: const [Color(0xFF7C3AED), Color(0xFF4F46E5)],
      title: 'Account Information',
      subtitle: 'Your personal account details and preferences',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsInfoTile(
            icon: LucideIcons.mail,
            label: 'Email Address',
            value: email.isEmpty ? 'Not Set' : email,
            accent: const Color(0xFF2563EB),
            bgTint: const Color(0xFFEFF6FF),
          ),
          const SizedBox(height: 10),
          SettingsInfoTile(
            icon: LucideIcons.shield,
            label: 'Account Role',
            value: role,
            accent: const Color(0xFF9333EA),
            bgTint: const Color(0xFFFAF5FF),
            customValue: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                ),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                role.isEmpty
                    ? 'N/A'
                    : '${role[0].toUpperCase()}${role.substring(1)}',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SettingsInfoTile(
                  icon: LucideIcons.user,
                  label: 'First Name',
                  value: firstName,
                  accent: const Color(0xFF059669),
                  bgTint: const Color(0xFFECFDF5),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SettingsInfoTile(
                  icon: LucideIcons.user,
                  label: 'Last Name',
                  value: lastName,
                  accent: const Color(0xFFD97706),
                  bgTint: const Color(0xFFFFFBEB),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 14),
          SettingsInfoTile(
            icon: LucideIcons.clock,
            label: 'Account Created',
            value: _fmtFullDate(createdAt),
            accent: const Color(0xFF475569),
            bgTint: const Color(0xFFF8FAFC),
          ),
          const SizedBox(height: 10),
          SettingsInfoTile(
            icon: LucideIcons.sparkles,
            label: 'App & Software Version',
            value: appVersion,
            accent: const Color(0xFF4F46E5),
            bgTint: const Color(0xFFEEF2FF),
            customValue: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  appVersion,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1FAE5),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Production Build',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF047857),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              final status = await AppUpdateService.checkForUpdates();
              if (!context.mounted) return;
              if (status != null && status.isUpdateAvailable) {
                await AppUpdateService.showUpdateDialog(context, status);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    behavior: SnackBarBehavior.floating,
                    content: Text('You are on the latest version ✓'),
                  ),
                );
              }
            },
            icon: const Icon(LucideIcons.refreshCw, size: 15),
            label: const Text('Check for App Updates'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tab 2: Restaurant Information + Logo + Auto Daily Report (matching screenshot 2).
class RestaurantTabView extends StatefulWidget {
  final String restaurantId;
  final Map<String, dynamic>? restaurant;
  final Map<String, dynamic>? scheduledReport;
  final SettingsService service;
  final VoidCallback onSaved;

  const RestaurantTabView({
    super.key,
    required this.restaurantId,
    required this.restaurant,
    required this.scheduledReport,
    required this.service,
    required this.onSaved,
  });

  @override
  State<RestaurantTabView> createState() => _RestaurantTabViewState();
}

class _RestaurantTabViewState extends State<RestaurantTabView> {
  final _picker = ImagePicker();
  final _emailAddCtrl = TextEditingController();
  final _phoneAddCtrl = TextEditingController();

  bool _logoBusy = false;
  bool _savingReport = false;
  bool _reportEnabled = false;
  bool _sendWhatsapp = true;
  bool _sendEmail = true;
  String _reportTime = '19:05';
  List<String> _emails = [];
  List<String> _phones = [];

  @override
  void initState() {
    super.initState();
    _syncFromProps();
  }

  @override
  void didUpdateWidget(covariant RestaurantTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scheduledReport != widget.scheduledReport) {
      _syncFromProps();
    }
  }

  void _syncFromProps() {
    final sr = widget.scheduledReport;
    _reportEnabled = sr?['is_enabled'] as bool? ?? false;
    _sendWhatsapp = sr?['send_whatsapp'] as bool? ?? true;
    _sendEmail = sr?['send_email'] as bool? ?? true;
    _reportTime = (sr?['report_time']?.toString() ?? '19:05').substring(0, 5);
    _emails = sr?['email_addresses'] is List
        ? List<String>.from(sr!['email_addresses'] as List)
        : [];
    _phones = sr?['whatsapp_numbers'] is List
        ? List<String>.from(sr!['whatsapp_numbers'] as List)
        : [];
  }

  @override
  void dispose() {
    _emailAddCtrl.dispose();
    _phoneAddCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? AppColors.destructive : const Color(0xFF047857),
        content: Text(msg),
      ),
    );
  }

  Future<void> _uploadLogo() async {
    if (widget.restaurantId.isEmpty) return;
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (picked == null) return;
      setState(() => _logoBusy = true);
      final bytes = await picked.readAsBytes();
      final url = await widget.service.uploadLogo(
        bytes: bytes,
        fileName: picked.name,
      );
      await widget.service.updateRestaurant(
        widget.restaurantId,
        {'logo_url': url},
      );
      widget.onSaved();
      _toast('Restaurant logo updated ✓');
    } catch (e) {
      _toast('Logo upload failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  Future<void> _removeLogo() async {
    if (widget.restaurantId.isEmpty) return;
    setState(() => _logoBusy = true);
    try {
      await widget.service.updateRestaurant(
        widget.restaurantId,
        {'logo_url': null},
      );
      widget.onSaved();
      _toast('Logo removed');
    } catch (e) {
      _toast('Failed to remove logo: $e', isError: true);
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  Future<void> _saveDailyReport() async {
    if (widget.restaurantId.isEmpty) return;
    setState(() => _savingReport = true);
    try {
      await widget.service.upsertScheduledReport(widget.restaurantId, {
        'is_enabled': _reportEnabled,
        'send_whatsapp': _sendWhatsapp,
        'send_email': _sendEmail,
        'report_time': '$_reportTime:00',
        'email_addresses': _emails,
        'whatsapp_numbers': _phones,
        'timezone': 'Asia/Kolkata',
      });
      widget.onSaved();
      _toast('Auto daily report settings saved ✓');
    } catch (e) {
      _toast('Failed to save report settings: $e', isError: true);
    } finally {
      if (mounted) setState(() => _savingReport = false);
    }
  }

  String? _cachedLogoDataUri;
  Uint8List? _cachedLogoBytes;

  Widget _logoPreview(String logoUrl) {
    if (logoUrl.isEmpty) {
      return const Icon(LucideIcons.imagePlus,
          size: 28, color: Color(0xFFFDA4AF));
    }
    if (logoUrl.startsWith('data:image')) {
      final comma = logoUrl.indexOf(',');
      if (comma > 0) {
        if (_cachedLogoDataUri != logoUrl) {
          _cachedLogoDataUri = logoUrl;
          try {
            _cachedLogoBytes = base64Decode(logoUrl.substring(comma + 1));
          } catch (_) {
            _cachedLogoBytes = null;
          }
        }
        if (_cachedLogoBytes != null) {
          return Image.memory(
            _cachedLogoBytes!,
            fit: BoxFit.contain,
            cacheWidth: 256,
          );
        }
      }
    }
    return Image.network(
      logoUrl,
      fit: BoxFit.contain,
      cacheWidth: 256,
      errorBuilder: (_, _, _) => const Icon(
        LucideIcons.imagePlus,
        size: 28,
        color: Color(0xFFFDA4AF),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.restaurant;
    final logoUrl = (r?['logo_url']?.toString() ?? '').trim();
    final rating = r?['rating'];
    final reviews = (r?['total_reviews'] as num?)?.toInt() ?? 0;

    return SettingsSectionCard(
      icon: LucideIcons.building2,
      iconGradient: const [Color(0xFF0EA5E9), Color(0xFF0D9488)],
      title: 'Restaurant Information',
      subtitle: 'Your restaurant details and contact information',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Logo card
          Text(
            'Restaurant Logo',
            style: GoogleFonts.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFECDD3)),
            ),
            child: Row(
              children: [
                Container(
                  width: 68,
                  height: 68,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFDA4AF)),
                  ),
                  child: _logoPreview(logoUrl),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        logoUrl.isNotEmpty
                            ? 'Logo uploaded'
                            : 'No logo uploaded',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFBE123C),
                        ),
                      ),
                      Text(
                        'PNG, JPG or SVG. Max 2MB. Used on bills.',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: const Color(0xFFE11D48),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ElevatedButton.icon(
                            onPressed: _logoBusy ? null : _uploadLogo,
                            icon: _logoBusy
                                ? const SizedBox(
                                    width: 12,
                                    height: 12,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(LucideIcons.upload, size: 13),
                            label: Text(logoUrl.isNotEmpty ? 'Change' : 'Upload'),
                            style: ElevatedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: const Color(0xFFE11D48),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          if (logoUrl.isNotEmpty)
                            TextButton.icon(
                              onPressed: _logoBusy ? null : _removeLogo,
                              icon: const Icon(LucideIcons.trash2,
                                  size: 13, color: Color(0xFFBE123C)),
                              label: const Text(
                                'Remove',
                                style: TextStyle(color: Color(0xFFBE123C)),
                              ),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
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
          const SizedBox(height: 16),

          // Basic Info
          Text(
            'Basic Information',
            style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SettingsInfoTile(
            icon: LucideIcons.store,
            label: 'Restaurant Name',
            value: r?['name']?.toString() ?? '',
            accent: const Color(0xFF0284C7),
            bgTint: const Color(0xFFF0F9FF),
          ),
          const SizedBox(height: 8),
          SettingsInfoTile(
            icon: LucideIcons.mapPin,
            label: 'Address',
            value: r?['address']?.toString() ?? '',
            accent: const Color(0xFF9333EA),
            bgTint: const Color(0xFFFAF5FF),
          ),
          const SizedBox(height: 8),
          SettingsInfoTile(
            icon: LucideIcons.phone,
            label: 'Phone Number',
            value: r?['phone']?.toString() ?? '',
            accent: const Color(0xFF059669),
            bgTint: const Color(0xFFECFDF5),
          ),
          const SizedBox(height: 8),
          SettingsInfoTile(
            icon: LucideIcons.mail,
            label: 'Email',
            value: r?['email']?.toString() ?? '',
            accent: const Color(0xFFD97706),
            bgTint: const Color(0xFFFFFBEB),
          ),
          const SizedBox(height: 16),

          // Business Details & Editable GST Setup
          Text(
            'Business Details',
            style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          GstBillingSetupCard(
            restaurantId: widget.restaurantId,
            restaurant: r,
            service: widget.service,
            onSaved: widget.onSaved,
          ),
          const SizedBox(height: 10),
          SettingsInfoTile(
            icon: LucideIcons.fileText,
            label: 'Registration Number',
            value: r?['registration_number']?.toString() ?? '',
            accent: const Color(0xFFDB2777),
            bgTint: const Color(0xFFFDF2F8),
          ),
          const SizedBox(height: 8),
          SettingsInfoTile(
            icon: LucideIcons.badgeCheck,
            label: 'License Number',
            value: r?['license_number']?.toString() ?? '',
            accent: const Color(0xFFCA8A04),
            bgTint: const Color(0xFFFEFCE8),
          ),
          const SizedBox(height: 16),

          // Additional Info
          Text(
            'Additional Information',
            style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SettingsInfoTile(
                  icon: LucideIcons.user,
                  label: 'Owner Name',
                  value: r?['owner_name']?.toString() ?? '',
                  accent: const Color(0xFF059669),
                  bgTint: const Color(0xFFECFDF5),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SettingsInfoTile(
                  icon: LucideIcons.users,
                  label: 'Seating Capacity',
                  value: r?['seating_capacity']?.toString() ?? '',
                  accent: const Color(0xFF0891B2),
                  bgTint: const Color(0xFFECFEFF),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SettingsInfoTile(
            icon: LucideIcons.star,
            label: 'Rating',
            value: rating != null
                ? '$rating/5.0${reviews > 0 ? ' ($reviews reviews)' : ''}'
                : 'Not Rated',
            accent: const Color(0xFF475569),
            bgTint: const Color(0xFFF8FAFC),
          ),
          if ((r?['description']?.toString() ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            SettingsInfoTile(
              icon: LucideIcons.alignLeft,
              label: 'Description',
              value: r!['description'].toString(),
              accent: const Color(0xFF475569),
              bgTint: const Color(0xFFF8FAFC),
            ),
          ],
          const SizedBox(height: 16),

          // Auto Daily Report Card (no overlapping switches!)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFFED7AA)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsSwitchTile(
                  icon: LucideIcons.barChart2,
                  title: 'Auto Daily Report',
                  subtitle:
                      'Send end-of-day sales summary via WhatsApp & Email (IST)',
                  value: _reportEnabled,
                  activeColor: const Color(0xFFEA580C),
                  bgTint: Colors.white,
                  onChanged: (v) => setState(() => _reportEnabled = v),
                ),
                const SizedBox(height: 10),
                InkWell(
                  onTap: () async {
                    final parts = _reportTime.split(':');
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: int.tryParse(parts.first) ?? 19,
                        minute: parts.length > 1
                            ? (int.tryParse(parts[1]) ?? 5)
                            : 5,
                      ),
                    );
                    if (picked != null) {
                      setState(() {
                        _reportTime =
                            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                      });
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.clock,
                            size: 16, color: Color(0xFFEA580C)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Report Send Time: $_reportTime IST',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SettingsSwitchTile(
                  icon: LucideIcons.messageCircle,
                  title: 'Send via WhatsApp',
                  subtitle: 'Deliver daily summary to owner WhatsApp number(s)',
                  value: _sendWhatsapp,
                  activeColor: const Color(0xFF16A34A),
                  bgTint: const Color(0xFFF0FDF4),
                  onChanged: (v) => setState(() => _sendWhatsapp = v),
                ),
                if (_sendWhatsapp) ...[
                  const SizedBox(height: 10),
                  ..._phones.asMap().entries.map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                e.value,
                                style: GoogleFonts.inter(fontSize: 12.5),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  setState(() => _phones.removeAt(e.key)),
                              icon: const Icon(
                                LucideIcons.trash2,
                                size: 15,
                                color: Color(0xFFEF4444),
                              ),
                            ),
                          ],
                        ),
                      )),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _phoneAddCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: settingsInputDecoration(
                            context,
                            hint: '9876543210',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: () {
                          final raw = _phoneAddCtrl.text.trim();
                          final hasPlus = raw.startsWith('+');
                          final digits = raw.replaceAll(RegExp(r'\D'), '');
                          final normalized = hasPlus ? '+$digits' : digits;
                          if (digits.length >= 10 &&
                              digits.length <= 15 &&
                              !_phones.contains(normalized)) {
                            setState(() {
                              _phones.add(normalized);
                              _phoneAddCtrl.clear();
                            });
                          }
                        },
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                        ),
                        icon: const Icon(LucideIcons.plus, size: 17),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                SettingsSwitchTile(
                  icon: LucideIcons.mail,
                  title: 'Send via Email',
                  subtitle: 'Deliver formatted summary report to email list',
                  value: _sendEmail,
                  activeColor: const Color(0xFF2563EB),
                  bgTint: const Color(0xFFEFF6FF),
                  onChanged: (v) => setState(() => _sendEmail = v),
                ),
                if (_sendEmail) ...[
                  const SizedBox(height: 10),
                  ..._emails.asMap().entries.map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(e.value,
                                  style: GoogleFonts.inter(fontSize: 12.5)),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  setState(() => _emails.removeAt(e.key)),
                              icon: const Icon(LucideIcons.trash2,
                                  size: 15, color: Color(0xFFEF4444)),
                            ),
                          ],
                        ),
                      )),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _emailAddCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: settingsInputDecoration(
                            context,
                            hint: 'owner@restaurant.com',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: () {
                          final v = _emailAddCtrl.text.trim();
                          if (v.contains('@') && !_emails.contains(v)) {
                            setState(() {
                              _emails.add(v);
                              _emailAddCtrl.clear();
                            });
                          }
                        },
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFEA580C),
                        ),
                        icon: const Icon(LucideIcons.plus, size: 17),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _savingReport ? null : _saveDailyReport,
                  icon: _savingReport
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(LucideIcons.checkCircle2, size: 16),
                  label: const Text('Save Report Schedule'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SettingsInfoTile(
            icon: LucideIcons.calendar,
            label: 'Restaurant Created',
            value: _fmtFullDate(r?['created_at']),
            accent: const Color(0xFF475569),
            bgTint: const Color(0xFFF8FAFC),
          ),
        ],
      ),
    );
  }
}

/// Tab 3: Subscription Details (matching screenshot 3).
class SubscriptionTabView extends StatelessWidget {
  final Map<String, dynamic>? subscription;

  const SubscriptionTabView({super.key, required this.subscription});

  @override
  Widget build(BuildContext context) {
    final plan = subscription?['subscription_plans'] is Map
        ? Map<String, dynamic>.from(subscription!['subscription_plans'] as Map)
        : null;
    final planName = plan?['name']?.toString() ?? 'Standard Plan';
    final price = plan?['price']?.toString() ?? 'N/A';
    final features = plan?['features'] is List
        ? List<String>.from(
            (plan!['features'] as List).map((e) => e.toString()),
          )
        : <String>[];

    return SettingsSectionCard(
      icon: LucideIcons.creditCard,
      iconGradient: const [Color(0xFF10B981), Color(0xFF059669)],
      title: 'Subscription Details',
      subtitle: 'Your current plan and billing information',
      child: subscription == null
          ? Text(
              'No active subscription record found for this outlet.',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: context.mutedTextColor,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF6366F1),
                        Color(0xFF9333EA),
                        Color(0xFFEC4899),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(LucideIcons.star,
                                  size: 18, color: Color(0xFFFDE047)),
                              const SizedBox(width: 6),
                              Text(
                                'Current Plan',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '₹$price / mo',
                            style: GoogleFonts.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        planName,
                        style: GoogleFonts.poppins(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF22C55E),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.checkCircle2,
                                size: 14, color: Colors.white),
                            SizedBox(width: 5),
                            Text(
                              'Active',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SettingsInfoTile(
                  icon: LucideIcons.calendar,
                  label: 'Current Period Start',
                  value: _fmtFullDate(subscription?['current_period_start']),
                  accent: const Color(0xFF2563EB),
                  bgTint: const Color(0xFFEFF6FF),
                ),
                const SizedBox(height: 8),
                SettingsInfoTile(
                  icon: LucideIcons.calendar,
                  label: 'Current Period End',
                  value: _fmtFullDate(subscription?['current_period_end']),
                  accent: const Color(0xFF9333EA),
                  bgTint: const Color(0xFFFAF5FF),
                ),
                if (features.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '✨ Plan Features',
                          style: GoogleFonts.poppins(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF047857),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...features.map((f) => Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Row(
                                children: [
                                  const Icon(LucideIcons.checkCircle2,
                                      size: 15, color: Color(0xFF10B981)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      f,
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF0F172A),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

/// Editable Swadeshi-styled GST & Billing Setup Card.
/// Syncs directly to `restaurants` + `AccessController`.
class GstBillingSetupCard extends StatefulWidget {
  final String restaurantId;
  final Map<String, dynamic>? restaurant;
  final SettingsService service;
  final VoidCallback onSaved;

  const GstBillingSetupCard({
    super.key,
    required this.restaurantId,
    required this.restaurant,
    required this.service,
    required this.onSaved,
  });

  @override
  State<GstBillingSetupCard> createState() => _GstBillingSetupCardState();
}

class _GstBillingSetupCardState extends State<GstBillingSetupCard> {
  final _gstinCtrl = TextEditingController();
  GstRegistrationMode _mode = GstRegistrationMode.none;
  double _defaultRate = 5.0;
  bool _pricesIncludeTax = true;
  String _stateCode = '27-Maharashtra';
  bool _showBuyerGstin = false;
  bool _saving = false;
  bool _dirty = false;
  int _editGen = 0;

  void _markDirty() {
    _dirty = true;
    _editGen++;
  }

  @override
  void initState() {
    super.initState();
    _syncFromSource();
  }

  @override
  void didUpdateWidget(covariant GstBillingSetupCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restaurantId != widget.restaurantId) {
      _dirty = false;
      _editGen++;
      _syncFromSource();
    } else if (!_dirty && oldWidget.restaurant != widget.restaurant) {
      _syncFromSource();
    }
  }

  void _syncFromSource() {
    final access = AccessController();
    final mapId = widget.restaurant?['id']?.toString().trim() ?? '';
    final hasMatchingMap = widget.restaurant != null &&
        (mapId.isEmpty || mapId == widget.restaurantId);
    final hasMatchingAccess =
        widget.restaurantId.isNotEmpty && access.restaurantId == widget.restaurantId;
    final s = hasMatchingMap
        ? GstSettings.fromRestaurantMap(widget.restaurant)
        : hasMatchingAccess
            ? GstSettings.fromAccessController()
            : const GstSettings();
    _mode = s.mode;
    _gstinCtrl.text = s.gstin;
    _defaultRate = (s.defaultGstRate == 5 ||
            s.defaultGstRate == 12 ||
            s.defaultGstRate == 18 ||
            s.defaultGstRate == 28)
        ? s.defaultGstRate
        : 5.0;
    _pricesIncludeTax = s.pricesIncludeTax;
    _stateCode = INDIAN_STATES.contains(s.stateCode)
        ? s.stateCode
        : '27-Maharashtra';
    _showBuyerGstin = s.showBuyerGstinOnPos;
  }

  @override
  void dispose() {
    _gstinCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? AppColors.destructive : SwadeshiFinColors.emerald,
        content: Text(msg),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    if (widget.restaurantId.isEmpty) {
      _toast('No active restaurant selected.', isError: true);
      return;
    }
    final savedRestaurantId = widget.restaurantId;
    final saveEditGen = _editGen;
    final snapshotMode = _mode;
    final snapshotGstin = _gstinCtrl.text.trim().toUpperCase();
    final snapshotRate = _defaultRate;
    final snapshotInclusive = _pricesIncludeTax;
    final snapshotState = _stateCode;
    final snapshotShowBuyer = _showBuyerGstin;
    final dbGstin = snapshotMode == GstRegistrationMode.none
        ? (snapshotGstin.isEmpty ? null : snapshotGstin)
        : snapshotGstin;

    if (snapshotMode != GstRegistrationMode.none &&
        !isValidGstin(snapshotGstin)) {
      _toast(
        'Enter a valid 15-character GSTIN (e.g. 27AABCK4821F1Z3).',
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.service.updateRestaurantGstSettings(
        savedRestaurantId,
        gstin: dbGstin,
        registrationType: snapshotMode.dbValue,
        defaultGstRate: snapshotRate,
        pricesIncludeTax: snapshotInclusive,
        stateCode: snapshotState,
        showBuyerGstinOnPos: snapshotShowBuyer,
      );
      if (AccessController().restaurantId == savedRestaurantId) {
        AccessController().updateGstSettings(
          gstin: snapshotGstin,
          registrationType: snapshotMode.dbValue,
          defaultGstRate: snapshotRate,
          pricesIncludeTax: snapshotInclusive,
          stateCode: snapshotState,
          showBuyerGstinOnPos: snapshotShowBuyer,
        );
      }
      final sameRestaurant = mounted && widget.restaurantId == savedRestaurantId;
      final stillClean = sameRestaurant && _editGen == saveEditGen;
      if (stillClean) setState(() => _dirty = false);
      widget.onSaved();
      _toast(
        !sameRestaurant
            ? 'Saved settings for previous restaurant'
            : (stillClean
                ? 'GST & Billing settings saved'
                : 'Saved previous values. Tap Save again to apply newer edits.'),
      );
    } catch (e) {
      _toast('Save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cleanedGstin = _gstinCtrl.text.trim().toUpperCase();
    final gstinValid = isValidGstin(cleanedGstin);
    final sample = calculateBillTax(
      amount: 200,
      rate: _mode == GstRegistrationMode.regular ? _defaultRate : 0,
      inclusive: _pricesIncludeTax,
      registrationType: _mode.dbValue,
    );
    final isDark = context.isDark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 520;
        final modeItems = [
          (
            mode: GstRegistrationMode.none,
            title: 'Non-GST Cafe',
            badge: 'Small Cafe',
            desc: '₹0 tax on bills. Prints Bill of Supply & tracks ₹20L cap.',
            color: SwadeshiFinColors.emerald,
          ),
          (
            mode: GstRegistrationMode.composition,
            title: 'Composition 5%',
            badge: '5% Flat',
            desc: 'No buyer tax. Pay 5% (2.5% CGST + 2.5% SGST). Quarterly CMP-08 (no ITC).',
            color: const Color(0xFFB45309),
          ),
          (
            mode: GstRegistrationMode.regular,
            title: 'Regular GST',
            badge: 'Most Restaurants',
            desc: 'CGST/SGST bills, GSTR-1, GSTR-3B & HSN summary.',
            color: SwadeshiFinColors.navy,
          ),
        ];

        Widget buildModeCard(
          ({
            GstRegistrationMode mode,
            String title,
            String badge,
            String desc,
            Color color,
          }) item,
        ) {
          final active = _mode == item.mode;
          final activeBg = isDark
              ? item.color.withValues(alpha: 0.2)
              : item.color.withValues(alpha: 0.08);
          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() {
              _mode = item.mode;
              _markDirty();
            }),
            child: Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: active ? activeBg : context.surfaceMutedColor.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: active ? item.color : context.borderColor,
                  width: active ? 1.8 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: item.color,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            item.badge,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        active
                            ? LucideIcons.checkCircle2
                            : LucideIcons.circle,
                        size: 16,
                        color: active ? item.color : context.mutedTextColor,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.desc,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      height: 1.3,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 3.5,
                decoration: const BoxDecoration(
                  gradient: SwadeshiFinColors.orangeGradient,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            gradient: SwadeshiFinColors.navyGradient,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            LucideIcons.landmark,
                            size: 17,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'GST & Billing Setup',
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: context.textColor,
                                ),
                              ),
                              Text(
                                'Controls Web POS, QuickServe, Mobile & GST Reports',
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
                    const SizedBox(height: 12),

                    // 3 Registration Mode Cards
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (int i = 0; i < modeItems.length; i++) ...[
                            Expanded(child: buildModeCard(modeItems[i])),
                            if (i < modeItems.length - 1)
                              const SizedBox(width: 8),
                          ],
                        ],
                      )
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int i = 0; i < modeItems.length; i++) ...[
                            buildModeCard(modeItems[i]),
                            if (i < modeItems.length - 1)
                              const SizedBox(height: 8),
                          ],
                        ],
                      ),

                    // GSTIN & State Code when registered
                    if (_mode != GstRegistrationMode.none) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Restaurant GSTIN (15 characters)',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _gstinCtrl,
                        maxLength: 15,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (v) {
                          final upper = v.toUpperCase();
                          if (upper != v) {
                            final offset = _gstinCtrl.selection.baseOffset
                                .clamp(0, upper.length);
                            _gstinCtrl.value = TextEditingValue(
                              text: upper,
                              selection: TextSelection.collapsed(offset: offset),
                            );
                          }
                          final derived = deriveStateCodeFromGstin(upper);
                          setState(() {
                            _markDirty();
                            if (derived != null) _stateCode = derived;
                          });
                        },
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                        decoration: settingsInputDecoration(
                          context,
                          hint: '27AABCK4821F1Z3',
                          prefixIcon: Icon(
                            gstinValid
                                ? LucideIcons.checkCircle2
                                : LucideIcons.shield,
                            size: 16,
                            color: gstinValid
                                ? SwadeshiFinColors.emerald
                                : context.mutedTextColor,
                          ),
                        ).copyWith(counterText: ''),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        gstinValid
                            ? '✓ Valid GSTIN format'
                            : 'Enter 15-character GSTIN (e.g. 27AABCK4821F1Z3)',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: gstinValid
                              ? SwadeshiFinColors.emerald
                              : SwadeshiFinColors.rose,
                        ),
                      ),
                    ],

                    // State selector stays available in ALL modes (drives ₹10L/₹20L & ₹75L/₹1.5 Cr thresholds)
                    const SizedBox(height: 12),
                    Text(
                      'State / Place of Supply',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: _stateCode,
                      isExpanded: true,
                      decoration: settingsInputDecoration(
                        context,
                        hint: 'Select state',
                      ),
                      items: INDIAN_STATES
                          .map(
                            (s) => DropdownMenuItem<String>(
                              value: s,
                              child: Text(
                                s,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _stateCode = v;
                            _markDirty();
                          });
                        }
                      },
                    ),

                    if (_mode != GstRegistrationMode.none) ...[
                    ],

                    // Regular GST rate + Inclusive/Exclusive + Buyer GSTIN
                    if (_mode == GstRegistrationMode.regular) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Default GST Rate',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Builder(
                        builder: (context) {
                          final rateOptions = [
                            (rate: 5.0, label: '5% Food', sub: 'No ITC'),
                            (rate: 12.0, label: '12%', sub: 'Standard'),
                            (rate: 18.0, label: '18%', sub: 'With ITC'),
                            if (_defaultRate == 28.0)
                              (rate: 28.0, label: '28%', sub: 'With ITC'),
                          ];
                          return Row(
                            children: [
                              for (int i = 0; i < rateOptions.length; i++) ...[
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(11),
                                    onTap: () => setState(() {
                                      _defaultRate = rateOptions[i].rate;
                                      _markDirty();
                                    }),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 9,
                                        horizontal: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _defaultRate == rateOptions[i].rate
                                            ? SwadeshiFinColors.navy
                                            : context.surfaceMutedColor.withValues(alpha: 0.5),
                                        borderRadius: BorderRadius.circular(11),
                                        border: Border.all(
                                          color: _defaultRate == rateOptions[i].rate
                                              ? SwadeshiFinColors.navy
                                              : context.borderColor,
                                        ),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            rateOptions[i].label,
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.poppins(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: _defaultRate == rateOptions[i].rate
                                                  ? Colors.white
                                                  : context.textColor,
                                            ),
                                          ),
                                          Text(
                                            rateOptions[i].sub,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 10,
                                              color: _defaultRate == rateOptions[i].rate
                                                  ? Colors.white70
                                                  : context.mutedTextColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                if (i < rateOptions.length - 1)
                                  const SizedBox(width: 6),
                              ],
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Menu Prices Include GST?',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          for (final inc in const [true, false]) ...[
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(11),
                                onTap: () => setState(() {
                                  _pricesIncludeTax = inc;
                                  _markDirty();
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _pricesIncludeTax == inc
                                        ? SwadeshiFinColors.orangeDeep
                                        : context.surfaceMutedColor.withValues(alpha: 0.5),
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: _pricesIncludeTax == inc
                                          ? SwadeshiFinColors.orangeDeep
                                          : context.borderColor,
                                    ),
                                  ),
                                  child: Text(
                                    inc ? 'Inclusive (MRP)' : 'Exclusive (+ GST)',
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: _pricesIncludeTax == inc
                                          ? Colors.white
                                          : context.textColor,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (inc) const SizedBox(width: 8),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? SwadeshiFinColors.navy.withValues(alpha: 0.25)
                              : const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: SwadeshiFinColors.blue.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          'Sample ₹200 Paneer Masala → Taxable ${fmtInr(sample.taxable, exact: true)} + Tax ${fmtInr(sample.tax, exact: true)} = ${fmtInr(sample.total, exact: true)}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? Colors.white
                                : SwadeshiFinColors.navyDark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SettingsSwitchTile(
                        icon: LucideIcons.fileText,
                        title: 'Optional Buyer GSTIN on POS',
                        subtitle:
                            'Show B2B customer GSTIN field at checkout for tax invoices',
                        value: _showBuyerGstin,
                        activeColor: SwadeshiFinColors.navy,
                        onChanged: (v) => setState(() {
                          _showBuyerGstin = v;
                          _markDirty();
                        }),
                      ),
                    ],

                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(LucideIcons.checkCircle2, size: 16),
                      label: const Text('Save GST Settings'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.orangeDeep,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
