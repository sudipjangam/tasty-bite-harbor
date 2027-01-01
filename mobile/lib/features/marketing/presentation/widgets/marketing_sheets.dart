import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../financial/data/financial_models.dart';
import '../../data/marketing_models.dart';
import '../../data/marketing_service.dart';

/// Pre-filled Create / Edit Campaign sheet with Percentage, Flat ₹, or Announcement Only
/// + duplicate promo code validation.
class MarketingCampaignSheet extends StatefulWidget {
  final String restaurantId;
  final MarketingService service;
  final List<Map<String, dynamic>> existingCampaigns;
  final Map<String, dynamic>? initialCampaign;
  final void Function(Map<String, dynamic> row, bool queued, bool isEdit) onSaved;

  const MarketingCampaignSheet({
    super.key,
    required this.restaurantId,
    required this.service,
    required this.existingCampaigns,
    this.initialCampaign,
    required this.onSaved,
  });

  @override
  State<MarketingCampaignSheet> createState() => _MarketingCampaignSheetState();
}

class _MarketingCampaignSheetState extends State<MarketingCampaignSheet> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _valCtrl = TextEditingController();
  String _offerType = 'percentage'; // percentage | fixed | none
  String _status = 'active';
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now().add(const Duration(days: 30));
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.initialCampaign != null;

  @override
  void initState() {
    super.initState();
    final c = widget.initialCampaign;
    if (c != null) {
      _nameCtrl.text = (c['name'] ?? '').toString();
      _descCtrl.text = (c['description'] ?? '').toString();
      _codeCtrl.text = (c['promotion_code'] ?? '').toString().toUpperCase();
      final pct = asMarketingDouble(c['discount_percentage']);
      final amt = asMarketingDouble(c['discount_amount']);
      String trimExact(double v) {
        final raw = v.toString();
        return raw.endsWith('.0') ? raw.substring(0, raw.length - 2) : raw;
      }
      if (pct > 0) {
        _offerType = 'percentage';
        _valCtrl.text = trimExact(pct);
      } else if (amt > 0) {
        _offerType = 'fixed';
        _valCtrl.text = trimExact(amt);
      } else {
        _offerType = 'none';
        _valCtrl.text = '';
      }
      _status = (c['status'] ?? 'active').toString().toLowerCase();
      if (!['active', 'paused', 'scheduled', 'draft'].contains(_status)) {
        _status = 'active';
      }
      _startDate = DateTime.tryParse((c['start_date'] ?? '').toString()) ?? DateTime.now();
      _endDate = DateTime.tryParse((c['end_date'] ?? '').toString()) ??
          DateTime.now().add(const Duration(days: 30));
    } else {
      _valCtrl.text = '15';
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _codeCtrl.dispose();
    _valCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final code = _codeCtrl.text.trim().toUpperCase();
    if (name.isEmpty) {
      setState(() => _error = 'Campaign name is required.');
      return;
    }
    final existingId = widget.initialCampaign?['id']?.toString();
    if (code.isNotEmpty) {
      final dup = widget.existingCampaigns.any(
        (c) =>
            c['id']?.toString() != existingId &&
            (c['promotion_code'] ?? '').toString().trim().toUpperCase() == code,
      );
      if (dup) {
        setState(() => _error = 'Promo code "$code" is already used.');
        return;
      }
    }

    double pct = 0;
    double amt = 0;
    if (_offerType == 'percentage') {
      final parsed = double.tryParse(_valCtrl.text.trim());
      if (parsed == null || !parsed.isFinite || parsed <= 0 || parsed > 100) {
        setState(() => _error = 'Enter a discount % between 1 and 100.');
        return;
      }
      pct = parsed;
    } else if (_offerType == 'fixed') {
      final parsed = double.tryParse(_valCtrl.text.trim());
      if (parsed == null || !parsed.isFinite || parsed <= 0) {
        setState(() => _error = 'Enter a positive flat discount amount.');
        return;
      }
      amt = parsed;
    }

    final startDay = DateTime(_startDate.year, _startDate.month, _startDate.day);
    final endDay = DateTime(_endDate.year, _endDate.month, _endDate.day);
    if (endDay.isBefore(startDay)) {
      setState(() => _error = 'End date must be on or after start date.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    final df = DateFormat('yyyy-MM-dd');
    try {
      final res = await widget.service.saveCampaign(
        restaurantId: widget.restaurantId,
        existingId: existingId,
        data: {
          'name': name,
          'description': _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
          'discount_percentage': pct,
          'discount_amount': amt,
          'promotion_code': code.isEmpty ? null : code,
          'start_date': df.format(startDay),
          'end_date': df.format(endDay),
          'status': _status,
          'is_active': _status == 'active',
        },
      );
      if (!mounted) return;
      widget.onSaved(res.row, res.queued, _isEdit);
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate(bool isStart) async {
    final initial = isStart ? _startDate : _endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024),
      lastDate: DateTime(2032),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
        if (_endDate.isBefore(_startDate)) _endDate = _startDate.add(const Duration(days: 7));
      } else {
        _endDate = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('dd MMM yyyy');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF0F2547), Color(0xFF1E3A8A)],
                ),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.tag, color: Colors.white, size: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _isEdit ? 'Edit Campaign' : 'Create Campaign',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x, color: Colors.white, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: SwadeshiFinColors.rose.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _error!,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: SwadeshiFinColors.rose,
                          ),
                        ),
                      ),
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Campaign Name *',
                        hintText: 'e.g. Weekend Paneer Combo',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Description',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      children: [
                        ('percentage', 'Percentage %'),
                        ('fixed', 'Flat ₹ Off'),
                        ('none', 'Announcement'),
                      ].map((opt) {
                        final sel = _offerType == opt.$1;
                        return ChoiceChip(
                          label: Text(opt.$2),
                          selected: sel,
                          selectedColor: const Color(0xFF0F2547),
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: sel ? Colors.white : context.textColor,
                          ),
                          onSelected: (_) => setState(() => _offerType = opt.$1),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (_offerType != 'none')
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: TextField(
                                controller: _valCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  labelText: _offerType == 'percentage' ? 'Discount % *' : 'Flat Amount *',
                                ),
                              ),
                            ),
                          ),
                        Expanded(
                          child: TextField(
                            controller: _codeCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Promo Code',
                              hintText: 'WEEKEND15',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _pickDate(true),
                            icon: const Icon(LucideIcons.calendar, size: 15),
                            label: Text(df.format(_startDate), style: const TextStyle(fontSize: 12)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _pickDate(false),
                            icon: const Icon(LucideIcons.calendar, size: 15),
                            label: Text(df.format(_endDate), style: const TextStyle(fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                    if (_isEdit) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _status,
                        decoration: const InputDecoration(labelText: 'Status'),
                        items: const [
                          DropdownMenuItem(value: 'active', child: Text('Active')),
                          DropdownMenuItem(value: 'paused', child: Text('Paused')),
                          DropdownMenuItem(value: 'scheduled', child: Text('Scheduled')),
                          DropdownMenuItem(value: 'draft', child: Text('Draft')),
                        ],
                        onChanged: (v) => setState(() => _status = v ?? 'active'),
                      ),
                    ],
                    const SizedBox(height: 18),
                    ElevatedButton(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F2547),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(
                        _saving
                            ? 'Saving...'
                            : (_isEdit ? 'Save Changes' : 'Create Campaign'),
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Wallet Transactions Sheet (visible on mobile phones).
class WalletHistorySheet extends StatelessWidget {
  final double balance;
  final List<Map<String, dynamic>> txns;

  const WalletHistorySheet({
    super.key,
    required this.balance,
    required this.txns,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F2547), Color(0xFF1E3A8A), Color(0xFFEA580C)],
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.wallet, color: Colors.white, size: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'WA Wallet History',
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        'Balance: ${fmtInr(balance, exact: true)} • Mkt ₹${kWaRateMarketing.toStringAsFixed(2)} • Util ₹${kWaRateUtility.toStringAsFixed(2)}',
                        style: GoogleFonts.inter(fontSize: 11, color: Colors.white.withValues(alpha: 0.85)),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.x, color: Colors.white, size: 20),
                ),
              ],
            ),
          ),
          Flexible(
            child: txns.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      'No wallet transactions yet.',
                      style: GoogleFonts.inter(color: context.mutedTextColor),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(14),
                    itemCount: txns.length,
                    separatorBuilder: (_, _) => Divider(color: context.borderColor, height: 12),
                    itemBuilder: (_, i) {
                      final tx = txns[i];
                      final isDep = (tx['transaction_type'] ?? '') == 'deposit';
                      final amt = asMarketingDouble(tx['amount']).abs();
                      return Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: isDep ? SwadeshiFinColors.emerald : SwadeshiFinColors.rose,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              (tx['description'] ?? 'Wallet transaction').toString(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${isDep ? "+" : "-"}${fmtInr(amt, exact: true)}',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: isDep ? SwadeshiFinColors.emerald : SwadeshiFinColors.rose,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
