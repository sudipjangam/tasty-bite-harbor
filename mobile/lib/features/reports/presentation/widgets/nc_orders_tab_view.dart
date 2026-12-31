import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/reports_service.dart';
import '../../models/reports_models.dart';
import 'reports_shared.dart';

/// Mirror of web `NCOrdersReport.tsx` (screenshot 5).
class NcOrdersTabView extends StatefulWidget {
  final DateTimeRange range;
  final ValueChanged<DateTimeRange> onRangeChanged;
  final List<Map<String, dynamic>> orders;
  final NumberFormat currency;

  const NcOrdersTabView({
    super.key,
    required this.range,
    required this.onRangeChanged,
    required this.orders,
    required this.currency,
  });

  @override
  State<NcOrdersTabView> createState() => _NcOrdersTabViewState();
}

class _NcOrdersTabViewState extends State<NcOrdersTabView> {
  ReportPreset _preset = ReportPreset.last30;
  String _reasonFilter = 'All Reasons';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ncOrders = widget.orders.where(isNcOrder).toList();
    final totalNcValue =
        ncOrders.fold<double>(0, (s, o) => s + getNcOrderValue(o));
    final totalRevenue = computePaymentBreakdown(widget.orders).total;
    final pct = totalRevenue > 0 ? (totalNcValue / totalRevenue) * 100 : 0.0;

    final byReason = <String, ({int count, double value})>{};
    for (final o in ncOrders) {
      final r = resolveNcReason(o);
      final cur = byReason[r] ?? (count: 0, value: 0.0);
      byReason[r] = (count: cur.count + 1, value: cur.value + getNcOrderValue(o));
    }
    final reasons = ['All Reasons', ...byReason.keys];
    final q = _searchCtrl.text.trim().toLowerCase();

    final filtered = ncOrders.where((o) {
      final reason = resolveNcReason(o);
      if (_reasonFilter != 'All Reasons' && reason != _reasonFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final cust = (o['customer_name'] ?? '').toString().toLowerCase();
      final staff = (o['attendant'] ?? '').toString().toLowerCase();
      final items = (o['items'] ?? '').toString().toLowerCase();
      return cust.contains(q) ||
          staff.contains(q) ||
          items.contains(q) ||
          reason.toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFEC4899), Color(0xFF9333EA)],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(LucideIcons.ban, color: Colors.white, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Non-Chargeable Orders',
                    style: GoogleFonts.poppins(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Track, filter, and inspect complimentary order details',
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
        const SizedBox(height: 12),

        ReportsDatePresetChips(
          active: _preset,
          activeColor: const Color(0xFF7C3AED),
          onSelect: (p) {
            setState(() => _preset = p);
            widget.onRangeChanged(
              computePresetRange(p, customRange: widget.range),
            );
          },
        ),
        const SizedBox(height: 12),

        // 3 KPI cards stacked matching screenshot 5
        _tintKpiCard(
          context,
          label: 'TOTAL NC VALUE',
          value: widget.currency.format(totalNcValue),
          subtext: 'Cost of complimentary orders',
          accent: const Color(0xFF7C3AED),
          bgTint: const Color(0xFFFAF5FF),
          icon: LucideIcons.ban,
        ),
        const SizedBox(height: 8),
        _tintKpiCard(
          context,
          label: 'NC ORDERS',
          value: '${ncOrders.length}',
          subtext: 'Total non-chargeable orders',
          accent: const Color(0xFF2563EB),
          bgTint: const Color(0xFFEFF6FF),
          icon: LucideIcons.package,
        ),
        const SizedBox(height: 8),
        _tintKpiCard(
          context,
          label: '% OF REVENUE',
          value: '${pct.toStringAsFixed(1)}%',
          subtext: 'NC value as % of total revenue',
          accent: const Color(0xFFEA580C),
          bgTint: const Color(0xFFFFF7ED),
          icon: LucideIcons.trendingUp,
        ),
        const SizedBox(height: 14),

        // Reason breakdown card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Non-Chargeable Orders by Reason',
                style: GoogleFonts.poppins(
                    fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              if (byReason.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(LucideIcons.ban,
                            size: 28, color: context.mutedTextColor),
                        const SizedBox(height: 6),
                        Text(
                          'No NC orders in this period',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...byReason.entries.map((e) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              e.key,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '${e.value.count} • ${widget.currency.format(e.value.value)}',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF7C3AED),
                            ),
                          ),
                        ],
                      ),
                    )),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // All NC Orders list
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'All Non-Chargeable Orders (${filtered.length})',
                style: GoogleFonts.poppins(
                    fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search, size: 15),
                  hintText: 'Search customer, item, staff, reason...',
                  isDense: true,
                  filled: true,
                  fillColor: context.surfaceMutedColor.withValues(alpha: 0.6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.borderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.borderColor),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue:
                    reasons.contains(_reasonFilter) ? _reasonFilter : 'All Reasons',
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.borderColor),
                  ),
                ),
                items: reasons
                    .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _reasonFilter = v);
                },
              ),
              const SizedBox(height: 10),
              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  child: Center(
                    child: Text(
                      'No NC orders in this period',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ),
                )
              else
                ...filtered.map((o) {
                  final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')
                      ?.toLocal();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                (o['customer_name'] ?? 'Guest').toString(),
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              widget.currency.format(getNcOrderValue(o)),
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF7C3AED),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${resolveNcReason(o)}${dt != null ? ' • ${DateFormat('MMM dd, HH:mm').format(dt)}' : ''}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tintKpiCard(
    BuildContext context, {
    required String label,
    required String value,
    required String subtext,
    required Color accent,
    required Color bgTint,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgTint,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: GoogleFonts.poppins(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                Text(
                  subtext,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: Colors.white),
          ),
        ],
      ),
    );
  }
}
