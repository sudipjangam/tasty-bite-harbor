import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../financial/presentation/widgets/cash_drawer_reconciliation_card.dart';
import '../../data/reports_service.dart';
import '../../models/reports_models.dart';
import 'reports_shared.dart';

/// Mirror of `CashDrawerReconciliation` + `BillCancellationReport` (screenshot 6).
class CancelCashMatchTabView extends StatefulWidget {
  final String restaurantId;
  final List<Map<String, dynamic>> orders;
  final List<Map<String, dynamic>> expenses;
  final ReportsService service;
  final NumberFormat currency;

  const CancelCashMatchTabView({
    super.key,
    required this.restaurantId,
    required this.orders,
    required this.expenses,
    required this.service,
    required this.currency,
  });

  @override
  State<CancelCashMatchTabView> createState() => _CancelCashMatchTabViewState();
}

class _CancelCashMatchTabViewState extends State<CancelCashMatchTabView> {
  final _searchCtrl = TextEditingController();
  int _days = 30;
  String _attemptFilter = 'all'; // 'all' | 'approved' | 'denied'
  bool _loading = false;
  List<BillCancelLogModel> _logs = [];

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLogs() async {
    if (widget.restaurantId.isEmpty) return;
    setState(() => _loading = true);
    try {
      final rows = await widget.service.fetchCancelLogs(
        widget.restaurantId,
        days: _days,
      );
      if (mounted) setState(() => _logs = rows);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cashCancels = _logs
        .where((l) =>
            l.attemptStatus == 'approved' &&
            l.paymentMethod.toLowerCase().contains('cash'))
        .toList();
    final cashVoidVal =
        cashCancels.fold<double>(0, (s, l) => s + l.billAmount);
    final patterns = buildCancelPatternAnalysis(_logs);
    final topStaff = patterns.firstOrNull;

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _logs.where((l) {
      if (_attemptFilter != 'all' && l.attemptStatus != _attemptFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return l.staffName.toLowerCase().contains(q) ||
          l.billNumber.toLowerCase().contains(q) ||
          l.reason.toLowerCase().contains(q) ||
          l.paymentMethod.toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Existing Cash Drawer Reconciliation Card
        CashDrawerReconciliationCard(
          orders: widget.orders,
          expenses: widget.expenses,
        ),
        const SizedBox(height: 14),

        // 2 KPIs side-by-side matching screenshot 6
        Row(
          children: [
            Expanded(
              child: ReportsKpiCard(
                label: 'CASH BILLS CANCELLED',
                value: '${cashCancels.length}',
                valueColor: const Color(0xFFD97706),
                subtext: '${widget.currency.format(cashVoidVal)} cash voided',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ReportsKpiCard(
                label: 'TOP CANCELLING STAFF',
                value: topStaff?.staffName ?? '-',
                subtext: topStaff != null
                    ? '${topStaff.cashCancels} ok • ${topStaff.denied} denied'
                    : 'No logs',
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Staff Cancellation Pattern Analysis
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
                '⚠️ Staff Cancellation Pattern Analysis',
                style: GoogleFonts.poppins(
                    fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              Text(
                'Spot cashiers who frequently attempt or approve cash bill voids.',
                style: GoogleFonts.inter(
                    fontSize: 11, color: context.mutedTextColor),
              ),
              const SizedBox(height: 10),
              if (patterns.isEmpty)
                Text(
                  'No cancellation attempts recorded in this period.',
                  style: GoogleFonts.inter(
                      fontSize: 12, color: context.mutedTextColor),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: const [
                      DataColumn(label: Text('STAFF', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))),
                      DataColumn(label: Text('CASH', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))),
                      DataColumn(label: Text('DENIED', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))),
                      DataColumn(label: Text('VALUE', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))),
                      DataColumn(label: Text('RISK FLAG', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))),
                    ],
                    rows: patterns
                        .map((p) => DataRow(cells: [
                              DataCell(Text(p.staffName, style: const TextStyle(fontSize: 11.5))),
                              DataCell(Text('${p.cashCancels}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFD97706)))),
                              DataCell(Text('${p.denied}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)))),
                              DataCell(Text(widget.currency.format(p.totalVal), style: const TextStyle(fontSize: 11.5))),
                              DataCell(Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: p.isWatch ? const Color(0xFFFEF3C7) : const Color(0xFFD1FAE5),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  p.isWatch ? 'Watch' : 'Normal',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.isWatch ? const Color(0xFF92400E) : const Color(0xFF047857),
                                  ),
                                ),
                              )),
                            ]))
                        .toList(),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Full Bill Cancellation & Access Denied Log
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
                'Full Bill Cancellation & Access Denied Log',
                style: GoogleFonts.poppins(
                    fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              Text(
                'Every approved void and blocked PIN attempt with timestamp.',
                style: GoogleFonts.inter(
                    fontSize: 11, color: context.mutedTextColor),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _loadLogs,
                    icon: const Icon(LucideIcons.refreshCw, size: 13),
                    label: const Text('Refresh'),
                    style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final csv = rowsToCsv(
                        ['Time', 'Restaurant', 'Result', 'Staff', 'Amount', 'Method', 'Reason'],
                        filtered
                            .map((l) => [
                                  DateFormat('dd MMM, hh:mm a').format(l.createdAt),
                                  l.restaurantName,
                                  l.attemptStatus == 'denied' ? 'ACCESS DENIED' : 'CANCELLED',
                                  l.staffName,
                                  l.billAmount.toStringAsFixed(2),
                                  l.paymentMethod,
                                  l.reason,
                                ])
                            .toList(),
                      );
                      showCsvExportDialog(
                        context,
                        title: 'Bill Cancellation Audit Log CSV',
                        csvContent: csv,
                      );
                    },
                    icon: const Icon(LucideIcons.download, size: 13),
                    label: const Text('Export CSV'),
                    style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search, size: 15),
                  hintText: 'Search cashier, bill, reason, or payment...',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _attemptFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All Attempts')),
                        DropdownMenuItem(value: 'approved', child: Text('Cancelled Only')),
                        DropdownMenuItem(value: 'denied', child: Text('Access Denied')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _attemptFilter = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _days,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('Today')),
                        DropdownMenuItem(value: 7, child: Text('Last 7 days')),
                        DropdownMenuItem(value: 30, child: Text('Last 30 days')),
                        DropdownMenuItem(value: 90, child: Text('Last 90 days')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _days = v);
                          _loadLogs();
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (filtered.isEmpty)
                Text(
                  'No log entries match your filter.',
                  style: GoogleFonts.inter(
                      fontSize: 12, color: context.mutedTextColor),
                )
              else
                ...filtered.map((l) {
                  final denied = l.attemptStatus == 'denied';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: denied
                            ? const Color(0xFFFCA5A5)
                            : context.borderColor,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              DateFormat('dd MMM, hh:mm a').format(l.createdAt),
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: context.mutedTextColor,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: denied
                                    ? const Color(0xFFEF4444)
                                    : const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                denied ? 'ACCESS DENIED' : 'CANCELLED',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: denied
                                      ? Colors.white
                                      : const Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${l.staffName} • ${widget.currency.format(l.billAmount)} (${l.paymentMethod})',
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (l.reason.isNotEmpty && l.reason != '-')
                          Text(
                            'Reason: ${l.reason}',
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
}
