import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/theme/app_theme.dart';

class KdsPalette {
  static const Color navyDark = Color(0xFF0F2547);
  static const Color navy = Color(0xFF1E3A8A);
  static const Color navyBright = Color(0xFF1D4ED8);
  static const Color orange = Color(0xFFF97316);
  static const Color orangeDeep = Color(0xFFEA580C);
  static const Color emerald = Color(0xFF059669);
  static const Color emeraldDeep = Color(0xFF047857);
  static const Color amber = Color(0xFFD97706);
  static const Color rose = Color(0xFFDC2626);

  static const LinearGradient navyGradient = LinearGradient(
    colors: [navyDark, navy, navyBright],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient orangeGradient = LinearGradient(
    colors: [orange, orangeDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient emeraldGradient = LinearGradient(
    colors: [emerald, emeraldDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient roseGradient = LinearGradient(
    colors: [Color(0xFFEF4444), rose],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

const List<String> kKdsStations = [
  'All',
  'Grill',
  'Fryer',
  'Salad & Cold',
  'Drinks',
  'Dessert',
  'Expo',
];

const List<(String, String)> kKdsDateRanges = [
  ('today', 'Today'),
  ('yesterday', 'Yesterday'),
  ('last7days', '7 Days'),
  ('thisMonth', 'Month'),
  ('all', 'All'),
];

class KdsLanguageOption {
  final String code;
  final String name;
  final String nativeName;
  final String sample;
  const KdsLanguageOption(this.code, this.name, this.nativeName, this.sample);
}

const List<KdsLanguageOption> kKdsLanguages = [
  KdsLanguageOption('mr', 'Marathi', 'मराठी', 'नवीन ऑर्डर: टेबल 3, दोन पनीर मसाला, तीन बटर नान'),
  KdsLanguageOption('hi', 'Hindi', 'हिन्दी', 'नया आर्डर: टेबल 3, दो पनीर मसाला, तीन बटर नान'),
  KdsLanguageOption('gu', 'Gujarati', 'ગુજરાતી', 'નવો ઓર્ડર: ટેબલ 3, બે પનીર મસાલા, ત્રણ બટર નાન'),
  KdsLanguageOption('bn', 'Bengali', 'বাংলা', 'নতুন অর্ডার: টেবিল 3, দুই পনির মাসালা, তিন বাটার নান'),
  KdsLanguageOption('te', 'Telugu', 'తెలుగు', 'కొత్త ఆర్డర్: టేబుల్ 3, రెండు పనీర్ మసాలా, మూడు బటర్ నాన్'),
  KdsLanguageOption('ta', 'Tamil', 'தமிழ்', 'புதிய ஆர்டர்: டேபிள் 3, இரண்டு பன்னீர் மசாலா'),
  KdsLanguageOption('kn', 'Kannada', 'ಕನ್ನಡ', 'ಹೊಸ ಆರ್ಡರ್: ಟೇಬಲ್ 3, ಎರಡು ಪನೀರ್ ಮಸಾಲಾ'),
  KdsLanguageOption('ml', 'Malayalam', 'മലയാളം', 'പുതിയ ഓർഡർ: ടേബിൾ 3, രണ്ട് പനീർ മസാല'),
  KdsLanguageOption('pa', 'Punjabi', 'ਪੰਜਾਬੀ', 'ਨਵਾਂ ਆਰਡਰ: ਟੇਬਲ 3, ਦੋ ਪਨੀਰ ਮਸਾਲਾ'),
  KdsLanguageOption('raj', 'Rajasthani', 'राजस्थानी', 'नयो आर्डर: टेबल 3, दो पनीर मसाला'),
  KdsLanguageOption('en', 'English (India)', 'English', 'New Order: Table 3, Two Paneer Masala, Three Butter Naan'),
];

bool isAllergyNote(String note) =>
    RegExp(r'allerg|gluten|dairy|nut|vegan|jain|vegetarian', caseSensitive: false)
        .hasMatch(note);

String formatLiveElapsed(int totalSeconds) {
  final safe = totalSeconds < 0 ? 0 : totalSeconds;
  final mins = safe ~/ 60;
  final secs = safe % 60;
  if (mins >= 60) {
    final hrs = mins ~/ 60;
    final remMins = mins % 60;
    return '${hrs}h ${remMins.toString().padLeft(2, '0')}m';
  }
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
}

/// Returns 'ok' (<10m), 'warn' (10-19m), or 'critical' (>=20m) for active tickets.
String kdsAgingTier(int elapsedMinutes, String status) {
  if (status == 'ready' || status == 'completed') return 'ok';
  if (elapsedMinutes >= 20) return 'critical';
  if (elapsedMinutes >= 10) return 'warn';
  return 'ok';
}

bool kdsStationMatches(Map<String, dynamic> ticket, String selectedStation) {
  if (selectedStation == 'All') return true;
  final target = selectedStation.toLowerCase();
  final tStation = (ticket['station'] ?? '').toString().toLowerCase();
  if (tStation == target || tStation.contains(target.split(' ').first)) {
    return true;
  }
  final items = ticket['items'];
  if (items is List) {
    for (final it in items) {
      if (it is Map) {
        final s = (it['station'] ?? '').toString().toLowerCase();
        if (s == target || s.contains(target.split(' ').first)) return true;
      }
    }
  }
  return false;
}

/// Aggregates unchecked remaining item quantities across active new/prep tickets.
List<MapEntry<String, int>> computeAllDayPrep(List<Map<String, dynamic>> tickets) {
  final counts = <String, int>{};
  for (final t in tickets) {
    final st = (t['status'] ?? '').toString().toLowerCase();
    if (st == 'ready' || st == 'completed') continue;
    final items = t['items'];
    if (items is! List) continue;
    final completion = t['completionStatus'] is List
        ? List<bool>.from((t['completionStatus'] as List).map((e) => e == true))
        : const <bool>[];
    for (var i = 0; i < items.length; i++) {
      if (i < completion.length && completion[i]) continue;
      final it = items[i];
      if (it is! Map) continue;
      final name = (it['name'] ?? 'Item').toString().trim();
      final qtyRaw = it['qty'] ?? it['quantity'] ?? 1;
      final qty = qtyRaw is num ? qtyRaw.toInt() : (int.tryParse(qtyRaw.toString()) ?? 1);
      if (name.isEmpty || qty <= 0) continue;
      counts[name] = (counts[name] ?? 0) + qty;
    }
  }
  final entries = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return entries;
}

class KdsAllDayCard extends StatelessWidget {
  final List<MapEntry<String, int>> items;
  final bool darkSurface;
  final double? maxBodyHeight;

  const KdsAllDayCard({
    super.key,
    required this.items,
    this.darkSurface = false,
    this.maxBodyHeight,
  });

  @override
  Widget build(BuildContext context) {
    final total = items.fold<int>(0, (s, e) => s + e.value);
    final bg = darkSurface ? const Color(0xFF101C31) : context.cardColor;
    final border = darkSurface ? Colors.white12 : context.borderColor;
    final textCol = darkSurface ? Colors.white : context.textColor;
    final tileBg = darkSurface ? const Color(0xFF15243D) : context.surfaceMutedColor;

    final bodyContent = Padding(
      padding: const EdgeInsets.all(10),
      child: items.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'All active items completed ✓',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
              ),
            )
          : Wrap(
              spacing: 8,
              runSpacing: 8,
              children: items.map((entry) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: tileBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          entry.key,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: textCol,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          gradient: KdsPalette.orangeGradient,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${entry.value}×',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(gradient: KdsPalette.navyGradient),
            child: Row(
              children: [
                const Icon(LucideIcons.clipboardList, size: 16, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'All-Day Batch Prep',
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        'Remaining dishes across New & Prep tickets',
                        style: GoogleFonts.inter(fontSize: 10.5, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$total left',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (maxBodyHeight != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxBodyHeight!),
              child: SingleChildScrollView(child: bodyContent),
            )
          else
            bodyContent,
        ],
      ),
    );
  }
}

class KdsVoiceSettingsSheet extends StatefulWidget {
  final bool soundEnabled;
  final bool overdueEnabled;
  final String languageCode;
  final double speechRate;
  final void Function({
    required bool soundEnabled,
    required bool overdueEnabled,
    required String languageCode,
    required double speechRate,
  }) onChanged;

  const KdsVoiceSettingsSheet({
    super.key,
    required this.soundEnabled,
    required this.overdueEnabled,
    required this.languageCode,
    required this.speechRate,
    required this.onChanged,
  });

  @override
  State<KdsVoiceSettingsSheet> createState() => _KdsVoiceSettingsSheetState();
}

class _KdsVoiceSettingsSheetState extends State<KdsVoiceSettingsSheet> {
  late bool _sound;
  late bool _overdue;
  late String _lang;
  late double _rate;

  @override
  void initState() {
    super.initState();
    _sound = widget.soundEnabled;
    _overdue = widget.overdueEnabled;
    _lang = widget.languageCode;
    _rate = widget.speechRate;
  }

  Future<void> _emitAndPersist() async {
    widget.onChanged(
      soundEnabled: _sound,
      overdueEnabled: _overdue,
      languageCode: _lang,
      speechRate: _rate,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('kds_sound_enabled', _sound);
      await prefs.setBool('kds_overdue_alert', _overdue);
      await prefs.setString('kds_voice_lang', _lang);
      await prefs.setDouble('kds_voice_rate', _rate);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final langObj = kKdsLanguages.firstWhere(
      (l) => l.code == _lang,
      orElse: () => kKdsLanguages.last,
    );

    return Container(
      margin: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
            decoration: const BoxDecoration(
              gradient: KdsPalette.navyGradient,
              border: Border(bottom: BorderSide(color: KdsPalette.orange, width: 3)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: KdsPalette.orangeGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(LucideIcons.mic, size: 18, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Kitchen Alerts & Voice (11 Langs)',
                        style: GoogleFonts.poppins(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        'System alert chimes, haptics & regional callout prefs',
                        style: GoogleFonts.inter(fontSize: 11, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.x, color: Colors.white, size: 18),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Column(
                      children: [
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: _sound,
                          activeThumbColor: KdsPalette.emerald,
                          title: const Text('Master KDS Sound & Haptics', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                          subtitle: const Text('Alert chime + vibration on new/late tickets', style: TextStyle(fontSize: 10.5)),
                          onChanged: (v) {
                            setState(() => _sound = v);
                            _emitAndPersist();
                          },
                        ),
                        const Divider(height: 8),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: _overdue,
                          activeThumbColor: KdsPalette.rose,
                          title: const Text('Overdue Order Siren (>20m)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                          subtitle: const Text('Periodic alert when ticket exceeds 20 min', style: TextStyle(fontSize: 10.5)),
                          onChanged: !_sound
                              ? null
                              : (v) {
                                  setState(() => _overdue = v);
                                  _emitAndPersist();
                                },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _lang,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Preferred Language (Web/TV Voice Sync)',
                      isDense: true,
                    ),
                    items: kKdsLanguages
                        .map((l) => DropdownMenuItem(
                              value: l.code,
                              child: Text('${l.name} (${l.nativeName})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _lang = v);
                      _emitAndPersist();
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Speech Rate Preference', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: context.textColor)),
                      Text('${_rate.toStringAsFixed(1)}×', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w800, color: KdsPalette.navyBright)),
                    ],
                  ),
                  Slider(
                    value: _rate,
                    min: 0.5,
                    max: 2.0,
                    divisions: 15,
                    activeColor: KdsPalette.orangeDeep,
                    onChanged: (v) {
                      setState(() => _rate = v);
                      _emitAndPersist();
                    },
                  ),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: KdsPalette.navy.withValues(alpha: context.isDark ? 0.2 : 0.06),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: KdsPalette.navy.withValues(alpha: 0.2)),
                    ),
                    child: Text(
                      'Sample (${langObj.nativeName}): "${langObj.sample}"',
                      style: GoogleFonts.inter(fontSize: 11.5, fontStyle: FontStyle.italic, color: context.textColor),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Note: Mobile uses built-in system alert chime + haptics. Spoken TTS plays in Web/TV KDS browser.',
                    style: GoogleFonts.inter(fontSize: 10.5, color: context.mutedTextColor),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.heavyImpact();
                      SystemSound.play(SystemSoundType.alert);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: KdsPalette.orangeDeep,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(LucideIcons.volume2, size: 16),
                    label: const Text('Test Alert Chime & Haptic'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class KdsHelpSheet extends StatelessWidget {
  const KdsHelpSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
            decoration: const BoxDecoration(
              gradient: KdsPalette.navyGradient,
              border: Border(bottom: BorderSide(color: KdsPalette.orange, width: 3)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.helpCircle, size: 18, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Kitchen Display Guide',
                    style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.x, color: Colors.white, size: 18),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                _HelpRow('Start Ticket', 'Moves New → Preparing and triggers auto inventory deduction (non-blocking warning on failure).'),
                _HelpRow('Mark Ready & Bump', 'Preparing → Ready keeps ticket visible for waiter pickup. Bump clears it & Undo restores it.'),
                _HelpRow('Item Controls', 'Tap item to check off, tap All Done, or use ↑/↓ arrows to reorder prep sequence.'),
                _HelpRow('Aging Thresholds', 'Green <10m · Amber WARN 10–19m · Late badge ≥15m · Rose DELAYED siren ≥20m.'),
                _HelpRow('All-Day Prep', 'Shows combined remaining quantities across New & Preparing tickets for batch cooking.'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HelpRow extends StatelessWidget {
  final String title;
  final String body;
  const _HelpRow(this.title, this.body);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: RichText(
        text: TextSpan(
          style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor, height: 1.4),
          children: [
            TextSpan(
              text: '$title: ',
              style: TextStyle(fontWeight: FontWeight.w800, color: context.textColor),
            ),
            TextSpan(text: body),
          ],
        ),
      ),
    );
  }
}
