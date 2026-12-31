import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/network/supabase_config.dart';
import '../../../../core/offline/connectivity_service.dart';
import '../../../../core/theme/app_theme.dart';

class VenueMicrositeCard extends StatefulWidget {
  const VenueMicrositeCard({super.key});

  @override
  State<VenueMicrositeCard> createState() => _VenueMicrositeCardState();
}

class _VenueMicrositeCardState extends State<VenueMicrositeCard> {
  bool _loading = true;
  bool _saving = false;
  bool _venueLandingFirst = true;
  String _themePreset = 'classic_amber';
  int _activeQrCount = 0;
  int _totalScans = 0;
  Map<String, dynamic> _rawVenueConfig = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty || !ConnectivityService().isOnline.value) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    try {
      final results = await Future.wait<dynamic>([
        SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('restaurant_settings')
              .select('venue_config')
              .eq('restaurant_id', rid)
              .maybeSingle(),
        ),
        SupabaseConfig.runRead(
          () => SupabaseConfig.client
              .from('qr_codes')
              .select('id, is_active, qr_scan_count')
              .eq('restaurant_id', rid),
        ),
      ]);

      final settingsRow = results[0] as Map<String, dynamic>?;
      final venueRaw = settingsRow?['venue_config'];
      final venueMap = venueRaw is Map
          ? Map<String, dynamic>.from(venueRaw)
          : <String, dynamic>{};

      final qrRows = List<Map<String, dynamic>>.from(results[1] as List);
      var active = 0;
      var scans = 0;
      for (final q in qrRows) {
        if (q['is_active'] == true) active++;
        scans += (q['qr_scan_count'] as num?)?.toInt() ?? 0;
      }

      if (!mounted) return;
      setState(() {
        _rawVenueConfig = venueMap;
        _venueLandingFirst = (venueMap['venue_landing_first'] as bool?) ?? true;
        _themePreset = venueMap['theme_preset']?.toString() ?? 'classic_amber';
        _activeQrCount = active;
        _totalScans = scans;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleLandingFirst(bool value) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() {
      _venueLandingFirst = value;
      _saving = true;
    });

    final updated = Map<String, dynamic>.from(_rawVenueConfig)
      ..['venue_landing_first'] = value;

    try {
      await SupabaseConfig.client.from('restaurant_settings').upsert(
        {
          'restaurant_id': rid,
          'venue_config': updated,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'restaurant_id',
      );
      if (!mounted) return;
      setState(() {
        _rawVenueConfig = updated;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            value
                ? 'QR/NFC opens Venue Microsite first ✓'
                : 'QR/NFC opens Digital Menu directly ✓',
          ),
          backgroundColor: AppColors.available,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _venueLandingFirst = !value;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update venue setting: $e'),
          backgroundColor: AppColors.destructive,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rid = AccessController().restaurantId ?? '';
    final micrositeUrl = rid.isNotEmpty
        ? 'https://swadeshisolutions.co.in/qr/$rid/Table-1?src=nfc'
        : 'https://swadeshisolutions.co.in';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                  ),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(LucideIcons.globe,
                    color: Colors.white, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NFC / QR Venue Microsite',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '$_activeQrCount active QR codes • $_totalScans scans • $_themePreset',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_loading)
            const LinearProgressIndicator(minHeight: 2)
          else ...[
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _venueLandingFirst,
              onChanged: _saving ? null : _toggleLandingFirst,
              activeTrackColor: AppColors.primary,
              title: Text(
                'Show Venue Landing First on Scan',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
              ),
              subtitle: Text(
                'Guests see gallery, amenities & menu CTA on NFC/QR tap',
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: context.mutedTextColor,
                ),
              ),
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: micrositeUrl));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Sample NFC/QR link copied ✓'),
                    backgroundColor: AppColors.available,
                  ),
                );
              },
              icon: const Icon(LucideIcons.copy, size: 15),
              label: const Text('Copy NFC/QR Landing Link'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 40),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
