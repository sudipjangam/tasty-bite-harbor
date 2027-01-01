import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/customer_model.dart';

String escapeCsvCell(String value) => '"${value.replaceAll('"', '""')}"';

String formatTierNumber(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

// ---------------------------------------------------------------------------
// 1. Enrollment QR Code Sheet
// ---------------------------------------------------------------------------
class EnrollmentQrSheet extends StatefulWidget {
  final String restaurantSlug;
  final String restaurantName;
  final Future<String?> Function()? onEnsureSlug;

  const EnrollmentQrSheet({
    super.key,
    required this.restaurantSlug,
    required this.restaurantName,
    this.onEnsureSlug,
  });

  @override
  State<EnrollmentQrSheet> createState() => _EnrollmentQrSheetState();
}

class _EnrollmentQrSheetState extends State<EnrollmentQrSheet> {
  double _size = 200;
  late String _resolvedSlug;
  bool _loadingSlug = false;
  bool _slugFailed = false;

  @override
  void initState() {
    super.initState();
    _resolvedSlug = widget.restaurantSlug.trim();
    if (_resolvedSlug.isEmpty && widget.onEnsureSlug != null) {
      _resolveSlug();
    }
  }

  Future<void> _resolveSlug() async {
    if (widget.onEnsureSlug == null) return;
    setState(() {
      _loadingSlug = true;
      _slugFailed = false;
    });
    final slug = await widget.onEnsureSlug!();
    if (!mounted) return;
    setState(() {
      _resolvedSlug = (slug ?? '').trim();
      _loadingSlug = false;
      _slugFailed = _resolvedSlug.isEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fallbackSlug = widget.restaurantName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final slug = _resolvedSlug.isNotEmpty
        ? _resolvedSlug
        : (widget.onEnsureSlug == null ? fallbackSlug : '');
    final hasValidSlug = slug.isNotEmpty;
    final link = hasValidSlug ? 'https://swadeshisolutions.co.in/enroll/$slug' : '';

    return _SheetShell(
      title: 'Enrollment QR Code',
      subtitle: 'Guests scan to join loyalty instantly',
      gradient: CustomerPalette.heroGradient,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: CustomerPalette.navy, width: 2),
            ),
            child: _loadingSlug
                ? SizedBox(
                    width: _size,
                    height: _size,
                    child: const Center(child: CircularProgressIndicator()),
                  )
                : !hasValidSlug
                    ? SizedBox(
                        width: _size,
                        height: _size,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(LucideIcons.alertCircle, color: CustomerPalette.rose),
                            const SizedBox(height: 8),
                            Text(
                              _slugFailed
                                  ? 'Could not generate enrollment slug.'
                                  : 'Enrollment slug unavailable.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(fontSize: 11, color: CustomerPalette.navyDark),
                            ),
                            if (widget.onEnsureSlug != null) ...[
                              const SizedBox(height: 8),
                              TextButton(onPressed: _resolveSlug, child: const Text('Retry')),
                            ],
                          ],
                        ),
                      )
                    : QrImageView(
                        data: link,
                        size: _size,
                        eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: CustomerPalette.navyDark,
                        ),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: CustomerPalette.navyDark,
                        ),
                      ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final entry in const [(128.0, '128px'), (200.0, '200px'), (240.0, '240px')])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(entry.$2),
                    selected: _size == entry.$1,
                    onSelected: (_) => setState(() => _size = entry.$1),
                    selectedColor: CustomerPalette.navy,
                    labelStyle: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _size == entry.$1 ? Colors.white : context.textColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    hasValidSlug ? link : 'Preparing enrollment link...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(fontSize: 11, color: context.textColor),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: !hasValidSlug
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: link));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Enrollment link copied!')),
                          );
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: CustomerPalette.navy,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(LucideIcons.copy, size: 13),
                  label: const Text('Copy', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '1. Place printed QR on tables or bills.\n'
              '2. Guests scan with phone camera (no app needed).\n'
              '3. Enrolled instantly with 50 welcome points.',
              style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Smart Segments Sheet
// ---------------------------------------------------------------------------
class SmartSegmentsSheet extends StatelessWidget {
  final List<CustomerModel> customers;

  const SmartSegmentsSheet({super.key, required this.customers});

  Future<void> _copySegmentCsv(BuildContext context, CustomerSegmentSummary seg) async {
    final csv = [
      'Name,Phone,Points,Total Spent,Visits',
      ...seg.customers.map(
        (c) =>
            '${escapeCsvCell(c.name)},${escapeCsvCell(c.phone ?? '')},${c.loyaltyPoints},${c.totalSpent},${c.visitCount}',
      ),
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: csv));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied ${seg.customers.length} "${seg.name}" contacts as CSV')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final segments = computeSmartSegments(customers);
    return _SheetShell(
      title: 'Smart Customer Segments',
      subtitle: 'Auto-grouped across ${customers.where((c) => !c.isWalkIn).length} registered guests',
      gradient: CustomerPalette.orangeGradient,
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: segments.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.35,
        ),
        itemBuilder: (context, idx) {
          final seg = segments[idx];
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: seg.gradient,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        seg.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${seg.customers.length}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  seg.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 10, color: Colors.white.withValues(alpha: 0.85)),
                ),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: seg.customers.isEmpty ? null : () => _copySegmentCsv(context, seg),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.22),
                      disabledBackgroundColor: Colors.white.withValues(alpha: 0.1),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    child: const Text('Copy CSV', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Loyalty Program Settings Sheet (exact approved v3 UX w/ live examples)
// ---------------------------------------------------------------------------
class LoyaltySettingsSheet extends StatefulWidget {
  final LoyaltyProgramModel initial;
  final Future<bool> Function(LoyaltyProgramModel updated) onSave;

  const LoyaltySettingsSheet({
    super.key,
    required this.initial,
    required this.onSave,
  });

  @override
  State<LoyaltySettingsSheet> createState() => _LoyaltySettingsSheetState();
}

class _LoyaltySettingsSheetState extends State<LoyaltySettingsSheet> {
  late bool _enabled;
  late final TextEditingController _spendCtrl;
  late final TextEditingController _ptsCtrl;
  late final TextEditingController _valCtrl;
  late final TextEditingController _maxPctCtrl;
  late final TextEditingController _expiryCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _enabled = widget.initial.isEnabled;
    _spendCtrl = TextEditingController(text: _numStr(widget.initial.spendThreshold));
    _ptsCtrl = TextEditingController(text: _numStr(widget.initial.pointsPerAmount));
    _valCtrl = TextEditingController(text: _numStr(widget.initial.amountPerPoint));
    _maxPctCtrl = TextEditingController(text: widget.initial.maxRedemptionPercentage.toString());
    _expiryCtrl = TextEditingController(
      text: widget.initial.pointsExpiryDays?.toString() ?? '',
    );
  }

  String _numStr(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    _spendCtrl.dispose();
    _ptsCtrl.dispose();
    _valCtrl.dispose();
    _maxPctCtrl.dispose();
    _expiryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parsedTh = double.tryParse(_spendCtrl.text.trim());
    final parsedPe = double.tryParse(_ptsCtrl.text.trim());
    final parsedPv = double.tryParse(_valCtrl.text.trim());
    final parsedMp = int.tryParse(_maxPctCtrl.text.trim());
    final expTrimmed = _expiryCtrl.text.trim();
    final expDays = expTrimmed.isEmpty ? null : int.tryParse(expTrimmed);

    final bool numbersValid = parsedTh != null &&
        parsedTh.isFinite &&
        parsedTh >= 1 &&
        parsedPe != null &&
        parsedPe.isFinite &&
        parsedPe >= 0 &&
        parsedPv != null &&
        parsedPv.isFinite &&
        parsedPv >= 0 &&
        parsedMp != null &&
        parsedMp >= 0 &&
        parsedMp <= 100 &&
        (expTrimmed.isEmpty || (expDays != null && expDays > 0));

    final th = (parsedTh != null && parsedTh.isFinite ? parsedTh : widget.initial.spendThreshold)
        .clamp(1.0, double.maxFinite);
    final pe = (parsedPe != null && parsedPe.isFinite ? parsedPe : widget.initial.pointsPerAmount)
        .clamp(0.0, double.maxFinite);
    final pv = (parsedPv != null && parsedPv.isFinite ? parsedPv : widget.initial.amountPerPoint)
        .clamp(0.0, double.maxFinite);
    final mp = (parsedMp ?? widget.initial.maxRedemptionPercentage).clamp(0, 100);
    final rawEarned = (850 ~/ th) * pe;
    final sampleEarned = rawEarned.isFinite ? rawEarned : 0.0;
    final sampleMaxOff = ((500 * mp) / 100).round();
    final rawPtsNeeded = pv > 0 ? sampleMaxOff / pv : 0.0;
    final samplePtsNeeded = rawPtsNeeded.isFinite ? rawPtsNeeded.ceil() : 0;

    return _SheetShell(
      title: 'Loyalty Program Settings',
      subtitle: 'Configure how customers earn & redeem points',
      gradient: CustomerPalette.heroGradient,
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: (_saving || (_enabled && !numbersValid))
                  ? null
                  : () async {
                      setState(() => _saving = true);
                      final updated = LoyaltyProgramModel(
                        id: widget.initial.id,
                        restaurantId: widget.initial.restaurantId,
                        isEnabled: _enabled,
                        spendThreshold: numbersValid ? th : widget.initial.spendThreshold,
                        pointsPerAmount: numbersValid ? pe : widget.initial.pointsPerAmount,
                        amountPerPoint: numbersValid ? pv : widget.initial.amountPerPoint,
                        maxRedemptionPercentage: numbersValid ? mp : widget.initial.maxRedemptionPercentage,
                        pointsExpiryDays: numbersValid
                            ? (expDays != null && expDays > 0 ? expDays : null)
                            : widget.initial.pointsExpiryDays,
                      );
                      final ok = await widget.onSave(updated);
                      if (!mounted) return;
                      if (ok) {
                        Navigator.pop(this.context);
                      } else {
                        setState(() => _saving = false);
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: CustomerPalette.orangeDeep,
                foregroundColor: Colors.white,
              ),
              child: Text(_saving ? 'Saving...' : 'Save Settings', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_enabled && !numbersValid) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: CustomerPalette.rose.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: CustomerPalette.rose),
              ),
              child: Text(
                'Enter valid finite numbers (Spend ≥ ₹1, Points ≥ 0, Value ≥ 0, Max % 0–100, Expiry blank or ≥ 1 day).',
                style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: CustomerPalette.rose),
              ),
            ),
          ],
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _enabled ? CustomerPalette.emerald : context.borderColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Loyalty Program', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: context.textColor)),
                      Text(
                        _enabled ? 'Customers earn & redeem points on every order' : 'Paused — no new points issued',
                        style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _enabled,
                  activeThumbColor: CustomerPalette.emerald,
                  onChanged: (v) => setState(() => _enabled = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Opacity(
            opacity: _enabled ? 1.0 : 0.45,
            child: IgnorePointer(
              ignoring: !_enabled,
              child: Column(
                children: [
                  _RuleCard(
                    title: 'How Points Are Earned',
                    stepLabel: 'Step 1',
                    headerGradient: CustomerPalette.heroGradient,
                    accentColor: CustomerPalette.navy,
                    ruleText:
                        'On every ₹${_numStr(th.toDouble())} spent, customer earns ${_numStr(pe.toDouble())} ${pe == 1 ? 'point' : 'points'}',
                    exampleText: 'Example: ₹850 bill → earns ${_numStr(sampleEarned.toDouble())} ${sampleEarned == 1 ? 'pt' : 'pts'}',
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _spendCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'For every ₹ (spend)', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _ptsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'Points earned', isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _RuleCard(
                    title: 'How Points Are Used',
                    stepLabel: 'Step 2',
                    headerGradient: CustomerPalette.orangeGradient,
                    accentColor: CustomerPalette.orangeDeep,
                    ruleText: '1 point = ₹${_numStr(pv.toDouble())} discount · Up to $mp% of bill',
                    exampleText: 'Example: On ₹500 bill, max ₹$sampleMaxOff off ($samplePtsNeeded pts)',
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _valCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: '1 point = ₹ ?', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _maxPctCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'Max bill % payable', isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _RuleCard(
                    title: 'Points Expiry',
                    stepLabel: 'Step 3',
                    headerGradient: CustomerPalette.emeraldGradient,
                    accentColor: CustomerPalette.emeraldDeep,
                    ruleText: expDays != null && expDays > 0
                        ? 'Points expire $expDays days after earning.'
                        : 'Points will never expire ✓',
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _expiryCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Expire after how many days?',
                            hintText: 'Leave empty = never expire',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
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

class _RuleCard extends StatelessWidget {
  final String title;
  final String stepLabel;
  final LinearGradient headerGradient;
  final Color accentColor;
  final String ruleText;
  final String? exampleText;
  final List<Widget> children;

  const _RuleCard({
    required this.title,
    required this.stepLabel,
    required this.headerGradient,
    required this.accentColor,
    required this.ruleText,
    this.exampleText,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: context.isDark ? 0.16 : 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accentColor.withValues(alpha: 0.3)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(gradient: headerGradient),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
                  child: Text(stepLabel, style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: context.cardColor,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: accentColor.withValues(alpha: 0.2)),
                  ),
                  child: Text(ruleText, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: context.textColor)),
                ),
                const SizedBox(height: 10),
                Row(children: children),
                if (exampleText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    exampleText!,
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: context.isDark ? Colors.white70 : accentColor),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Manage Loyalty Tiers Sheet (Create / Edit / Delete + Color Swatches)
// ---------------------------------------------------------------------------
class ManageTiersSheet extends StatefulWidget {
  final String restaurantId;
  final List<LoyaltyTierModel> initialTiers;
  final Future<LoyaltyTierModel?> Function(LoyaltyTierModel tier) onSaveTier;
  final Future<bool> Function(String tierId) onDeleteTier;

  const ManageTiersSheet({
    super.key,
    required this.restaurantId,
    required this.initialTiers,
    required this.onSaveTier,
    required this.onDeleteTier,
  });

  @override
  State<ManageTiersSheet> createState() => _ManageTiersSheetState();
}

class _ManageTiersSheetState extends State<ManageTiersSheet> {
  late List<LoyaltyTierModel> _tiers;
  LoyaltyTierModel? _editing;
  final _nameCtrl = TextEditingController();
  final _ptsCtrl = TextEditingController();
  final _spentCtrl = TextEditingController();
  final _visitsCtrl = TextEditingController();
  final _multCtrl = TextEditingController();
  final _orderCtrl = TextEditingController();
  final _benefitsCtrl = TextEditingController();
  String _selectedColor = CustomerPalette.tierSwatches[0].key;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _tiers = [...widget.initialTiers]
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ptsCtrl.dispose();
    _spentCtrl.dispose();
    _visitsCtrl.dispose();
    _multCtrl.dispose();
    _orderCtrl.dispose();
    _benefitsCtrl.dispose();
    super.dispose();
  }

  void _openForm(LoyaltyTierModel? existing) {
    final t = existing ??
        LoyaltyTierModel(
          id: '',
          restaurantId: widget.restaurantId,
          name: '',
          displayOrder: _tiers.length + 1,
          color: CustomerPalette.tierSwatches[_tiers.length % CustomerPalette.tierSwatches.length].key,
        );
    _nameCtrl.text = t.name;
    _ptsCtrl.text = t.pointsRequired.toString();
    _spentCtrl.text = formatTierNumber(t.minSpent);
    _visitsCtrl.text = t.minVisits.toString();
    _multCtrl.text = t.pointsMultiplier.toString();
    _orderCtrl.text = t.displayOrder.toString();
    _benefitsCtrl.text = t.benefits.join(', ');
    _selectedColor = CustomerPalette.resolveSwatch(t.color).key;
    setState(() => _editing = t);
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() => _saving = true);
    final draft = LoyaltyTierModel(
      id: _editing?.id ?? '',
      restaurantId: widget.restaurantId,
      name: name,
      pointsRequired: int.tryParse(_ptsCtrl.text.trim()) ?? 0,
      minSpent: double.tryParse(_spentCtrl.text.trim()) ?? 0,
      minVisits: int.tryParse(_visitsCtrl.text.trim()) ?? 0,
      pointsMultiplier: double.tryParse(_multCtrl.text.trim()) ?? 1,
      displayOrder: int.tryParse(_orderCtrl.text.trim()) ?? (_tiers.length + 1),
      color: _selectedColor,
      benefits: _benefitsCtrl.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
    );
    final saved = await widget.onSaveTier(draft);
    if (!mounted) return;
    if (saved == null) {
      setState(() => _saving = false);
      return;
    }
    setState(() {
      final idx = _tiers.indexWhere((x) => x.id.isNotEmpty && x.id == saved.id);
      if (idx >= 0) {
        _tiers[idx] = saved;
      } else {
        _tiers.add(saved);
      }
      _tiers.sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
      _editing = null;
      _saving = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final editing = _editing;
    if (editing != null) {
      final activeSwatch = CustomerPalette.resolveSwatch(_selectedColor);
      return _SheetShell(
        title: editing.id.isEmpty ? 'Add New Tier' : 'Edit Tier',
        subtitle: 'Set thresholds, multiplier, color & perks',
        gradient: activeSwatch.gradient,
        footer: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => setState(() => _editing = null),
                child: const Text('Cancel', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: _saving ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: CustomerPalette.orangeDeep,
                  foregroundColor: Colors.white,
                ),
                child: Text(
                  _saving ? 'Saving...' : (editing.id.isEmpty ? 'Create Tier' : 'Update Tier'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Tier Name *', isDense: true))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: _ptsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Points Required', isDense: true))),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: TextField(controller: _spentCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Min Total Spend (₹)', isDense: true))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: _visitsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Min Visits', isDense: true))),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: TextField(controller: _multCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Multiplier (×)', isDense: true))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: _orderCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Display Order', isDense: true))),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Tier Color (${activeSwatch.name})',
              style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: context.mutedTextColor),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: CustomerPalette.tierSwatches.map((sw) {
                final selected = activeSwatch.key == sw.key;
                return GestureDetector(
                  onTap: () => setState(() => _selectedColor = sw.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: sw.gradient,
                      borderRadius: BorderRadius.circular(8),
                      border: selected ? Border.all(color: CustomerPalette.orange, width: 2.5) : null,
                    ),
                    child: Text(
                      selected ? '✓ ${sw.name}' : sw.name,
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _benefitsCtrl,
              decoration: const InputDecoration(
                labelText: 'Benefits (comma-separated)',
                hintText: 'e.g. 10% discount, Free dessert on birthday',
                isDense: true,
              ),
            ),
          ],
        ),
      );
    }

    final conflict = hasTierSpendConflict(_tiers);
    return _SheetShell(
      title: 'Manage Loyalty Tiers (${_tiers.length})',
      subtitle: 'Auto-upgrade guests by spend, points & visits',
      gradient: CustomerPalette.heroGradient,
      footer: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: () => _openForm(null),
          style: ElevatedButton.styleFrom(
            backgroundColor: CustomerPalette.orangeDeep,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          icon: const Icon(LucideIcons.plus, size: 16),
          label: const Text('Add New Tier'),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (conflict) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: CustomerPalette.amber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: CustomerPalette.amber),
              ),
              child: Text(
                '⚠ Check order: a higher-order tier has a lower min spend than the tier before it.',
                style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: CustomerPalette.amberDeep),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (_tiers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No tiers configured yet. Tap "Add New Tier" below.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
              ),
            )
          else
            ..._tiers.map((t) {
              final sw = CustomerPalette.resolveSwatch(t.color);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  gradient: sw.gradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(6)),
                          child: Text('#${t.displayOrder}', style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${t.name} · ${t.pointsMultiplier}×',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                        IconButton(
                          onPressed: () => _openForm(t),
                          icon: const Icon(LucideIcons.edit2, size: 15, color: Colors.white),
                          visualDensity: VisualDensity.compact,
                        ),
                        IconButton(
                          onPressed: () async {
                            final ok = await widget.onDeleteTier(t.id);
                            if (!mounted || !ok) return;
                            setState(() => _tiers.removeWhere((x) => x.id == t.id));
                          },
                          icon: const Icon(LucideIcons.trash2, size: 15, color: Colors.white),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Min ${t.pointsRequired} pts · ₹${formatTierNumber(t.minSpent)} spend · ${t.minVisits} ${t.minVisits == 1 ? 'visit' : 'visits'}',
                      style: GoogleFonts.inter(fontSize: 11, color: Colors.white.withValues(alpha: 0.9)),
                    ),
                    if (t.benefits.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: t.benefits
                            .map((b) => Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(b, style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white)),
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 5. Merge Duplicates Sheet
// ---------------------------------------------------------------------------
class MergeDuplicatesSheet extends StatelessWidget {
  final List<CustomerModel> customers;
  final Future<bool> Function(CustomerModel primary, CustomerModel duplicate) onMerge;

  const MergeDuplicatesSheet({
    super.key,
    required this.customers,
    required this.onMerge,
  });

  @override
  Widget build(BuildContext context) {
    final groups = findDuplicatePhoneGroups(customers);
    return _SheetShell(
      title: 'Merge Duplicate Customers',
      subtitle: '${groups.length} duplicate phone group${groups.length == 1 ? '' : 's'} detected',
      gradient: CustomerPalette.amberGradient,
      child: groups.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Text(
                'No duplicate phone numbers found ✓',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: CustomerPalette.emerald),
              ),
            )
          : Column(
              children: groups.map((g) {
                g.sort((a, b) => b.totalSpent.compareTo(a.totalSpent));
                final primary = g.first;
                final dup = g[1];
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.surfaceMutedColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: CustomerPalette.amber.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                gradient: CustomerPalette.heroGradient,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('KEEP', style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white70)),
                                  Text(primary.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                                  Text('${primary.visitCount} ord · ${primary.loyaltyPoints} pts', style: GoogleFonts.inter(fontSize: 10, color: Colors.white70)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: CustomerPalette.amber.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: CustomerPalette.amber),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('MERGE', style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: CustomerPalette.amberDeep)),
                                  Text(dup.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: context.textColor)),
                                  Text('${dup.visitCount} ord · ${dup.loyaltyPoints} pts', style: GoogleFonts.inter(fontSize: 10, color: context.mutedTextColor)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: () async {
                          final ok = await onMerge(primary, dup);
                          if (ok && context.mounted) Navigator.pop(context);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: CustomerPalette.orangeDeep,
                          foregroundColor: Colors.white,
                        ),
                        child: Text('Merge into ${primary.name}'),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }
}

class _SheetShell extends StatelessWidget {
  final String title;
  final String subtitle;
  final LinearGradient gradient;
  final Widget child;
  final Widget? footer;

  const _SheetShell({
    required this.title,
    required this.subtitle,
    required this.gradient,
    required this.child,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.86;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Container(
        margin: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
              decoration: BoxDecoration(gradient: gradient),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                        Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.inter(fontSize: 11, color: Colors.white70)),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x, size: 18, color: Colors.white),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: child,
              ),
            ),
            if (footer != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.surfaceMutedColor,
                  border: Border(top: BorderSide(color: context.borderColor)),
                ),
                child: footer,
              ),
          ],
        ),
      ),
    );
  }
}
