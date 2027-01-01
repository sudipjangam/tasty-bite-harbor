import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../settings/presentation/settings_screen.dart';
import '../../../settings/presentation/widgets/settings_shared.dart';
import '../../data/financial_models.dart';
import 'cash_drawer_reconciliation_card.dart';

class _TopBorderCard extends StatelessWidget {
  final Color accent;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _TopBorderCard({
    required this.accent,
    required this.child,
    this.padding = const EdgeInsets.all(12),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 3, color: accent),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

class _KpiCell extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final Color accent;

  const _KpiCell({
    required this.label,
    required this.value,
    this.sub,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return _TopBorderCard(
      accent: accent,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: context.mutedTextColor,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(
              sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 10,
                color: context.mutedTextColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatementRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;
  final String? badge;

  const _StatementRow({
    required this.label,
    required this.value,
    this.bold = false,
    this.valueColor,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                      color: bold ? context.textColor : context.mutedTextColor,
                    ),
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: SwadeshiFinColors.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badge!,
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: SwadeshiFinColors.amber,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              color: valueColor ?? context.textColor,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Profit & Loss View
// ---------------------------------------------------------------------------
class ProfitLossSubView extends StatelessWidget {
  final ProfitLossSummary pl;
  final String periodLabel;
  final VoidCallback onPrint;

  const ProfitLossSubView({
    super.key,
    required this.pl,
    required this.periodLabel,
    required this.onPrint,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _SubHeader(
          icon: LucideIcons.trendingUp,
          accent: SwadeshiFinColors.orange,
          title: 'Profit & Loss Statement',
          subtitle: periodLabel,
          trailing: OutlinedButton.icon(
            onPressed: onPrint,
            icon: const Icon(LucideIcons.printer, size: 15),
            label: const Text('Print'),
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.55,
          children: [
            _KpiCell(
              label: 'Total Revenue',
              value: fmtInr(pl.totalRevenue),
              sub: '${pl.orderCount} bills',
              accent: SwadeshiFinColors.emerald,
            ),
            _KpiCell(
              label: 'Gross Profit',
              value: fmtInr(pl.grossProfit),
              sub: 'After COGS',
              accent: SwadeshiFinColors.navy,
            ),
            _KpiCell(
              label: 'Net Profit',
              value: fmtInr(pl.netProfit),
              sub: pl.netProfit >= 0 ? 'Profitable' : 'Net Loss',
              accent: pl.netProfit >= 0
                  ? SwadeshiFinColors.blue
                  : SwadeshiFinColors.rose,
            ),
            _KpiCell(
              label: 'Profit Margin',
              value: '${pl.profitMarginPct.toStringAsFixed(1)}%',
              sub: 'Net / Revenue',
              accent: SwadeshiFinColors.orangeDeep,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Revenue',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: SwadeshiFinColors.emerald,
                ),
              ),
              _StatementRow(label: 'Food Sales', value: fmtInr(pl.foodSales, exact: true)),
              const Divider(height: 16),
              _StatementRow(
                label: 'Total Revenue',
                value: fmtInr(pl.totalRevenue, exact: true),
                bold: true,
              ),
              const SizedBox(height: 12),
              Text(
                'Cost of Goods Sold',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: SwadeshiFinColors.rose,
                ),
              ),
              _StatementRow(label: 'Food Costs', value: fmtInr(pl.foodCosts, exact: true)),
              _StatementRow(label: 'Beverage Costs', value: fmtInr(pl.beverageCosts, exact: true)),
              if (pl.roomSupplies > 0)
                _StatementRow(label: 'Room Supplies', value: fmtInr(pl.roomSupplies, exact: true)),
              const Divider(height: 16),
              _StatementRow(
                label: 'Total COGS',
                value: fmtInr(pl.totalCogs, exact: true),
                bold: true,
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: SwadeshiFinColors.navy.withValues(alpha: context.isDark ? 0.25 : 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: _StatementRow(
                  label: 'Gross Profit',
                  value: fmtInr(pl.grossProfit, exact: true),
                  bold: true,
                  valueColor: context.isDark ? Colors.white : SwadeshiFinColors.navy,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Operating Expenses',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: SwadeshiFinColors.orangeDeep,
                ),
              ),
              _StatementRow(label: 'Staff Salaries', value: fmtInr(pl.staffSalaries, exact: true)),
              _StatementRow(label: 'Utilities', value: fmtInr(pl.utilities, exact: true)),
              _StatementRow(label: 'Rent', value: fmtInr(pl.rent, exact: true)),
              _StatementRow(label: 'Marketing', value: fmtInr(pl.marketing, exact: true)),
              _StatementRow(label: 'Maintenance', value: fmtInr(pl.maintenance, exact: true)),
              // Single non-duplicated NC Orders line item
              _StatementRow(
                label: 'Non-Chargeable (NC) Orders',
                value: fmtInr(pl.ncOrderAmount, exact: true),
                badge: pl.ncOrderCount > 0 ? '${pl.ncOrderCount}' : null,
              ),
              _StatementRow(label: 'Other Expenses', value: fmtInr(pl.otherOpex, exact: true)),
              const Divider(height: 16),
              _StatementRow(
                label: 'Total Operating Expenses',
                value: fmtInr(pl.totalOpex, exact: true),
                bold: true,
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (pl.netProfit >= 0
                          ? SwadeshiFinColors.emerald
                          : SwadeshiFinColors.rose)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (pl.netProfit >= 0
                            ? SwadeshiFinColors.emerald
                            : SwadeshiFinColors.rose)
                        .withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _StatementRow(
                      label: 'Net Profit',
                      value: fmtInr(pl.netProfit, exact: true),
                      bold: true,
                      valueColor: pl.netProfit >= 0
                          ? SwadeshiFinColors.emerald
                          : SwadeshiFinColors.rose,
                    ),
                    Text(
                      'Profit Margin: ${pl.profitMarginPct.toStringAsFixed(1)}%',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Cash Flow View (full-width 3-segment control — zero horizontal scroll)
// ---------------------------------------------------------------------------
class CashFlowSubView extends StatefulWidget {
  final CashFlowSummary cf;
  final List<Map<String, dynamic>> invoices;
  final List<Map<String, dynamic>> payments;

  const CashFlowSubView({
    super.key,
    required this.cf,
    required this.invoices,
    required this.payments,
  });

  @override
  State<CashFlowSubView> createState() => _CashFlowSubViewState();
}

class _CashFlowSubViewState extends State<CashFlowSubView> {
  int _tab = 0; // 0 = Receivables, 1 = Payments, 2 = Forecast

  @override
  Widget build(BuildContext context) {
    final unpaid = widget.invoices.where((i) {
      final s = (i['status'] ?? '').toString().toLowerCase();
      return s != 'paid' && s != 'cancelled';
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _SubHeader(
          icon: LucideIcons.wallet,
          accent: SwadeshiFinColors.blue,
          title: 'Cash Flow',
          subtitle: 'Inflows, receivables & 30-day outlook',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _KpiCell(
                label: 'Receivables',
                value: fmtShortInr(widget.cf.receivables),
                sub: '${widget.cf.unpaidCount} unpaid',
                accent: SwadeshiFinColors.blue,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiCell(
                label: 'Overdue',
                value: fmtShortInr(widget.cf.overdueAmount),
                sub: '${widget.cf.overdueCount} late',
                accent: SwadeshiFinColors.rose,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiCell(
                label: 'Collected',
                value: fmtShortInr(widget.cf.collectedAmount),
                sub: '${widget.cf.collectedCount} txns',
                accent: SwadeshiFinColors.emerald,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: context.surfaceMutedColor,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              for (final entry in const [
                (0, 'Receivables'),
                (1, 'Payments'),
                (2, 'Forecast'),
              ])
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _tab = entry.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _tab == entry.$1 ? SwadeshiFinColors.navy : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        entry.$2,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _tab == entry.$1 ? Colors.white : context.textColor,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_tab == 0)
          unpaid.isEmpty
              ? const _EmptyCard(
                  icon: LucideIcons.checkCircle2,
                  title: 'No unpaid receivables',
                  subtitle: 'All issued customer invoices are settled.',
                )
              : Column(
                  children: unpaid.map((inv) {
                    final overdue = isDateBeforeToday(inv['due_date']?.toString());
                    final bal = (asDouble(inv['total_amount']) - asDouble(inv['paid_amount']))
                        .clamp(0.0, double.infinity);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: overdue
                              ? SwadeshiFinColors.rose.withValues(alpha: 0.45)
                              : context.borderColor,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (inv['customer_name'] ?? 'Customer').toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: context.textColor,
                                  ),
                                ),
                                Text(
                                  '${inv['invoice_number'] ?? ''} · Due ${inv['due_date'] ?? '-'}',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    color: overdue
                                        ? SwadeshiFinColors.rose
                                        : context.mutedTextColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            fmtInr(bal),
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: overdue
                                  ? SwadeshiFinColors.rose
                                  : SwadeshiFinColors.navy,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                )
        else if (_tab == 1)
          widget.payments.isEmpty
              ? const _EmptyCard(
                  icon: LucideIcons.arrowDownLeft,
                  title: 'No recorded payments yet',
                  subtitle: 'Mark an invoice as paid to track cash inflows.',
                )
              : Column(
                  children: widget.payments.map((p) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: SwadeshiFinColors.emerald.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              LucideIcons.arrowDownLeft,
                              size: 16,
                              color: SwadeshiFinColors.emerald,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (p['payment_method'] ?? 'Payment').toString().toUpperCase(),
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: context.textColor,
                                  ),
                                ),
                                Text(
                                  (p['payment_date'] ?? p['created_at'] ?? '').toString().split('T').first,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '+${fmtInr(asDouble(p['amount']))}',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: SwadeshiFinColors.emerald,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                )
        else
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '30-Day Cash Estimate',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 8),
                _StatementRow(
                  label: 'Expected Inflows (Next 30d)',
                  value: fmtInr(widget.cf.dueNext30d),
                  valueColor: SwadeshiFinColors.blue,
                ),
                _StatementRow(
                  label: 'Overdue (At Risk)',
                  value: '−${fmtInr(widget.cf.overdueAmount)}',
                  valueColor: SwadeshiFinColors.rose,
                ),
                _StatementRow(
                  label: 'Collected (Last 30d)',
                  value: fmtInr(widget.cf.collectedLast30d),
                  valueColor: SwadeshiFinColors.emerald,
                ),
                const Divider(height: 18),
                _StatementRow(
                  label: 'Projected Net Position',
                  value: fmtInr(widget.cf.projectedNet30d),
                  bold: true,
                  valueColor: SwadeshiFinColors.navy,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Invoices View (Create + Mark Paid)
// ---------------------------------------------------------------------------
class InvoicesSubView extends StatelessWidget {
  final List<Map<String, dynamic>> invoices;
  final VoidCallback onCreateInvoice;
  final Future<void> Function(Map<String, dynamic> invoice) onMarkPaid;

  const InvoicesSubView({
    super.key,
    required this.invoices,
    required this.onCreateInvoice,
    required this.onMarkPaid,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _SubHeader(
          icon: LucideIcons.receipt,
          accent: SwadeshiFinColors.navy,
          title: 'Invoices',
          subtitle: '${invoices.length} bill${invoices.length == 1 ? '' : 's'} tracked',
          trailing: ElevatedButton.icon(
            onPressed: onCreateInvoice,
            style: ElevatedButton.styleFrom(
              backgroundColor: SwadeshiFinColors.orangeDeep,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(LucideIcons.plus, size: 15),
            label: const Text('New Invoice'),
          ),
        ),
        const SizedBox(height: 12),
        if (invoices.isEmpty)
          const _EmptyCard(
            icon: LucideIcons.receipt,
            title: 'No invoices yet',
            subtitle: 'Tap "New Invoice" to create your first GST-ready bill.',
          )
        else
          ...invoices.map((inv) {
            final status = (inv['status'] ?? 'sent').toString().toLowerCase();
            final isPaid = status == 'paid';
            final isOverdue = !isPaid &&
                status != 'cancelled' &&
                isDateBeforeToday(inv['due_date']?.toString());
            final badgeColor = isPaid
                ? SwadeshiFinColors.emerald
                : isOverdue
                    ? SwadeshiFinColors.rose
                    : SwadeshiFinColors.amber;

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          (inv['customer_name'] ?? 'Customer').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isOverdue ? 'OVERDUE' : status.toUpperCase(),
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: badgeColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${inv['invoice_number'] ?? '-'} · Due ${inv['due_date'] ?? '-'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        fmtInr(asDouble(inv['total_amount'])),
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                    ],
                  ),
                  if (!isPaid && status != 'cancelled') ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => onMarkPaid(inv),
                        icon: const Icon(LucideIcons.checkCircle2, size: 15),
                        label: const Text('Mark Paid'),
                        style: TextButton.styleFrom(
                          foregroundColor: SwadeshiFinColors.emerald,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Budgets View (Create + Progress Bars)
// ---------------------------------------------------------------------------
class BudgetsSubView extends StatelessWidget {
  final List<Map<String, dynamic>> budgets;
  final BudgetTotals totals;
  final VoidCallback onCreateBudget;

  const BudgetsSubView({
    super.key,
    required this.budgets,
    required this.totals,
    required this.onCreateBudget,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _SubHeader(
          icon: LucideIcons.target,
          accent: SwadeshiFinColors.amber,
          title: 'Budget Management',
          subtitle: 'Track monthly limits vs actual spend',
          trailing: ElevatedButton.icon(
            onPressed: onCreateBudget,
            style: ElevatedButton.styleFrom(
              backgroundColor: SwadeshiFinColors.orangeDeep,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(LucideIcons.plus, size: 15),
            label: const Text('New Budget'),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _KpiCell(
                label: 'Total Budget',
                value: fmtShortInr(totals.totalBudgeted),
                sub: '${budgets.length} active',
                accent: SwadeshiFinColors.navy,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiCell(
                label: 'Spent',
                value: fmtShortInr(totals.totalActual),
                sub: '${totals.usedPct.toStringAsFixed(0)}% used',
                accent: SwadeshiFinColors.orangeDeep,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiCell(
                label: totals.remaining >= 0 ? 'Remaining' : 'Over Limit',
                value: fmtShortInr(totals.remaining.abs()),
                sub: totals.remaining >= 0 ? 'On track' : 'Exceeded',
                accent: totals.remaining >= 0
                    ? SwadeshiFinColors.emerald
                    : SwadeshiFinColors.rose,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (budgets.isEmpty)
          const _EmptyCard(
            icon: LucideIcons.target,
            title: 'No budgets created',
            subtitle: 'Tap "New Budget" to set spending limits by category.',
          )
        else
          ...budgets.map((b) {
            final items = (b['budget_line_items'] as List?) ?? const [];
            final bTotal = items.fold<double>(
                0, (s, li) => s + (li is Map ? asDouble(li['budgeted_amount']) : 0));
            final bActual = items.fold<double>(
                0, (s, li) => s + (li is Map ? asDouble(li['actual_amount']) : 0));
            final pct = bTotal > 0 ? (bActual / bTotal).clamp(0.0, 1.0) : 0.0;
            final over = bActual > bTotal && bTotal > 0;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(14),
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
                          (b['budget_name'] ?? 'Budget').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                      ),
                      Text(
                        '${b['budget_year'] ?? DateTime.now().year} · ${(b['budget_type'] ?? 'annual')}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 7,
                      backgroundColor: context.surfaceMutedColor,
                      color: over ? SwadeshiFinColors.rose : SwadeshiFinColors.orange,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${fmtInr(bActual)} / ${fmtInr(bTotal)}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: context.mutedTextColor,
                        ),
                      ),
                      Text(
                        '${(bTotal > 0 ? (bActual / bTotal) * 100 : 0).toStringAsFixed(1)}%',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: over
                              ? SwadeshiFinColors.rose
                              : SwadeshiFinColors.emerald,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 5. GST & Tax View (mode-aware: Non-GST / Composition 5% / Regular GST)
// ---------------------------------------------------------------------------
class GstSubView extends StatefulWidget {
  final GstOverview gst;
  final List<GstFilingDueDate> filingDates;
  final String periodLabel;
  final GstSettings? gstSettings;
  final VoidCallback? onOpenGstSetup;

  const GstSubView({
    super.key,
    required this.gst,
    required this.filingDates,
    required this.periodLabel,
    this.gstSettings,
    this.onOpenGstSetup,
  });

  @override
  State<GstSubView> createState() => _GstSubViewState();
}

class _GstSubViewState extends State<GstSubView> {
  int _tab = 0;
  bool _showEmptySlabs = false;
  double? _thresholdOverride;

  final Map<String, bool> _regChecklist = {
    'sales': true,
    'purchases': false,
    'review': false,
    'export': false,
  };

  final Map<String, bool> _compChecklist = {
    'sales': true,
    'copy': false,
    'pay': false,
  };

  void _resetChecklists() {
    _regChecklist
      ..['sales'] = true
      ..['purchases'] = false
      ..['review'] = false
      ..['export'] = false;
    _compChecklist
      ..['sales'] = true
      ..['copy'] = false
      ..['pay'] = false;
  }

  @override
  void didUpdateWidget(covariant GstSubView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldScope = (
      oldWidget.periodLabel,
      oldWidget.gst.mode,
      oldWidget.gst.cmp08?.quarterLabel,
    );
    final newScope = (
      widget.periodLabel,
      widget.gst.mode,
      widget.gst.cmp08?.quarterLabel,
    );
    if (oldScope != newScope) {
      _resetChecklists();
    }
  }

  static const _tabs = [
    (0, 'Summary', LucideIcons.layoutGrid),
    (1, 'GSTR-1', LucideIcons.fileSpreadsheet),
    (2, 'GSTR-3B', LucideIcons.calculator),
    (3, 'ITC', LucideIcons.shoppingCart),
    (4, 'HSN', LucideIcons.package),
    (5, 'Dates', LucideIcons.calendar),
  ];

  void _copy(BuildContext context, String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Copied $label'),
        ),
      );
  }

  Future<void> _openSetup(BuildContext context) async {
    if (widget.onOpenGstSetup != null) {
      widget.onOpenGstSetup!();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SettingsScreen(initialTab: SettingsTab.restaurant),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _kpiPair(Widget left, Widget right) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const SizedBox(width: 10),
          Expanded(child: right),
        ],
      ),
    );
  }

  Widget _deadlineBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        style: GoogleFonts.inter(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  String _fmtRate(double rate) =>
      rate == rate.roundToDouble() ? rate.toInt().toString() : rate.toStringAsFixed(1);

  Widget _buildModeStaleNotice(
    BuildContext context,
    GstSettings settings,
  ) {
    final modeChanged = widget.gst.mode != settings.mode;
    final stateChanged = widget.gst.placeOfSupply != settings.stateCode;
    final rateChanged = widget.gst.defaultGstRate != null &&
        widget.gst.defaultGstRate != settings.defaultGstRate;
    final inclusiveChanged = widget.gst.pricesIncludeTax != null &&
        widget.gst.pricesIncludeTax != settings.pricesIncludeTax;
    if (!modeChanged && !stateChanged && !rateChanged && !inclusiveChanged) {
      return const SizedBox.shrink();
    }
    final summary = modeChanged
        ? 'GST mode updated to ${settings.mode.label}'
        : 'GST settings updated (${settings.mode.label}, ${_fmtRate(settings.defaultGstRate)}% ${settings.pricesIncludeTax ? 'Incl.' : 'Excl.'}, ${settings.stateCode})';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: SwadeshiFinColors.amber.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: SwadeshiFinColors.amber.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            LucideIcons.refreshCw,
            size: 14,
            color: SwadeshiFinColors.amber,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$summary. Tap Refresh above to recompute totals.',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNonGstView(BuildContext context, GstSettings settings) {
    final fyTurnover = widget.gst.fyTurnover;
    final fullFy = isFullFyWindow(widget.gst, widget.periodLabel);
    final defaultLimit = gstThresholdForState(settings.stateCode);
    final limit = _thresholdOverride ?? defaultLimit;
    final pct = limit > 0 ? ((fyTurnover / limit) * 100.0).clamp(0.0, 100.0) : 0.0;
    final remaining = (limit - fyTurnover).clamp(0.0, double.infinity);
    final nearLimit = pct >= 85;
    final isDark = context.isDark;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildModeStaleNotice(context, settings),
        // Hero Navy banner with Orange top stripe
        Container(
          decoration: BoxDecoration(
            gradient: SwadeshiFinColors.heroGradient,
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 3.5, color: SwadeshiFinColors.emerald),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: SwadeshiFinColors.emerald.withValues(alpha: 0.24),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFF6EE7B7).withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            '✓ Non-GST Cafe Mode',
                            maxLines: 1,
                            softWrap: false,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFA7F3D0),
                            ),
                          ),
                        ),
                        Text(
                          'No GST returns required',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'You do not need to file GST yet',
                      style: GoogleFonts.poppins(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'All bills print cleanly as Bill of Supply with ₹0 tax. We track your yearly turnover so you know early before hitting the registration limit.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        height: 1.4,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () => _openSetup(context),
                      icon: const Icon(LucideIcons.settings, size: 15),
                      label: const Text('Got a GSTIN? Turn on GST →'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.orangeDeep,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // FY Turnover Threshold Tracker
        _TopBorderCard(
          accent: nearLimit ? SwadeshiFinColors.orangeDeep : SwadeshiFinColors.navy,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Annual Registration Threshold Tracker',
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                fullFy
                    ? 'State: ${settings.stateCode} · FY sales from completed orders & invoices'
                    : 'State: ${settings.stateCode} · Window-scoped (${widget.periodLabel}), not full FY turnover',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: fullFy
                      ? context.mutedTextColor
                      : SwadeshiFinColors.amber,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final opt in const [
                    (limit: 2000000.0, label: '₹20L (Standard)'),
                    (limit: 1000000.0, label: '₹10L (Special States)'),
                  ]) ...[
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => setState(() => _thresholdOverride = opt.limit),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: limit == opt.limit
                                ? SwadeshiFinColors.navy
                                : context.surfaceMutedColor,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: limit == opt.limit
                                  ? SwadeshiFinColors.navy
                                  : context.borderColor,
                            ),
                          ),
                          child: Text(
                            opt.label,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: limit == opt.limit
                                  ? Colors.white
                                  : context.textColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (opt.limit == 2000000.0) const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${fmtInr(fyTurnover)} of ${fmtShortInr(limit)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _deadlineBadge(
                    '${pct.toStringAsFixed(1)}% used',
                    nearLimit
                        ? SwadeshiFinColors.orangeDeep
                        : SwadeshiFinColors.emerald,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: (pct / 100.0).clamp(0.0, 1.0),
                  minHeight: 10,
                  backgroundColor: context.surfaceMutedColor,
                  color: nearLimit
                      ? SwadeshiFinColors.orangeDeep
                      : SwadeshiFinColors.emerald,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                remaining > 0
                    ? '${fmtInr(remaining)} left before hitting the annual registration limit. Note: Zomato/Swiggy orders may have separate TCS rules.'
                    : 'Limit crossed! Register for GST within 30 days to avoid penalties.',
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  height: 1.35,
                  color: nearLimit
                      ? SwadeshiFinColors.orangeDeep
                      : context.mutedTextColor,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _kpiPair(
          _KpiCell(
            label: fullFy ? 'FY Sales (Non-GST)' : 'Window Sales (Non-GST)',
            value: fmtInr(fyTurnover),
            sub: fullFy ? widget.periodLabel : '${widget.periodLabel} only',
            accent: SwadeshiFinColors.navy,
          ),
          _KpiCell(
            label: 'Tax Charged',
            value: widget.gst.totalTax > 0
                ? fmtInr(widget.gst.totalTax)
                : '₹0 tax charged',
            sub: widget.gst.totalTax > 0
                ? 'Prior GST recorded · ₹0 now'
                : 'Bill of Supply active',
            accent: SwadeshiFinColors.orangeDeep,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark
                ? SwadeshiFinColors.emerald.withValues(alpha: 0.12)
                : const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: SwadeshiFinColors.emerald.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "What's Active on Your Bills Right Now",
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 8),
              for (final line in const [
                'POS, QuickServe & Mobile bills charge ₹0 GST (no invented 5%)',
                'Receipts print as "Bill of Supply"',
                'GSTR-1, GSTR-3B & HSN filing clutter stays hidden',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        LucideIcons.checkCircle2,
                        size: 14,
                        color: SwadeshiFinColors.emerald,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          line,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: context.textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompositionView(BuildContext context, GstSettings settings) {
    final cmp = widget.gst.cmp08 ??
        computeCmp08Summary(
          quarterTurnover: widget.gst.totalTaxable,
          fyTurnover: widget.gst.fyTurnover,
          stateCode: settings.stateCode,
        );
    final fullFy = isFullFyWindow(widget.gst, widget.periodLabel);
    final fullQuarter = isFullQuarterWindow(widget.gst, widget.periodLabel);
    final rateLabel = '${_fmtRate(cmp.taxRate)}%';
    final halfRateLabel = '${_fmtRate(cmp.taxRate / 2.0)}%';
    final capLabel = cmp.annualCap == 7500000.0
        ? '₹75L'
        : (cmp.annualCap == 15000000.0 ? '₹1.5 Cr' : fmtShortInr(cmp.annualCap));
    final capPct =
        cmp.annualCap > 0 ? (cmp.fyTurnover / cmp.annualCap) * 100.0 : 0.0;
    final capExceeded = capPct > 100.0;
    final doneCount = _compChecklist.values.where((v) => v).length;
    final summaryText =
        'CMP-08 ${cmp.quarterLabel} | GSTIN: ${settings.gstin.isEmpty ? 'Not Set' : settings.gstin} | '
        'Turnover: ${fmtInr(cmp.quarterTurnover)} | CGST ($halfRateLabel): ${fmtInr(cmp.cgst, exact: true)} | '
        'SGST ($halfRateLabel): ${fmtInr(cmp.sgst, exact: true)} | Total $rateLabel Due: ${fmtInr(cmp.totalTax, exact: true)}';

    final steps = [
      (
        key: 'sales',
        title: '1. Verify quarterly sales total',
        desc: fullQuarter
            ? 'Includes ${widget.gst.posOrderCount} POS bills + ${widget.gst.invoiceCount} invoices (${fmtInr(cmp.quarterTurnover)}).'
            : 'Window-scoped (${widget.periodLabel}): ${widget.gst.posOrderCount} POS bills + ${widget.gst.invoiceCount} invoices (${fmtInr(cmp.quarterTurnover)}). Not full quarter.',
      ),
      (
        key: 'copy',
        title: '2. Copy numbers into CMP-08 Table 3(1)',
        desc:
            'Outward: ${fmtInr(cmp.quarterTurnover)} · CGST ($halfRateLabel): ${fmtInr(cmp.cgst, exact: true)} · SGST ($halfRateLabel): ${fmtInr(cmp.sgst, exact: true)}.',
      ),
      (
        key: 'pay',
        title: '3. Pay $rateLabel & file annual GSTR-4',
        desc:
            'CMP-08 due ${DateFormat('dd MMM yyyy').format(cmp.dueDate)}. Annual GSTR-4 due June 30 following the financial year (FY 2024–25 onward).',
      ),
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildModeStaleNotice(context, settings),
        if (!fullFy || !fullQuarter)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: SwadeshiFinColors.amber.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: SwadeshiFinColors.amber.withValues(alpha: 0.35),
              ),
            ),
            child: Text(
              (!fullFy && !fullQuarter)
                  ? 'Partial window: showing ${widget.periodLabel} orders/invoices only, not complete FY or full quarter turnover.'
                  : (!fullQuarter
                      ? 'Partial quarter: FY cap uses full-year turnover, but CMP-08 shows ${widget.periodLabel} orders/invoices only.'
                      : 'Partial FY: CMP-08 covers full quarter, but FY cap shows ${widget.periodLabel} turnover only.'),
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: context.textColor,
              ),
            ),
          ),
        Container(
          decoration: BoxDecoration(
            gradient: SwadeshiFinColors.heroGradient,
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 3.5, color: SwadeshiFinColors.amber),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: SwadeshiFinColors.amber.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFFFDE68A).withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            'Composition Scheme · $rateLabel Flat',
                            maxLines: 1,
                            softWrap: false,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFFDE68A),
                            ),
                          ),
                        ),
                        Text(
                          'Quarterly CMP-08',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Text(
                      'Simple $rateLabel Turnover Tax',
                      style: GoogleFonts.poppins(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Bills do not charge GST to customers and print "$compositionDeclaration". Pay $rateLabel flat ($halfRateLabel CGST + $halfRateLabel SGST). No ITC.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        height: 1.4,
                        color: Colors.white.withValues(alpha: 0.86),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () =>
                              _copy(context, summaryText, 'CMP-08 summary'),
                          icon: const Icon(LucideIcons.copy, size: 14),
                          label: const Text('Copy CMP-08'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: SwadeshiFinColors.orangeDeep,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _openSetup(context),
                          icon: const Icon(LucideIcons.settings, size: 14),
                          label: const Text('GST Setup'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white38),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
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
        const SizedBox(height: 12),
        _kpiPair(
          _KpiCell(
            label: fullQuarter ? 'Q Turnover' : 'Window Turnover',
            value: fmtInr(cmp.quarterTurnover),
            sub: fullQuarter ? cmp.quarterLabel : widget.periodLabel,
            accent: SwadeshiFinColors.navy,
          ),
          _KpiCell(
            label: 'CMP-08 Due ($rateLabel)',
            value: fmtInr(cmp.totalTax, exact: true),
            sub: 'C ${fmtShortInr(cmp.cgst)} · S ${fmtShortInr(cmp.sgst)}',
            accent: SwadeshiFinColors.orangeDeep,
          ),
        ),
        const SizedBox(height: 10),
        _kpiPair(
          _KpiCell(
            label: 'Next Due Date',
            value: DateFormat('dd MMM yyyy').format(cmp.dueDate),
            sub: cmp.daysRemaining >= 0
                ? '${cmp.daysRemaining} days left'
                : 'Overdue',
            accent: cmp.daysRemaining >= 0
                ? SwadeshiFinColors.emerald
                : SwadeshiFinColors.rose,
          ),
          _KpiCell(
            label: fullFy ? 'FY vs $capLabel Cap' : 'Window vs $capLabel Cap',
            value: '${capPct.toStringAsFixed(1)}%',
            sub: fullFy
                ? '${fmtShortInr(cmp.fyTurnover)} used'
                : '${fmtShortInr(cmp.fyTurnover)} in window',
            accent: capExceeded
                ? SwadeshiFinColors.rose
                : const Color(0xFFB45309),
          ),
        ),
        const SizedBox(height: 14),
        _TopBorderCard(
          accent: SwadeshiFinColors.amber,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CMP-08 Filing Checklist',
                          style: GoogleFonts.poppins(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        Text(
                          '3 steps on gst.gov.in — under 5 minutes',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _deadlineBadge('$doneCount/3 done', const Color(0xFFB45309)),
                ],
              ),
              const SizedBox(height: 10),
              for (final step in steps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ChecklistRow(
                    checked: _compChecklist[step.key] ?? false,
                    title: step.title,
                    subtitle: step.desc,
                    onTap: () => setState(
                      () => _compChecklist[step.key] =
                          !(_compChecklist[step.key] ?? false),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRegularView(BuildContext context, GstSettings settings) {
    final g = widget.gst;
    final doneSteps = _regChecklist.values.where((v) => v).length;
    final activeSlabs = g.slabs.where((s) => s.transactions > 0).toList();
    final emptyCount = g.slabs.length - activeSlabs.length;
    final visibleSlabs =
        _showEmptySlabs || activeSlabs.isEmpty ? g.slabs : activeSlabs;

    final gstr3bAllText =
        '3.1(a) Taxable=${g.taxable31a.toStringAsFixed(2)}, '
        'CGST=${g.cgst.toStringAsFixed(2)}, SGST=${g.sgst.toStringAsFixed(2)}, '
        'IGST=${g.igst.toStringAsFixed(2)} | '
        '3.1(c) Nil/Exempt=${g.exemptTaxable.toStringAsFixed(2)} | '
        '4(A)(5) ITC=${g.eligibleItc.toStringAsFixed(2)} | '
        '6.1 Net Payable=${g.netPayable.toStringAsFixed(2)}';

    final helperSteps = [
      (
        key: 'sales',
        title: '1. Verify Sales & B2B Invoices',
        desc:
            '${g.posOrderCount} POS bills + ${g.invoiceCount} invoices synced (${fmtInr(g.totalTaxable)} taxable).',
      ),
      (
        key: 'purchases',
        title: '2. Log Purchase Bills (Optional @5%)',
        desc: g.itcAllowed
            ? 'Eligible ITC ${fmtInr(g.eligibleItc)} reduces output tax.'
            : '5% food rate cannot claim ITC — logged for P&L profit only.',
      ),
      (
        key: 'review',
        title: '3. Review GSTR-3B Portal Boxes',
        desc:
            '3.1(a): ${fmtInr(g.taxable31a)} · 3.1(c): ${fmtInr(g.exemptTaxable)} · 6.1 Net Cash: ${fmtInr(g.netPayable)}.',
      ),
      (
        key: 'export',
        title: '4. Copy Summary & Share with CA',
        desc: 'Use Copy buttons in GSTR-1 / GSTR-3B to paste directly on gst.gov.in.',
      ),
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildModeStaleNotice(context, settings),
        _SubHeader(
          icon: LucideIcons.landmark,
          accent: SwadeshiFinColors.emerald,
          title: 'GST & Tax Compliance',
          subtitle:
              '${settings.gstin.isNotEmpty ? '${settings.gstin} · ' : ''}${g.placeOfSupply} · ${settings.defaultGstRate.toInt()}% (${settings.pricesIncludeTax ? 'Incl.' : 'Excl.'})',
          trailing: TextButton(
            onPressed: () => _openSetup(context),
            style: TextButton.styleFrom(
              foregroundColor: SwadeshiFinColors.navy,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Setup'),
          ),
        ),
        const SizedBox(height: 12),
        // Wrapped 3x2 grid — zero horizontal clipping
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: context.surfaceMutedColor,
            borderRadius: BorderRadius.circular(14),
          ),
          child: GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 3,
            crossAxisSpacing: 6,
            mainAxisSpacing: 6,
            childAspectRatio: 2.0,
            children: _tabs.map((t) {
              final active = _tab == t.$1;
              return GestureDetector(
                onTap: () => setState(() => _tab = t.$1),
                child: Container(
                  decoration: BoxDecoration(
                    color: active ? SwadeshiFinColors.navy : context.cardColor,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: active ? SwadeshiFinColors.navy : context.borderColor,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        t.$3,
                        size: 14,
                        color: active ? Colors.white : context.mutedTextColor,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        t.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: active ? Colors.white : context.textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 14),
        if (_tab == 0) ...[
          _kpiPair(
            _KpiCell(
              label: 'Taxable Value',
              value: fmtInr(g.totalTaxable),
              sub: '${g.posOrderCount} POS · ${g.invoiceCount} inv',
              accent: SwadeshiFinColors.navy,
            ),
            _KpiCell(
              label: 'Output Tax',
              value: fmtInr(g.totalTax),
              sub: 'C ${fmtShortInr(g.cgst)} · S ${fmtShortInr(g.sgst)}',
              accent: SwadeshiFinColors.emerald,
            ),
          ),
          const SizedBox(height: 10),
          _kpiPair(
            _KpiCell(
              label: 'Eligible ITC',
              value: fmtInr(g.eligibleItc),
              sub: g.itcAllowed
                  ? 'Claimable (${settings.defaultGstRate.toInt()}%)'
                  : 'N/A on 5% food rate',
              accent: SwadeshiFinColors.blue,
            ),
            _KpiCell(
              label: 'Net Payable',
              value: fmtInr(g.netPayable),
              sub: 'Eff. ${g.effectiveRate.toStringAsFixed(1)}% · after ITC',
              accent: SwadeshiFinColors.orangeDeep,
            ),
          ),
          const SizedBox(height: 14),
          // Non-wrapping deadline pills strip
          Text(
            'FILING DEADLINES',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: context.mutedTextColor,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: widget.filingDates.map((fd) {
              final color = fd.isOverdue
                  ? SwadeshiFinColors.rose
                  : fd.daysRemaining <= 7
                      ? SwadeshiFinColors.amber
                      : fd.name == 'GSTR-9'
                          ? SwadeshiFinColors.blue
                          : SwadeshiFinColors.emerald;
              final badge = fd.isOverdue
                  ? 'Overdue'
                  : '${fd.daysRemaining}d left';
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: context.isDark ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: color.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      fd.name,
                      maxLines: 1,
                      softWrap: false,
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _deadlineBadge(badge, color),
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          // Active Tax Slabs + "Show empty slabs" toggle
          Row(
            children: [
              Expanded(
                child: Text(
                  'TAX COLLECTION BY RATE SLAB',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
              if (emptyCount > 0 && activeSlabs.isNotEmpty)
                TextButton(
                  onPressed: () =>
                      setState(() => _showEmptySlabs = !_showEmptySlabs),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    _showEmptySlabs
                        ? 'Hide empty slabs'
                        : 'Show empty slabs ($emptyCount)',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: SwadeshiFinColors.navy,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ...visibleSlabs.map((slab) {
            final color = switch (slab.key) {
              'exempt' => SwadeshiFinColors.slate,
              'gst5' => SwadeshiFinColors.emerald,
              'gst12' => SwadeshiFinColors.blue,
              'gst18' => SwadeshiFinColors.navy,
              _ => SwadeshiFinColors.orangeDeep,
            };
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              child: _TopBorderCard(
                accent: color,
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            slab.label,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: color,
                            ),
                          ),
                          Text(
                            'Taxable: ${fmtInr(slab.taxable)} · ${slab.transactions} txns',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      fmtInr(slab.tax),
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 10),
          // 4-Step Guided Filing Helper
          _TopBorderCard(
            accent: SwadeshiFinColors.orangeDeep,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '4-Step Guided Filing Helper',
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            '${widget.periodLabel} · ${g.placeOfSupply}',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _deadlineBadge(
                      '$doneSteps/4 done',
                      SwadeshiFinColors.orangeDeep,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final step in helperSteps)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _ChecklistRow(
                      checked: _regChecklist[step.key] ?? false,
                      title: step.title,
                      subtitle: step.desc,
                      onTap: () => setState(
                        () => _regChecklist[step.key] =
                            !(_regChecklist[step.key] ?? false),
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                ElevatedButton.icon(
                  onPressed: () =>
                      _copy(context, gstr3bAllText, 'GSTR-3B portal summary'),
                  icon: const Icon(LucideIcons.copy, size: 14),
                  label: const Text('Copy GSTR-3B Summary'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SwadeshiFinColors.navy,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else if (_tab == 1) ...[
          _TopBorderCard(
            accent: SwadeshiFinColors.blue,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'GSTR-1 Outward Supplies',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _copy(
                        context,
                        'GSTR-1 (${widget.periodLabel}) | POS: ${g.placeOfSupply} | '
                            'Table 4A B2B (${g.b2bCount}): ${fmtInr(g.b2bTaxable)} | '
                            'Table 7 B2CS (${g.b2cCount}): ${fmtInr(g.b2cTaxable)} | '
                            'Total: ${fmtInr(g.totalTaxable)}',
                        'GSTR-1 summary',
                      ),
                      icon: const Icon(LucideIcons.copy, size: 14),
                      label: const Text('Copy'),
                    ),
                  ],
                ),
                Text(
                  'Place of Supply: ${g.placeOfSupply}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
                const SizedBox(height: 8),
                _StatementRow(
                  label: 'Table 4A · B2B (${g.b2bCount})',
                  value: fmtInr(g.b2bTaxable),
                ),
                _StatementRow(
                  label: 'Table 7 · B2CS (${g.b2cCount})',
                  value: fmtInr(g.b2cTaxable),
                ),
                const Divider(height: 16),
                _StatementRow(
                  label: 'Total Outward Taxable',
                  value: fmtInr(g.totalTaxable),
                  bold: true,
                ),
              ],
            ),
          ),
        ] else if (_tab == 2) ...[
          _TopBorderCard(
            accent: SwadeshiFinColors.navy,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'GSTR-3B Portal Boxes',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            'Matches exact table codes on gst.gov.in',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () =>
                          _copy(context, gstr3bAllText, 'all GSTR-3B boxes'),
                      icon: const Icon(LucideIcons.copy, size: 13),
                      label: const Text('Copy All'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.orangeDeep,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _PortalBoxRow(
                  code: '3.1(a)',
                  title: 'Outward taxable supplies (excl. exempt)',
                  details:
                      'Taxable ${fmtInr(g.taxable31a)} · C ${fmtInr(g.cgst)} · S ${fmtInr(g.sgst)} · I ${fmtInr(g.igst)}',
                  accent: SwadeshiFinColors.navy,
                  onCopy: () => _copy(
                    context,
                    '3.1(a) Taxable=${g.taxable31a.toStringAsFixed(2)}, CGST=${g.cgst.toStringAsFixed(2)}, SGST=${g.sgst.toStringAsFixed(2)}, IGST=${g.igst.toStringAsFixed(2)}',
                    'Box 3.1(a)',
                  ),
                ),
                const SizedBox(height: 8),
                _PortalBoxRow(
                  code: '3.1(c)',
                  title: 'Other outward supplies (Nil rated, exempted)',
                  details: 'Nil/Exempt ${fmtInr(g.exemptTaxable)}',
                  accent: SwadeshiFinColors.slate,
                  onCopy: () => _copy(
                    context,
                    '3.1(c) Nil/Exempt=${g.exemptTaxable.toStringAsFixed(2)}',
                    'Box 3.1(c)',
                  ),
                ),
                const SizedBox(height: 8),
                _PortalBoxRow(
                  code: '4(A)(5)',
                  title: g.itcAllowed
                      ? 'All other ITC (Eligible)'
                      : 'All other ITC (Ineligible @5%)',
                  details: g.itcAllowed
                      ? 'Eligible ITC ${fmtInr(g.eligibleItc)}'
                      : '₹0 — 5% restaurant service is without ITC',
                  accent: g.itcAllowed
                      ? SwadeshiFinColors.emerald
                      : SwadeshiFinColors.amber,
                  onCopy: () => _copy(
                    context,
                    '4(A)(5) ITC=${g.eligibleItc.toStringAsFixed(2)}',
                    'Box 4(A)(5)',
                  ),
                ),
                const SizedBox(height: 8),
                _PortalBoxRow(
                  code: '6.1',
                  title: 'Net Tax Payable (Cash)',
                  details:
                      'Total ${fmtInr(g.netPayable)} (after eligible ITC)',
                  accent: SwadeshiFinColors.orangeDeep,
                  onCopy: () => _copy(
                    context,
                    '6.1 Net Tax Payable=${g.netPayable.toStringAsFixed(2)}',
                    'Box 6.1',
                  ),
                ),
              ],
            ),
          ),
        ] else if (_tab == 3) ...[
          _TopBorderCard(
            accent: g.itcAllowed
                ? SwadeshiFinColors.emerald
                : SwadeshiFinColors.amber,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Input Tax Credit (ITC)',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  g.itcAllowed
                      ? 'Your ${settings.defaultGstRate.toInt()}% GST slab allows claiming eligible Input Tax Credit against output tax.'
                      : 'Under Indian GST Notification 11/2017, restaurants charging 5% GST cannot claim Input Tax Credit on purchases. Purchase GST is tracked as an expense for P&L only.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    height: 1.4,
                    color: context.mutedTextColor,
                  ),
                ),
                const SizedBox(height: 10),
                _StatementRow(
                  label: 'Eligible ITC Claimable',
                  value: fmtInr(g.eligibleItc),
                  bold: true,
                  valueColor: g.itcAllowed
                      ? SwadeshiFinColors.emerald
                      : SwadeshiFinColors.amber,
                ),
              ],
            ),
          ),
        ] else if (_tab == 4) ...[
          g.hsnRows.isEmpty
              ? const _EmptyCard(
                  icon: LucideIcons.package,
                  title: 'No HSN entries yet',
                  subtitle:
                      'Completed orders and invoices automatically populate HSN 996331 rows.',
                )
              : Column(
                  children: g.hsnRows.map((row) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'HSN ${row.hsnCode} · ${row.rate.toStringAsFixed(0)}%',
                                  style: GoogleFonts.poppins(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: SwadeshiFinColors.navy,
                                  ),
                                ),
                                Text(
                                  '${row.description} · Qty ${row.quantity.toStringAsFixed(0)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                fmtInr(row.taxableValue),
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: context.textColor,
                                ),
                              ),
                              Text(
                                'Tax ${fmtInr(row.totalTax)}',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: SwadeshiFinColors.emerald,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ] else ...[
          ...widget.filingDates.map((fd) {
            final color = fd.isOverdue
                ? SwadeshiFinColors.rose
                : fd.daysRemaining <= 7
                    ? SwadeshiFinColors.amber
                    : fd.name == 'GSTR-9'
                        ? SwadeshiFinColors.blue
                        : SwadeshiFinColors.emerald;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              child: _TopBorderCard(
                accent: color,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            fd.name,
                            maxLines: 1,
                            softWrap: false,
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            'Due ${DateFormat('dd MMM yyyy').format(fd.date)} · ${fd.period}',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _deadlineBadge(
                      fd.isOverdue ? 'Overdue' : '${fd.daysRemaining}d left',
                      color,
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.gstSettings != null) {
      return switch (widget.gstSettings!.mode) {
        GstRegistrationMode.none => _buildNonGstView(context, widget.gstSettings!),
        GstRegistrationMode.composition =>
          _buildCompositionView(context, widget.gstSettings!),
        GstRegistrationMode.regular =>
          _buildRegularView(context, widget.gstSettings!),
      };
    }

    return ListenableBuilder(
      listenable: AccessController(),
      builder: (context, _) {
        final settings = GstSettings.fromAccessController();
        return switch (settings.mode) {
          GstRegistrationMode.none => _buildNonGstView(context, settings),
          GstRegistrationMode.composition =>
            _buildCompositionView(context, settings),
          GstRegistrationMode.regular => _buildRegularView(context, settings),
        };
      },
    );
  }
}

class _ChecklistRow extends StatelessWidget {
  final bool checked;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ChecklistRow({
    required this.checked,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = checked
        ? SwadeshiFinColors.emerald.withValues(alpha: context.isDark ? 0.16 : 0.08)
        : context.surfaceMutedColor.withValues(alpha: 0.45);
    final border = checked
        ? SwadeshiFinColors.emerald.withValues(alpha: 0.45)
        : context.borderColor;
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 19,
              height: 19,
              margin: const EdgeInsets.only(top: 1),
              decoration: BoxDecoration(
                color: checked ? SwadeshiFinColors.emerald : Colors.transparent,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: checked
                      ? SwadeshiFinColors.emerald
                      : context.mutedTextColor,
                  width: 1.6,
                ),
              ),
              child: checked
                  ? const Icon(LucideIcons.check, size: 12, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      height: 1.3,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PortalBoxRow extends StatelessWidget {
  final String code;
  final String title;
  final String details;
  final Color accent;
  final VoidCallback onCopy;

  const _PortalBoxRow({
    required this.code,
    required this.title,
    required this.details,
    required this.accent,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: context.isDark ? 0.14 : 0.06),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              code,
              maxLines: 1,
              softWrap: false,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                Text(
                  details,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy $code',
            onPressed: onCopy,
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons.copy, size: 15, color: accent),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 6. Reports & Cash Drawer View
// ---------------------------------------------------------------------------
class ReportsDrawerSubView extends StatelessWidget {
  final ProfitLossSummary pl;
  final GstOverview gst;
  final String periodLabel;
  final List<Map<String, dynamic>> orders;
  final List<Map<String, dynamic>> expenses;
  final VoidCallback onPrint;

  const ReportsDrawerSubView({
    super.key,
    required this.pl,
    required this.gst,
    required this.periodLabel,
    required this.orders,
    required this.expenses,
    required this.onPrint,
  });

  Future<void> _copyCsv(BuildContext context) async {
    final csv = [
      'Metric,Amount (INR)',
      'Period,"$periodLabel"',
      'Total Revenue,${pl.totalRevenue.toStringAsFixed(2)}',
      'COGS,${pl.totalCogs.toStringAsFixed(2)}',
      'Gross Profit,${pl.grossProfit.toStringAsFixed(2)}',
      'Operating Expenses,${pl.totalOpex.toStringAsFixed(2)}',
      'NC Orders (${pl.ncOrderCount}),${pl.ncOrderAmount.toStringAsFixed(2)}',
      'Net Profit,${pl.netProfit.toStringAsFixed(2)}',
      'Profit Margin %,${pl.profitMarginPct.toStringAsFixed(2)}',
      'GST Taxable,${gst.totalTaxable.toStringAsFixed(2)}',
      'GST Output Tax,${gst.totalTax.toStringAsFixed(2)}',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: csv));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Financial CSV summary copied to clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _SubHeader(
          icon: LucideIcons.fileText,
          accent: SwadeshiFinColors.slate,
          title: 'Reports & Cash Register',
          subtitle: 'Thermal print, CSV export & drawer check',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: onPrint,
                style: ElevatedButton.styleFrom(
                  backgroundColor: SwadeshiFinColors.navy,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(LucideIcons.printer, size: 16),
                label: const Text('Print P&L'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _copyCsv(context),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(LucideIcons.copy, size: 16),
                label: const Text('Copy CSV'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        CashDrawerReconciliationCard(
          orders: orders,
          expenses: expenses,
        ),
      ],
    );
  }
}

class _SubHeader extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _SubHeader({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: context.mutedTextColor),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: context.mutedTextColor,
            ),
          ),
        ],
      ),
    );
  }
}
