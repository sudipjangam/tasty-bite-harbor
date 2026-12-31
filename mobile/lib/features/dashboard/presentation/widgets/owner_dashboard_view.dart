import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/dashboard_models.dart';
import 'dashboard_shared_widgets.dart';

/// Owner / Admin Dashboard — built for Indian 1–2 outlet owners:
/// Collection -> Galla/Payment Split/Expenses -> Live Pulse/Udhar/Leaks/Staff ->
/// Alerts -> Sales Trend -> Normalized Channels & Best Sellers -> Recent Bills.
/// Zero duplicate POS/Kitchen/Tables nav tiles and zero "Systems Online" jargon.
class OwnerDashboardView extends StatefulWidget {
  final DashboardSnapshot data;
  final String displayName;
  final String outletLabel;
  final String? selectedOutletId;
  final List<DashboardOutletOption> outlets;
  final ValueChanged<DashboardOutletOption> onSelectOutlet;
  final ValueChanged<DashboardPeriod> onPeriodChanged;
  final bool clockBusy;
  final VoidCallback onToggleClock;
  final Future<void> Function(String leaveId, bool approve)? onDecideLeave;
  final Set<String> pendingLeaveIds;
  final VoidCallback? onOpenInventory;
  final VoidCallback? onOpenSecurity;
  final VoidCallback? onOpenTables;
  final VoidCallback? onOpenStaff;
  final VoidCallback? onOpenExpenses;
  final VoidCallback? onOpenOrders;

  const OwnerDashboardView({
    super.key,
    required this.data,
    required this.displayName,
    required this.outletLabel,
    this.selectedOutletId,
    required this.outlets,
    required this.onSelectOutlet,
    required this.onPeriodChanged,
    required this.clockBusy,
    required this.onToggleClock,
    this.onDecideLeave,
    this.pendingLeaveIds = const {},
    this.onOpenInventory,
    this.onOpenSecurity,
    this.onOpenTables,
    this.onOpenStaff,
    this.onOpenExpenses,
    this.onOpenOrders,
  });

  @override
  State<OwnerDashboardView> createState() => _OwnerDashboardViewState();
}

class _OwnerDashboardViewState extends State<OwnerDashboardView> {
  String _orderFilter = 'all'; // all, open, paid

  String _periodTitle(DashboardPeriod p) => switch (p) {
        DashboardPeriod.today => "Today's Collection",
        DashboardPeriod.yday => "Yesterday's Collection",
        DashboardPeriod.week => 'Last 7 Days Sales',
      };

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final greet = widget.displayName.isNotEmpty
        ? '${timeGreeting()}, ${widget.displayName}'
        : '${timeGreeting()}!';

    final delta = d.salesDeltaPct;
    final deltaPositive = (delta ?? 0) >= 0;

    final filteredOrders = d.recentOrders.where((o) {
      if (_orderFilter == 'all') return true;
      if (DashboardAggregators.isCancelled(o) ||
          DashboardAggregators.isRefunded(o) ||
          DashboardAggregators.isNcOrder(o)) {
        return false;
      }
      final settled = DashboardAggregators.isSettledOrder(o);
      if (_orderFilter == 'paid') {
        return settled && !DashboardAggregators.isPayLater(o);
      }
      return !settled || DashboardAggregators.isPayLater(o);
    }).take(6).toList();

    final alertParts = <String>[
      if (d.cancelCount > 0) '${d.cancelCount} void (${formatInr(d.cancelTotal)})',
      if (d.lowStockCount > 0) (d.lowStockSample ?? '${d.lowStockCount} low stock'),
      if (d.pendingLeaves.isNotEmpty) '${d.pendingLeaves.length} leave pending',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Money-First Hero Header (no duplicate nav tiles, no Systems Online pill)
        DashboardHeroCard(
          greetingLine: greet,
          outletLabel: widget.outletLabel,
          selectedOutletId: widget.selectedOutletId,
          outlets: widget.outlets,
          onSelectOutlet: widget.onSelectOutlet,
          alertCount: d.totalAlertsCount,
          onTapAlerts: d.cancelLogAlertsCount > 0 && widget.onOpenSecurity != null
              ? widget.onOpenSecurity
              : (d.lowStockCount > 0 && widget.onOpenInventory != null
                  ? widget.onOpenInventory
                  : (d.pendingLeaves.isNotEmpty
                      ? widget.onOpenStaff
                      : (widget.onOpenSecurity ?? widget.onOpenInventory))),
          bottomContent: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _periodTitle(d.period),
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        d.ordersUnavailable ? 'Unavailable' : formatInr(d.totalSales),
                        style: GoogleFonts.poppins(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 1.05,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      d.ordersUnavailable
                          ? 'No offline copy for this period'
                          : '${d.billCount} bills • Avg ${formatInr(d.avgBill)}${d.dataTruncated ? ' • Partial' : ''}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (delta != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (deltaPositive
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444))
                            .withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${deltaPositive ? '+' : ''}${delta.toStringAsFixed(1)}% vs prev',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  if (d.openRunningTotal > 0) ...[
                    const SizedBox(height: 5),
                    Text(
                      'Open: ${formatInr(d.openRunningTotal)}',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Galla & Payment Split (UPI / Cash / Card - Expenses = Net & Expected Galla)
        DashboardCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Galla & Payment Split',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    d.expensesOk && !d.ordersUnavailable
                        ? 'Net: ${formatInr(d.netInHand)}'
                        : 'Net: —',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: (!d.expensesOk || d.ordersUnavailable)
                          ? context.mutedTextColor
                          : (d.netInHand >= 0
                              ? AppColors.available
                              : AppColors.destructive),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: 10,
                  child: (d.upiPct + d.cashPct + d.cardPct + d.otherPct) == 0
                      ? Container(color: context.surfaceMutedColor)
                      : Row(
                          children: [
                            if (d.upiPct > 0)
                              Expanded(
                                flex: d.upiPct,
                                child: Container(color: AppColors.primary),
                              ),
                            if (d.cashPct > 0)
                              Expanded(
                                flex: d.cashPct,
                                child: Container(color: AppColors.available),
                              ),
                            if (d.cardPct > 0)
                              Expanded(
                                flex: d.cardPct,
                                child: Container(color: AppColors.warning),
                              ),
                            if (d.otherPct > 0)
                              Expanded(
                                flex: d.otherPct,
                                child: Container(color: AppColors.accent),
                              ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: d.ordersUnavailable
                    ? [
                        Expanded(
                          child: Text(
                            'Payment split unavailable offline for this period',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ),
                      ]
                    : [
                        _splitCol(context, 'UPI (${d.upiPct}%)', formatInr(d.upiTotal)),
                        _splitCol(context, 'Cash (${d.cashPct}%)', formatInr(d.cashTotal)),
                        _splitCol(context, 'Card (${d.cardPct}%)', formatInr(d.cardTotal)),
                        if (d.otherPaidTotal > 0 || d.otherPct > 0)
                          _splitCol(context, 'Other (${d.otherPct}%)', formatInr(d.otherPaidTotal)),
                      ],
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: context.borderColor),
              const SizedBox(height: 9),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 10,
                runSpacing: 4,
                children: [
                  InkWell(
                    onTap: widget.onOpenExpenses,
                    child: RichText(
                      text: TextSpan(
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: context.mutedTextColor,
                        ),
                        children: [
                          const TextSpan(text: 'Expenses: '),
                          TextSpan(
                            text: d.expensesOk
                                ? '-${formatInr(d.todayExpenses)}'
                                : 'Unavailable',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: d.expensesOk
                                  ? AppColors.destructive
                                  : context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  RichText(
                    text: TextSpan(
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                      children: [
                        const TextSpan(text: 'Expected Galla: '),
                        TextSpan(
                          text: d.expensesOk && !d.ordersUnavailable
                              ? formatInr(d.expectedGalla)
                              : '—',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: context.textColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Live Pulse + Udhar + Leaks + Staff (2x2 clean grid)
        Row(
          children: [
            Expanded(
              child: DashboardMetricCard(
                label: 'Running Tables',
                value: d.totalTables > 0
                    ? '${d.occupiedTables} / ${d.totalTables}'
                    : '—',
                subtitle: d.openRunningTotal > 0
                    ? '${formatInr(d.openRunningTotal)} open'
                    : '${d.activeKitchenTickets} open KOTs',
                onTap: widget.onOpenTables,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DashboardMetricCard(
                label: 'Udhar / Pay Later',
                value: d.ordersUnavailable ? '—' : formatInr(d.udharTotal),
                subtitle: d.ordersUnavailable
                    ? 'Unavailable offline'
                    : (d.udharCount > 0 ? '${d.udharCount} bills' : 'Cleared'),
                valueColor: !d.ordersUnavailable && d.udharTotal > 0
                    ? AppColors.warning
                    : null,
                onTap: widget.onOpenOrders,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DashboardMetricCard(
                label: 'Cancels & NC',
                value: formatInr(d.cancelTotal),
                subtitle: '${d.cancelCount} void • ${d.ncCount} NC',
                valueColor: d.cancelTotal > 0 ? AppColors.destructive : null,
                onTap: widget.onOpenSecurity,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DashboardMetricCard(
                label: 'Staff Present',
                value: d.staffTotal > 0
                    ? '${d.staffPresent} / ${d.staffTotal}'
                    : '${d.staffPresent}',
                subtitle: d.staffLate > 0 ? '${d.staffLate} late' : 'On schedule',
                onTap: widget.onOpenStaff,
              ),
            ),
          ],
        ),

        // 4. Alerts Strip (shown ONLY when action needed)
        if (alertParts.isNotEmpty) ...[
          const SizedBox(height: 12),
          DashboardAlertStrip(
            title: '${alertParts.length} Thing${alertParts.length > 1 ? 's' : ''} Need Look',
            subtitle: alertParts.join(' • '),
            actionLabel: 'Check',
            onTap: () {
              if (d.cancelCount > 0 && widget.onOpenSecurity != null) {
                widget.onOpenSecurity!();
              } else if (d.lowStockCount > 0 && widget.onOpenInventory != null) {
                widget.onOpenInventory!();
              } else if (widget.onOpenStaff != null) {
                widget.onOpenStaff!();
              }
            },
          ),
        ],

        const SizedBox(height: 12),
        // 5. Sales Trend (auto-scaled, Today / Yday / 7D)
        DashboardVelocityCard(
          data: d,
          onPeriodChanged: widget.onPeriodChanged,
        ),

        // 6. Normalized Order Channels + Best Sellers
        if (d.channels.isNotEmpty || d.topItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (d.channels.isNotEmpty) ...[
                  Text(
                    'Order Channels',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...d.channels.asMap().entries.map((e) {
                    const palette = [
                      AppColors.primary,
                      AppColors.available,
                      AppColors.warning,
                      AppColors.accent,
                    ];
                    final barColor = palette[e.key % palette.length];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 72,
                            child: Text(
                              e.value.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: (e.value.percent / 100).clamp(0.0, 1.0),
                                minHeight: 8,
                                backgroundColor: context.surfaceMutedColor,
                                color: barColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 34,
                            child: Text(
                              '${e.value.percent}%',
                              textAlign: TextAlign.right,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: context.textColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
                if (d.channels.isNotEmpty && d.topItems.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Divider(height: 1, color: context.borderColor),
                  const SizedBox(height: 10),
                ],
                if (d.topItems.isNotEmpty) ...[
                  Text(
                    'Best Sellers',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...d.topItems.map(
                    (it) => Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: context.surfaceMutedColor,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${it.rank}',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: context.textColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              it.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${it.count} sold',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],

        // Pending Leave Approvals for Owners/Admins (matches staff_leave_requests RLS policy)
        if (d.pendingLeaves.isNotEmpty && widget.onDecideLeave != null) ...[
          const SizedBox(height: 12),
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Pending Leave Requests',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 8),
                ...d.pendingLeaves.take(3).map((l) {
                  final leaveId = l['id']?.toString() ?? '';
                  final name = (l['staff_name'] ?? 'Staff').toString();
                  final dates =
                      '${l['start_date'] ?? ''} → ${l['end_date'] ?? ''}';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        Text(
                          dates,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: context.mutedTextColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton(
                                onPressed: widget.pendingLeaveIds.contains(leaveId)
                                    ? null
                                    : () => widget.onDecideLeave!(leaveId, true),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.available,
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  minimumSize: Size.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                ),
                                child: const Text('Approve',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: widget.pendingLeaveIds.contains(leaveId)
                                    ? null
                                    : () => widget.onDecideLeave!(leaveId, false),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: context.textColor,
                                  side: BorderSide(color: context.borderColor),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  minimumSize: Size.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                ),
                                child: const Text('Decline',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ],

        // 7. Recent Bills (table-first, zero UUID hashes)
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(
              'Recent Bills',
              style: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
            Wrap(
              spacing: 5,
              children: [
                _filterChip(context, 'all', 'All'),
                _filterChip(context, 'open', 'Open'),
                _filterChip(context, 'paid', 'Paid'),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (filteredOrders.isEmpty)
          DashboardCard(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
            child: Center(
              child: Text(
                d.ordersUnavailable
                    ? 'Orders unavailable offline for this period'
                    : 'No matching bills in this period',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: context.mutedTextColor,
                ),
              ),
            ),
          )
        else
          ...filteredOrders.map((o) => _orderRow(context, o)),

        // 8. Slim Attendance Bar for Owner
        const SizedBox(height: 10),
        DashboardAttendanceBar(
          data: d,
          prominent: false,
          busy: widget.clockBusy,
          onToggleClock: widget.onToggleClock,
        ),
      ],
    );
  }

  Widget _splitCol(BuildContext context, String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: context.mutedTextColor,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(BuildContext context, String key, String label) {
    final active = _orderFilter == key;
    return InkWell(
      onTap: () => setState(() => _orderFilter = key),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : context.cardColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? AppColors.primary : context.borderColor,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : context.mutedTextColor,
          ),
        ),
      ),
    );
  }

  Widget _orderRow(BuildContext context, Map<String, dynamic> o) {
    final title = DashboardAggregators.formatOrderTitle(o);
    final total = DashboardAggregators.toDouble(o['total'] ?? o['total_amount']);
    final isNc = DashboardAggregators.isNcOrder(o);
    final isCancel = DashboardAggregators.isCancelled(o);
    final isRefund = DashboardAggregators.isRefunded(o);
    final isUdhar = DashboardAggregators.isPayLater(o);
    final settled = DashboardAggregators.isSettledOrder(o);

    final (statusText, statusColor) = isCancel
        ? ('Cancelled', AppColors.destructive)
        : isRefund
            ? ('Refunded', AppColors.secondary)
            : isNc
                ? ('NC', AppColors.accent)
                : isUdhar
                    ? ('Udhar', AppColors.warning)
                    : settled
                        ? ('Paid', AppColors.available)
                        : ('Running', AppColors.primary);

    final pmRaw = (o['payment_method'] ?? '').toString().trim();
    final modeText = pmRaw.isNotEmpty
        ? pmRaw.toUpperCase()
        : DashboardAggregators.normalizeChannel(o['order_type'], o['source']);

    final dt = DateTime.tryParse(o['created_at']?.toString() ?? '')?.toLocal();
    final ageStr = dt == null ? '' : _shortAge(dt);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: widget.onOpenOrders,
        borderRadius: BorderRadius.circular(16),
        child: DashboardCard(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      ageStr.isNotEmpty ? '$modeText • $ageStr' : modeText,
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
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatInr(total),
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: context.textColor,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      statusText,
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _shortAge(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}
