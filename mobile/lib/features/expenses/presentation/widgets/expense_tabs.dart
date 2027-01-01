import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../financial/data/financial_models.dart';
import '../../data/expense_models.dart';

class _ExpenseCardBox extends StatelessWidget {
  final Widget child;
  final Color? topAccent;
  final EdgeInsetsGeometry padding;

  const _ExpenseCardBox({
    required this.child,
    this.topAccent,
    this.padding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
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
          if (topAccent != null) Container(height: 3, color: topAccent),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// TAB 1: Overview — Swadeshi Hero + 2x2 KPIs + Trend + Donut + Alerts + Recent.
class ExpenseOverviewTab extends StatelessWidget {
  final ExpenseSummary summary;
  final List<Map<String, dynamic>> recentExpenses;
  final List<ExpenseCategoryInfo> customCategories;
  final ValueChanged<Map<String, dynamic>> onTapExpense;
  final VoidCallback onOpenLedger;
  final VoidCallback onOpenAdd;

  const ExpenseOverviewTab({
    super.key,
    required this.summary,
    required this.recentExpenses,
    required this.customCategories,
    required this.onTapExpense,
    required this.onOpenLedger,
    required this.onOpenAdd,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 92),
      children: [
        // Swadeshi Hero Card
        Container(
          decoration: BoxDecoration(
            gradient: SwadeshiFinColors.heroGradient,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: SwadeshiFinColors.navy.withValues(alpha: 0.28),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 3.5, color: SwadeshiFinColors.orange),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            'THIS MONTH • ${DateFormat('MMM yyyy').format(now).toUpperCase()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: Colors.white.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            summary.isNewMonthZero
                                ? 'New month · Day ${now.day}'
                                : summary.hasPrevMonthData
                                    ? '${summary.momChangePct > 0 ? '+' : ''}${summary.momChangePct.toStringAsFixed(1)}% MoM'
                                    : 'Current period',
                            maxLines: 1,
                            softWrap: false,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        fmtInr(summary.thisMonthTotal),
                        style: GoogleFonts.poppins(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 1.1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _heroMini(
                            'Last 30 Days',
                            fmtShortInr(summary.last30Total),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _heroMini(
                            'Daily Avg',
                            fmtShortInr(summary.dailyAverage),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _heroMini(
                            'Categories',
                            '${summary.activeCategoriesCount}',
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

        // 2x2 Operational KPI Strip
        Row(
          children: [
            Expanded(
              child: _kpiTile(
                context,
                label: 'Inventory (FIFO)',
                value: fmtShortInr(summary.inventoryUsageCost),
                sub: 'Used this month',
                accent: SwadeshiFinColors.emerald,
                icon: LucideIcons.packageCheck,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiTile(
                context,
                label: 'Wastage Cost',
                value: fmtShortInr(summary.inventoryWastageCost),
                sub: '${summary.wastageCount} waste entries',
                accent: SwadeshiFinColors.rose,
                icon: LucideIcons.trash2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _kpiTile(
                context,
                label: 'Top Category',
                value: summary.topCategoryLabel,
                sub: fmtShortInr(summary.topCategoryAmount),
                accent: SwadeshiFinColors.orangeDeep,
                icon: LucideIcons.star,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiTile(
                context,
                label: 'Budget Used',
                value: summary.budgetIsConfigured
                    ? '${summary.budgetUsedPct}%'
                    : 'Not set',
                sub: summary.budgetIsConfigured
                    ? '${fmtShortInr(summary.budgetRemaining)} left'
                    : 'Set in Financials',
                accent: SwadeshiFinColors.blue,
                icon: LucideIcons.target,
              ),
            ),
          ],
        ),
        if (summary.dueRecurring.isNotEmpty) ...[
          const SizedBox(height: 12),
          InkWell(
            onTap: onOpenLedger,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SwadeshiFinColors.amber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: SwadeshiFinColors.amber.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.repeat, size: 18, color: SwadeshiFinColors.amber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${summary.dueRecurring.length} recurring ${summary.dueRecurring.length == 1 ? 'expense is' : 'expenses are'} due this month',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  Text(
                    'Log →',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: SwadeshiFinColors.orangeDeep,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),

        // Expense Trend (30d area line)
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.navy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Expense Trend (30 Days)',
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
                    fmtShortInr(summary.last30Total),
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: SwadeshiFinColors.navy,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (summary.dailyTrend.length < 2)
                _emptyChartPlaceholder(
                  context,
                  LucideIcons.trendingUp,
                  summary.dailyTrend.isEmpty
                      ? 'No expense data in the last 30 days'
                      : 'Add more days to visualize spend trend',
                )
              else
                SizedBox(
                  height: 165,
                  child: LineChart(
                    LineChartData(
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: context.borderColor,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 44,
                            getTitlesWidget: (v, _) => Text(
                              fmtShortInr(v),
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 22,
                            interval: (summary.dailyTrend.length / 4).ceilToDouble().clamp(1, 30),
                            getTitlesWidget: (v, _) {
                              final i = v.toInt();
                              if (i < 0 || i >= summary.dailyTrend.length) {
                                return const SizedBox.shrink();
                              }
                              return Text(
                                DateFormat('d/M').format(summary.dailyTrend[i].date),
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  color: context.mutedTextColor,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          isCurved: true,
                          color: SwadeshiFinColors.navy,
                          barWidth: 2.5,
                          dotData: const FlDotData(show: false),
                          belowBarData: BarAreaData(
                            show: true,
                            color: SwadeshiFinColors.navy.withValues(alpha: 0.14),
                          ),
                          spots: [
                            for (int i = 0; i < summary.dailyTrend.length; i++)
                              FlSpot(i.toDouble(), summary.dailyTrend[i].amount),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Category Breakdown Donut
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.orangeDeep,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Category Breakdown',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 10),
              if (summary.categoryBreakdown.isEmpty)
                _emptyChartPlaceholder(
                  context,
                  LucideIcons.pieChart,
                  'No expenses logged this month',
                )
              else
                Builder(
                  builder: (context) {
                    final all = summary.categoryBreakdown;
                    final display = all.length <= 6
                        ? all
                        : [
                            ...all.take(5),
                            ExpenseCategoryBucket(
                              slug: '_other_grouped',
                              label: 'Other (${all.length - 5})',
                              amount: all.skip(5).fold<double>(0, (s, b) => s + b.amount),
                              percentage: all.skip(5).fold<double>(0, (s, b) => s + b.percentage),
                              color: const Color(0xFF64748B),
                            ),
                          ];
                    return Row(
                      children: [
                        SizedBox(
                          width: 112,
                          height: 112,
                          child: PieChart(
                            PieChartData(
                              centerSpaceRadius: 30,
                              sectionsSpace: 2,
                              sections: display
                                  .map(
                                    (b) => PieChartSectionData(
                                      value: b.amount,
                                      color: b.color,
                                      radius: 22,
                                      showTitle: false,
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            children: display
                                .map(
                                  (b) => Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 3),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: b.color,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            b.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 11.5,
                                              color: context.textColor,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '${fmtShortInr(b.amount)} · ${b.percentage.round()}%',
                                          style: GoogleFonts.inter(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: context.textColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Smart Alerts
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.emerald,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Smart Alerts',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 8),
              for (final a in summary.alerts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        a.severity == 'warn'
                            ? LucideIcons.alertTriangle
                            : (a.severity == 'ok'
                                ? LucideIcons.checkCircle2
                                : LucideIcons.lightbulb),
                        size: 16,
                        color: a.severity == 'warn'
                            ? SwadeshiFinColors.amber
                            : (a.severity == 'ok'
                                ? SwadeshiFinColors.emerald
                                : SwadeshiFinColors.blue),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          a.message,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: context.textColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        a.timeLabel,
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Recent Expenses
        _ExpenseCardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Recent Expenses',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  TextButton(
                    onPressed: onOpenLedger,
                    child: Text(
                      'View all →',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: SwadeshiFinColors.orangeDeep,
                      ),
                    ),
                  ),
                ],
              ),
              if (recentExpenses.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: TextButton.icon(
                      onPressed: onOpenAdd,
                      icon: const Icon(LucideIcons.plus, size: 16),
                      label: const Text('Record your first expense'),
                    ),
                  ),
                )
              else
                for (final e in recentExpenses.take(6)) ...[
                  const Divider(height: 12),
                  InkWell(
                    onTap: () => onTapExpense(e),
                    child: _recentMiniRow(context, e, customCategories),
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _heroMini(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 10,
              color: Colors.white.withValues(alpha: 0.78),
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
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiTile(
    BuildContext context, {
    required String label,
    required String value,
    required String sub,
    required Color accent,
    required IconData icon,
  }) {
    return _ExpenseCardBox(
      topAccent: accent,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
              Icon(icon, size: 14, color: accent),
            ],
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
                fontWeight: FontWeight.w800,
                color: context.textColor,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              color: context.mutedTextColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _recentMiniRow(
    BuildContext context,
    Map<String, dynamic> e,
    List<ExpenseCategoryInfo> customCats,
  ) {
    final cat = resolveExpenseCategory(e['category'], customCategories: customCats);
    final vendor = (e['vendor_name'] ?? '').toString().trim();
    final sub = (e['subcategory'] ?? '').toString().trim();
    final title = vendor.isNotEmpty ? vendor : (sub.isNotEmpty ? sub : cat.label);
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: cat.color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(cat.icon, size: 16, color: cat.color),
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
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              Text(
                '${cat.label} · ${fmtExpenseDate(e['expense_date'])}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  color: context.mutedTextColor,
                ),
              ),
            ],
          ),
        ),
        Text(
          '−${fmtInr(asExpenseDouble(e['amount']))}',
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: SwadeshiFinColors.rose,
          ),
        ),
      ],
    );
  }
}

/// TAB 2: Expenses Ledger — search, filters, sort, imports, recurring Log Now, CRUD.
class ExpenseLedgerTab extends StatelessWidget {
  final List<Map<String, dynamic>> expenses;
  final List<Map<String, dynamic>> dueRecurring;
  final List<ExpenseCategoryInfo> customCategories;
  final String searchQuery;
  final String selectedCategory;
  final String dateRange; // '7' | '30' | '90' | '365' | 'all'
  final String sortBy; // 'newest' | 'highest' | 'lowest'
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onCategoryChanged;
  final ValueChanged<String> onDateRangeChanged;
  final ValueChanged<String> onSortChanged;
  final VoidCallback onAddExpense;
  final VoidCallback onImportInventory;
  final VoidCallback onImportSalaries;
  final VoidCallback onCopyCsv;
  final ValueChanged<Map<String, dynamic>> onLogRecurring;
  final ValueChanged<Map<String, dynamic>> onEdit;
  final ValueChanged<Map<String, dynamic>> onDuplicate;
  final ValueChanged<Map<String, dynamic>> onDelete;

  const ExpenseLedgerTab({
    super.key,
    required this.expenses,
    required this.dueRecurring,
    required this.customCategories,
    required this.searchQuery,
    required this.selectedCategory,
    required this.dateRange,
    required this.sortBy,
    required this.onSearchChanged,
    required this.onCategoryChanged,
    required this.onDateRangeChanged,
    required this.onSortChanged,
    required this.onAddExpense,
    required this.onImportInventory,
    required this.onImportSalaries,
    required this.onCopyCsv,
    required this.onLogRecurring,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final total = expenses.fold<double>(0, (s, e) => s + asExpenseDouble(e['amount']));
    final filterCats = <ExpenseCategoryInfo>[
      ...kSystemExpenseCategories,
      ...customCategories,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 92),
      children: [
        // Total Pill + Quick Action Bar
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.navy,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: SwadeshiFinColors.navyGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      fmtInr(total),
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${expenses.length} ${expenses.length == 1 ? 'expense' : 'expenses'}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy CSV',
                    onPressed: onCopyCsv,
                    icon: const Icon(LucideIcons.copy, size: 17),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ElevatedButton.icon(
                      onPressed: onAddExpense,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.orangeDeep,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(LucideIcons.plus, size: 15),
                      label: const Text('Add Expense'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: onImportInventory,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SwadeshiFinColors.emerald,
                        side: BorderSide(color: SwadeshiFinColors.emerald.withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(LucideIcons.shoppingCart, size: 14),
                      label: const Text('Import Inventory'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: onImportSalaries,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SwadeshiFinColors.navy,
                        side: BorderSide(color: SwadeshiFinColors.navy.withValues(alpha: 0.45)),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(LucideIcons.users, size: 14),
                      label: const Text('Import Salaries'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Search + Date + Sort
        TextField(
          onChanged: onSearchChanged,
          decoration: InputDecoration(
            hintText: 'Search vendor, category, notes...',
            prefixIcon: const Icon(LucideIcons.search, size: 17),
            isDense: true,
            filled: true,
            fillColor: context.cardColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: context.borderColor),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final d in const [
                      ('7', '7d'),
                      ('30', '30d'),
                      ('90', '90d'),
                      ('365', '1y'),
                      ('all', 'All'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(d.$2),
                          visualDensity: VisualDensity.compact,
                          selected: dateRange == d.$1,
                          selectedColor: SwadeshiFinColors.navy,
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: dateRange == d.$1 ? Colors.white : context.textColor,
                          ),
                          onSelected: (_) => onDateRangeChanged(d.$1),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              initialValue: sortBy,
              onSelected: onSortChanged,
              tooltip: 'Sort expenses',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: context.cardColor,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.borderColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.arrowUpDown, size: 13),
                    const SizedBox(width: 4),
                    Text(
                      sortBy == 'highest'
                          ? 'High'
                          : (sortBy == 'lowest' ? 'Low' : 'New'),
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'newest', child: Text('Newest first')),
                PopupMenuItem(value: 'highest', child: Text('Highest amount')),
                PopupMenuItem(value: 'lowest', child: Text('Lowest amount')),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Category Filter Chips
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: filterCats.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              if (idx == 0) {
                final sel = selectedCategory == 'all';
                return ChoiceChip(
                  label: const Text('All'),
                  visualDensity: VisualDensity.compact,
                  selected: sel,
                  selectedColor: SwadeshiFinColors.orangeDeep,
                  labelStyle: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: sel ? Colors.white : context.textColor,
                  ),
                  onSelected: (_) => onCategoryChanged('all'),
                );
              }
              final cat = filterCats[idx - 1];
              final sel = selectedCategory == cat.slug;
              return ChoiceChip(
                label: Text(cat.label),
                visualDensity: VisualDensity.compact,
                selected: sel,
                selectedColor: cat.color,
                labelStyle: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: sel ? Colors.white : context.textColor,
                ),
                onSelected: (_) => onCategoryChanged(cat.slug),
              );
            },
          ),
        ),

        // Recurring Expenses Reminder (1-tap Log Now pre-fills exact template!)
        if (dueRecurring.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: SwadeshiFinColors.amber.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: SwadeshiFinColors.amber.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.repeat, size: 15, color: SwadeshiFinColors.amber),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Recurring Expenses Reminder',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: SwadeshiFinColors.orangeDeep,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${dueRecurring.length} due',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: dueRecurring.take(6).map((re) {
                    final cat = resolveExpenseCategory(
                      re['category'],
                      customCategories: customCategories,
                    );
                    final vendor = (re['vendor_name'] ?? '').toString().trim();
                    final freq = (re['recurring_frequency'] ?? 'monthly').toString();
                    return InkWell(
                      onTap: () => onLogRecurring(re),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: context.cardColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: SwadeshiFinColors.amber.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          '${cat.label}${vendor.isNotEmpty ? ' • $vendor' : ''} — ${fmtInr(asExpenseDouble(re['amount']))} ($freq) · Log',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: context.textColor,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),

        if (expenses.isEmpty)
          _ExpenseCardBox(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                children: [
                  Icon(LucideIcons.receipt, size: 36, color: context.mutedTextColor),
                  const SizedBox(height: 8),
                  Text(
                    'No expenses found',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap "Add Expense" or adjust your filters.',
                    style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
                  ),
                ],
              ),
            ),
          )
        else
          for (final e in expenses) ...[
            _buildExpenseCard(context, e),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _buildExpenseCard(BuildContext context, Map<String, dynamic> e) {
    final cat = resolveExpenseCategory(e['category'], customCategories: customCategories);
    final vendor = (e['vendor_name'] ?? '').toString().trim();
    final sub = (e['subcategory'] ?? '').toString().trim();
    final desc = (e['description'] ?? '').toString().trim();
    final isRecurring = e['is_recurring'] == true;
    final hasReceipt = (e['receipt_url'] ?? '').toString().trim().isNotEmpty;
    final isOffline = e['_offlinePending'] == true;
    final status = (e['status'] ?? 'paid').toString().toLowerCase();
    final methodLabel = paymentMethodLabel(e['payment_method']);

    return _ExpenseCardBox(
      padding: const EdgeInsets.all(12),
      child: InkWell(
        onTap: () => onEdit(e),
        borderRadius: BorderRadius.circular(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: cat.color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(cat.icon, size: 18, color: cat.color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: cat.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          cat.label,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: cat.color,
                          ),
                        ),
                      ),
                      if (isRecurring)
                        _tagPill('Recurring', SwadeshiFinColors.navy),
                      if (hasReceipt)
                        _tagPill('Receipt', SwadeshiFinColors.emerald),
                      if (status == 'pending' || status == 'overdue')
                        _tagPill(
                          status == 'overdue' ? 'Overdue' : 'Pending',
                          status == 'overdue'
                              ? SwadeshiFinColors.rose
                              : SwadeshiFinColors.amber,
                        ),
                      if (isOffline)
                        _tagPill('Offline', SwadeshiFinColors.orangeDeep),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    vendor.isNotEmpty
                        ? vendor
                        : (sub.isNotEmpty ? sub : cat.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  Text(
                    '${fmtExpenseDate(e['expense_date'])} · $methodLabel${sub.isNotEmpty && vendor.isNotEmpty ? ' · $sub' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      color: context.mutedTextColor,
                    ),
                  ),
                  if (desc.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      desc,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  fmtInr(asExpenseDouble(e['amount'])),
                  style: GoogleFonts.poppins(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: SwadeshiFinColors.rose,
                  ),
                ),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  onSelected: (v) {
                    if (v == 'edit') onEdit(e);
                    if (v == 'dup') onDuplicate(e);
                    if (v == 'del') onDelete(e);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'dup', child: Text('Duplicate')),
                    PopupMenuItem(
                      value: 'del',
                      child: Text(
                        'Delete',
                        style: TextStyle(color: SwadeshiFinColors.rose),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tagPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// TAB 3: Analytics — 6-month bars, category comparison, payment split & insights.
class ExpenseAnalyticsTab extends StatelessWidget {
  final ExpenseAnalyticsData analytics;
  final int activeCategoryCount;

  const ExpenseAnalyticsTab({
    super.key,
    required this.analytics,
    required this.activeCategoryCount,
  });

  @override
  Widget build(BuildContext context) {
    final hasAnyMonth = analytics.sixMonthTrend.any((m) => m.amount > 0);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 92),
      children: [
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.navy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Monthly Expense Trend',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  if (analytics.hasPrevMonth)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: (analytics.momChangePct > 0
                                ? SwadeshiFinColors.rose
                                : SwadeshiFinColors.emerald)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${analytics.momChangePct > 0 ? '+' : ''}${analytics.momChangePct.toStringAsFixed(1)}% MoM',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: analytics.momChangePct > 0
                              ? SwadeshiFinColors.rose
                              : SwadeshiFinColors.emerald,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (!hasAnyMonth)
                _emptyChartPlaceholder(
                  context,
                  LucideIcons.barChart3,
                  'Add expenses to see 6-month trends here',
                )
              else
                SizedBox(
                  height: 190,
                  child: BarChart(
                    BarChartData(
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: context.borderColor,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 44,
                            getTitlesWidget: (v, _) => Text(
                              fmtShortInr(v),
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (v, _) {
                              final i = v.toInt();
                              if (i < 0 || i >= analytics.sixMonthTrend.length) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  analytics.sixMonthTrend[i].label,
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: [
                        for (int i = 0; i < analytics.sixMonthTrend.length; i++)
                          BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                toY: analytics.sixMonthTrend[i].amount,
                                width: 20,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                gradient: i == analytics.sixMonthTrend.length - 1
                                    ? SwadeshiFinColors.orangeGradient
                                    : SwadeshiFinColors.navyGradient,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Category Comparison (This Month vs Last Month)
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.blue,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Category Comparison',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              Text(
                'This month (orange) vs last month (navy)',
                style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
              ),
              const SizedBox(height: 10),
              if (analytics.categoryComparison.isEmpty)
                _emptyChartPlaceholder(
                  context,
                  LucideIcons.trendingUp,
                  'No category data to compare',
                )
              else
                Column(
                  children: analytics.categoryComparison.take(6).map((c) {
                    final maxVal = (c.currentMonth > c.prevMonth ? c.currentMonth : c.prevMonth)
                        .clamp(1.0, double.infinity);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  c.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: context.textColor,
                                  ),
                                ),
                              ),
                              Text(
                                '${fmtShortInr(c.currentMonth)} vs ${fmtShortInr(c.prevMonth)}',
                                style: GoogleFonts.inter(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.mutedTextColor,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (c.currentMonth / maxVal).clamp(0.0, 1.0),
                              minHeight: 6,
                              backgroundColor: context.borderColor,
                              color: SwadeshiFinColors.orangeDeep,
                            ),
                          ),
                          const SizedBox(height: 3),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (c.prevMonth / maxVal).clamp(0.0, 1.0),
                              minHeight: 5,
                              backgroundColor: context.borderColor,
                              color: SwadeshiFinColors.navy,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // NEW: Payment Method Split (cash drawer reconciliation!)
        if (analytics.paymentMethodSplit.isNotEmpty) ...[
          _ExpenseCardBox(
            topAccent: SwadeshiFinColors.emerald,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Payment Method Split',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                Text(
                  'Cash, UPI & Bank outflow this month',
                  style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
                ),
                const SizedBox(height: 10),
                for (final row in analytics.paymentMethodSplit)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              row.label,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.textColor,
                              ),
                            ),
                            Text(
                              '${fmtInr(row.amount)} · ${row.percentage.round()}%',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: row.color,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (row.percentage / 100.0).clamp(0.0, 1.0),
                            minHeight: 6,
                            backgroundColor: context.borderColor,
                            color: row.color,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Expense Insights
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.orangeDeep,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Expense Insights',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 10),
              _insightRow(
                context,
                LucideIcons.trendingUp,
                SwadeshiFinColors.navy,
                'Highest Spending Day',
                analytics.highestDayDate != null
                    ? '${DateFormat('dd MMM').format(analytics.highestDayDate!)} — ${fmtInr(analytics.highestDayAmount)}'
                    : 'No expenses recorded yet',
              ),
              const SizedBox(height: 8),
              _insightRow(
                context,
                LucideIcons.layers,
                SwadeshiFinColors.blue,
                'Total Active Categories',
                '$activeCategoryCount active expense categories',
              ),
              const SizedBox(height: 8),
              _insightRow(
                context,
                LucideIcons.users,
                SwadeshiFinColors.orangeDeep,
                'Staff Expenses',
                '${fmtInr(analytics.staffThisPeriod)} this month',
              ),
              const SizedBox(height: 8),
              _insightRow(
                context,
                analytics.momChangePct > 0
                    ? LucideIcons.arrowUpRight
                    : LucideIcons.arrowDownRight,
                analytics.momChangePct > 0
                    ? SwadeshiFinColors.rose
                    : SwadeshiFinColors.emerald,
                'Month-over-Month',
                analytics.hasPrevMonth
                    ? '${analytics.momChangePct > 0 ? '+' : ''}${analytics.momChangePct.toStringAsFixed(1)}% vs last month'
                    : 'No previous month data for comparison',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _insightRow(
    BuildContext context,
    IconData icon,
    Color color,
    String title,
    String subtitle,
  ) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 15, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                Text(
                  subtitle,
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
    );
  }
}

/// TAB 4: Wastage Analytics — crisp high-contrast Swadeshi KPIs (no invisible text!).
class ExpenseWastageTab extends StatelessWidget {
  final WastageSummary wastage;
  final int monthOffset;
  final ValueChanged<int> onMonthOffsetChanged;

  const ExpenseWastageTab({
    super.key,
    required this.wastage,
    required this.monthOffset,
    required this.onMonthOffsetChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 92),
      children: [
        // Month Selector Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(4, (i) {
              final label = i == 0
                  ? 'Current Month'
                  : (i == 1 ? 'Last Month' : '$i Months Ago');
              final sel = monthOffset == i;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(label),
                  selected: sel,
                  selectedColor: SwadeshiFinColors.navy,
                  labelStyle: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: sel ? Colors.white : context.textColor,
                  ),
                  onSelected: (_) => onMonthOffsetChanged(i),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 10),

        // 4 High-Contrast Colored KPI Cards (fixes web invisible 3rd card label!)
        Row(
          children: [
            Expanded(
              child: _wastageKpi(
                label: 'Total Wastage',
                value: fmtInr(wastage.totalCost),
                sub: wastage.monthLabel,
                colors: const [Color(0xFFDC2626), Color(0xFFB91C1C)],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _wastageKpi(
                label: 'Waste Entries',
                value: '${wastage.totalEntries}',
                sub: 'Total transactions',
                colors: const [Color(0xFFF97316), Color(0xFFEA580C)],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _wastageKpi(
                label: 'Items Affected',
                value: '${wastage.items.length}',
                sub: 'Unique items wasted',
                colors: const [Color(0xFF0F2547), Color(0xFF1E3A8A)],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _wastageKpi(
                label: 'Top Wasted',
                value: wastage.topWastedName,
                sub: wastage.topWastedCost > 0
                    ? fmtInr(wastage.topWastedCost)
                    : 'No losses',
                colors: const [Color(0xFF059669), Color(0xFF047857)],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Daily Wastage Trend
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.rose,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Daily Wastage Trend',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 10),
              if (wastage.dailyTrend.isEmpty)
                _emptyChartPlaceholder(
                  context,
                  LucideIcons.packageX,
                  'No wastage data for ${wastage.monthLabel}',
                )
              else
                SizedBox(
                  height: 165,
                  child: BarChart(
                    BarChartData(
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: context.borderColor,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 40,
                            getTitlesWidget: (v, _) => Text(
                              fmtShortInr(v),
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (v, _) {
                              final i = v.toInt();
                              if (i < 0 || i >= wastage.dailyTrend.length) {
                                return const SizedBox.shrink();
                              }
                              return Text(
                                DateFormat('d/M').format(wastage.dailyTrend[i].date),
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  color: context.mutedTextColor,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: [
                        for (int i = 0; i < wastage.dailyTrend.length; i++)
                          BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                toY: wastage.dailyTrend[i].cost,
                                width: 16,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                                gradient: const LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [Color(0xFFEA580C), Color(0xFFDC2626)],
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
        ),
        const SizedBox(height: 12),

        // Wastage by Category
        _ExpenseCardBox(
          topAccent: SwadeshiFinColors.orangeDeep,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Wastage by Category',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 10),
              if (wastage.categories.isEmpty)
                _emptyChartPlaceholder(
                  context,
                  LucideIcons.pieChart,
                  'No wastage categories for this period',
                )
              else
                Row(
                  children: [
                    SizedBox(
                      width: 100,
                      height: 100,
                      child: PieChart(
                        PieChartData(
                          centerSpaceRadius: 26,
                          sectionsSpace: 2,
                          sections: wastage.categories
                              .map(
                                (c) => PieChartSectionData(
                                  value: c.cost,
                                  color: c.color,
                                  radius: 20,
                                  showTitle: false,
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        children: wastage.categories
                            .map(
                              (c) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: c.color,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        c.category,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: context.textColor,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      fmtInr(c.cost),
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: context.textColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),

        // Item Breakdown Table
        if (wastage.items.isNotEmpty) ...[
          const SizedBox(height: 12),
          _ExpenseCardBox(
            topAccent: SwadeshiFinColors.navy,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Wastage by Item',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 8),
                for (final item in wastage.items) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.textColor,
                                ),
                              ),
                              Text(
                                '${item.category} · ${item.count} entries · ${item.qty.toStringAsFixed(2)} ${item.unit}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 10.5,
                                  color: context.mutedTextColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          fmtInr(item.cost, exact: true),
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: SwadeshiFinColors.rose,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                ],
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total Wastage',
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: SwadeshiFinColors.rose,
                      ),
                    ),
                    Text(
                      fmtInr(wastage.totalCost, exact: true),
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: SwadeshiFinColors.rose,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _wastageKpi({
    required String label,
    required String value,
    required String sub,
    required List<Color> colors,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.88),
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: GoogleFonts.poppins(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              color: Colors.white.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _emptyChartPlaceholder(
  BuildContext context,
  IconData icon,
  String message,
) {
  return SizedBox(
    height: 120,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28, color: context.mutedTextColor.withValues(alpha: 0.6)),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 11.5, color: context.mutedTextColor),
          ),
        ],
      ),
    ),
  );
}
