import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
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
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: accent,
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
// 5. GST & Tax View (wrapped 3×2 grid — zero horizontal clipping)
// ---------------------------------------------------------------------------
class GstSubView extends StatefulWidget {
  final GstOverview gst;
  final List<GstFilingDueDate> filingDates;
  final String periodLabel;

  const GstSubView({
    super.key,
    required this.gst,
    required this.filingDates,
    required this.periodLabel,
  });

  @override
  State<GstSubView> createState() => _GstSubViewState();
}

class _GstSubViewState extends State<GstSubView> {
  int _tab = 0;

  static const _tabs = [
    (0, 'Summary', LucideIcons.layoutGrid),
    (1, 'GSTR-1', LucideIcons.fileSpreadsheet),
    (2, 'GSTR-3B', LucideIcons.calculator),
    (3, 'ITC', LucideIcons.shoppingCart),
    (4, 'HSN', LucideIcons.package),
    (5, 'Dates', LucideIcons.calendar),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _SubHeader(
          icon: LucideIcons.landmark,
          accent: SwadeshiFinColors.emerald,
          title: 'GST & Tax Compliance',
          subtitle: widget.periodLabel,
        ),
        const SizedBox(height: 12),
        // Wrapped 3x2 grid — every tab visible with zero horizontal scrolling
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
            childAspectRatio: 2.05,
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
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: [
              _KpiCell(
                label: 'Taxable Value',
                value: fmtInr(widget.gst.totalTaxable),
                sub: widget.periodLabel,
                accent: SwadeshiFinColors.navy,
              ),
              _KpiCell(
                label: 'Output Tax',
                value: fmtInr(widget.gst.totalTax),
                sub: 'C ${fmtShortInr(widget.gst.cgst)} · S ${fmtShortInr(widget.gst.sgst)}',
                accent: SwadeshiFinColors.emerald,
              ),
              _KpiCell(
                label: 'Effective Rate',
                value: '${widget.gst.effectiveRate.toStringAsFixed(2)}%',
                sub: 'Weighted avg',
                accent: SwadeshiFinColors.blue,
              ),
              _KpiCell(
                label: 'Net Liability',
                value: fmtInr(widget.gst.totalTax),
                sub: 'Before ITC',
                accent: SwadeshiFinColors.orangeDeep,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'TAX COLLECTION BY RATE SLAB',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: context.mutedTextColor,
            ),
          ),
          const SizedBox(height: 8),
          ...widget.gst.slabs.map((slab) {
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
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            slab.label,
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
        ] else if (_tab == 1) ...[
          _TopBorderCard(
            accent: SwadeshiFinColors.blue,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GSTR-1 Outward Supplies',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 8),
                _StatementRow(
                  label: 'B2B Invoices (${widget.gst.b2bCount})',
                  value: fmtInr(widget.gst.b2bTaxable),
                ),
                _StatementRow(
                  label: 'B2C Sales (${widget.gst.b2cCount})',
                  value: fmtInr(widget.gst.b2cTaxable),
                ),
                const Divider(height: 16),
                _StatementRow(
                  label: 'Total Outward Taxable',
                  value: fmtInr(widget.gst.totalTaxable),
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
                Text(
                  'GSTR-3B Monthly Summary',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 8),
                _StatementRow(label: 'Taxable Value (3.1)', value: fmtInr(widget.gst.totalTaxable)),
                _StatementRow(label: 'CGST Payable', value: fmtInr(widget.gst.cgst)),
                _StatementRow(label: 'SGST Payable', value: fmtInr(widget.gst.sgst)),
                _StatementRow(label: 'IGST Payable', value: fmtInr(widget.gst.igst)),
                const Divider(height: 16),
                _StatementRow(
                  label: 'Total Tax Liability',
                  value: fmtInr(widget.gst.totalTax),
                  bold: true,
                  valueColor: SwadeshiFinColors.orangeDeep,
                ),
              ],
            ),
          ),
        ] else if (_tab == 3) ...[
          const _EmptyCard(
            icon: LucideIcons.shoppingCart,
            title: 'Input Tax Credit (ITC)',
            subtitle: 'Add vendor GST invoices under Expenses / Web portal to claim ITC offset against output tax.',
          ),
        ] else if (_tab == 4) ...[
          widget.gst.hsnRows.isEmpty
              ? const _EmptyCard(
                  icon: LucideIcons.package,
                  title: 'No HSN entries yet',
                  subtitle: 'Completed orders and invoices automatically populate HSN 996331 rows.',
                )
              : Column(
                  children: widget.gst.hsnRows.map((row) {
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
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        fd.isOverdue ? 'Overdue' : '${fd.daysRemaining}d left',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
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
