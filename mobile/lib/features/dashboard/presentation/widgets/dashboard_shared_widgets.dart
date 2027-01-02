import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/dashboard_models.dart';

final DateFormat _dashboardShiftTimeFmt = DateFormat('h:mm a');

final NumberFormat dashboardInrFmt = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

String formatInr(double value) => dashboardInrFmt.format(value.round());

String timeGreeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

/// Shared clean indigo-violet brand hero card (works identically in Light & Dark modes).
class DashboardHeroCard extends StatelessWidget {
  final String greetingLine;
  final String outletLabel;
  final String? selectedOutletId;
  final List<DashboardOutletOption> outlets;
  final ValueChanged<DashboardOutletOption>? onSelectOutlet;
  final String? badgeText;
  final int alertCount;
  final VoidCallback? onTapAlerts;
  final Widget? bottomContent;

  const DashboardHeroCard({
    super.key,
    required this.greetingLine,
    required this.outletLabel,
    this.selectedOutletId,
    this.outlets = const [],
    this.onSelectOutlet,
    this.badgeText,
    this.alertCount = 0,
    this.onTapAlerts,
    this.bottomContent,
  });

  @override
  Widget build(BuildContext context) {
    final canSwitch = outlets.length > 1 && onSelectOutlet != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E3A8A), Color(0xFF3730A3), Color(0xFF5B21B6)],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3730A3).withValues(alpha: context.isDark ? 0.28 : 0.2),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      greetingLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                    const SizedBox(height: 5),
                    if (canSwitch)
                      InkWell(
                        onTap: () => _showOutletPicker(context),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  outletLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                LucideIcons.chevronDown,
                                size: 15,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Text(
                        outletLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
              if (badgeText != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeText!,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
              if (onTapAlerts != null) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: onTapAlerts,
                  borderRadius: BorderRadius.circular(12),
                  child: Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: alertCount > 0
                        ? 'Alerts, $alertCount alerts'
                        : 'Alerts',
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            LucideIcons.bell,
                            size: 17,
                            color: Colors.white,
                          ),
                        ),
                        if (alertCount > 0)
                          Positioned(
                            right: -3,
                            top: -3,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$alertCount',
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (bottomContent != null) ...[
            const SizedBox(height: 14),
            bottomContent!,
          ],
        ],
      ),
    );
  }

  void _showOutletPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.6,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Switch Outlet',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: ctx.textColor,
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: outlets.length,
                    itemBuilder: (_, idx) {
                      final o = outlets[idx];
                      final isSelected = selectedOutletId != null &&
                          selectedOutletId!.isNotEmpty &&
                          o.id == selectedOutletId;
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        leading: Icon(
                          LucideIcons.store,
                          size: 18,
                          color: isSelected
                              ? AppColors.primary
                              : ctx.mutedTextColor,
                        ),
                        title: Text(
                          o.name,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: ctx.textColor,
                          ),
                        ),
                        trailing: isSelected
                            ? const Icon(
                                LucideIcons.checkCircle2,
                                size: 18,
                                color: AppColors.primary,
                              )
                            : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          onSelectOutlet?.call(o);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean card container adapting automatically to Light & Dark theme.
class DashboardCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColorOverride;

  const DashboardCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderColorOverride,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: borderColorOverride ?? context.borderColor,
        ),
        boxShadow: context.isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: child,
    );
  }
}

/// Compact 2-column KPI tile with zero text truncation.
class DashboardMetricCard extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final Color? valueColor;
  final VoidCallback? onTap;

  const DashboardMetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    this.valueColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: DashboardCard(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: context.mutedTextColor,
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: GoogleFonts.poppins(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: valueColor ?? context.textColor,
                  height: 1.15,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: context.mutedTextColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dynamic Attendance bar — slim for Owner/Manager, prominent Clock-In/Out card for Staff.
class DashboardAttendanceBar extends StatelessWidget {
  final DashboardSnapshot data;
  final bool prominent;
  final bool busy;
  final VoidCallback? onToggleClock;

  const DashboardAttendanceBar({
    super.key,
    required this.data,
    required this.prominent,
    required this.busy,
    this.onToggleClock,
  });

  String _formatSince(DateTime? dt) {
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    final h = diff.inHours;
    final m = diff.inMinutes % 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final canAct = data.clockStateKnown &&
        data.myStaffId != null &&
        data.myStaffId!.isNotEmpty &&
        onToggleClock != null;
    final inShift = data.isClockedIn;
    final statusColor = inShift ? AppColors.available : AppColors.warning;

    if (prominent) {
      return DashboardCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TODAY\'S SHIFT',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: context.mutedTextColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        (data.myShiftLabel != null && data.myShiftLabel!.trim().isNotEmpty)
                            ? data.myShiftLabel!.trim()
                            : 'Active Shift',
                        style: GoogleFonts.poppins(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    inShift
                        ? 'In • ${_formatSince(data.myClockInAt)}'
                        : 'Off Shift',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: (!canAct || busy) ? null : onToggleClock,
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      inShift ? LucideIcons.logOut : LucideIcons.logIn,
                      size: 17,
                    ),
              label: Text(
                !data.clockStateKnown
                    ? 'Attendance Unavailable'
                    : (!canAct
                        ? 'Staff Profile Not Linked'
                        : (inShift ? 'Check Out' : 'Clock In Now')),
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    inShift ? AppColors.destructive : AppColors.available,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (!canAct) {
      return const SizedBox.shrink();
    }

    return DashboardCard(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              inShift && data.myClockInAt != null
                  ? 'My Shift: In since ${_dashboardShiftTimeFmt.format(data.myClockInAt!)}'
                  : (inShift ? 'My Shift: Clocked in' : 'My Shift: Clocked out'),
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
          OutlinedButton(
            onPressed: busy ? null : onToggleClock,
            style: OutlinedButton.styleFrom(
              foregroundColor:
                  inShift ? AppColors.destructive : AppColors.available,
              side: BorderSide(
                color: inShift ? AppColors.destructive : AppColors.available,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            child: Text(
              busy ? '...' : (inShift ? 'Check Out' : 'Clock In'),
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Auto-scaled Sales Trend curve with clean axes & Today / Yday / 7D switcher.
class DashboardVelocityCard extends StatelessWidget {
  final DashboardSnapshot data;
  final ValueChanged<DashboardPeriod> onPeriodChanged;

  const DashboardVelocityCard({
    super.key,
    required this.data,
    required this.onPeriodChanged,
  });

  @override
  Widget build(BuildContext context) {
    final spots = data.velocityPoints
        .map((p) => FlSpot(p.x, p.y))
        .toList();
    final minX = spots.isNotEmpty ? spots.first.x : 0.0;
    final maxX = data.period == DashboardPeriod.week
        ? 6.0
        : (spots.length > 1 ? 23.0 : (minX + 14.0));
    final maxY = data.velocityMaxY <= 0 ? 5000.0 : data.velocityMaxY;

    return DashboardCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sales Trend',
                    style: GoogleFonts.poppins(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                  Text(
                    'Live cumulative billing',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: context.surfaceMutedColor,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: context.borderColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _chip(context, DashboardPeriod.today, 'Today'),
                    _chip(context, DashboardPeriod.yday, 'Yday'),
                    _chip(context, DashboardPeriod.week, '7D'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 155,
            child: spots.isEmpty
                ? Center(
                    child: Text(
                      'No sales in this range yet',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: context.mutedTextColor,
                      ),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minX: minX,
                      maxX: maxX,
                      minY: 0,
                      maxY: maxY,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: maxY / 2,
                        getDrawingHorizontalLine: (v) => FlLine(
                          color: context.borderColor,
                          strokeWidth: 1,
                          dashArray: v == 0 ? null : [4, 4],
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 42,
                            interval: maxY / 2,
                            getTitlesWidget: (val, _) {
                              final txt = val >= 1000
                                  ? '${(val / 1000).round()}k'
                                  : val.round().toString();
                              return Text(
                                txt,
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: context.mutedTextColor,
                                ),
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 22,
                            // fl_chart 0.70.2 aligns ticks to 0; interval 1 keeps 14 (2 PM) and 19 (7 PM) visible.
                            interval: data.period == DashboardPeriod.week ? 2 : 1,
                            getTitlesWidget: (val, _) {
                              String label = '';
                              if (data.period == DashboardPeriod.week) {
                                final idx = (val.round() / 2).round();
                                if (idx >= 0 &&
                                    idx < data.velocityXLabels.length &&
                                    val.round() % 2 == 0) {
                                  label = data.velocityXLabels[idx];
                                }
                              } else {
                                if (val.round() == 9) label = '9 AM';
                                if (val.round() == 14) label = '2 PM';
                                if (val.round() == 19) label = '7 PM';
                                if (val.round() == 23) label = '11 PM';
                              }
                              if (label.isEmpty) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Text(
                                  label,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: spots,
                          isCurved: true,
                          preventCurveOverShooting: true,
                          barWidth: 3,
                          color: AppColors.primary,
                          dotData: FlDotData(
                            show: true,
                            checkToShowDot: (spot, _) =>
                                spot.x == spots.last.x,
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                AppColors.primary.withValues(alpha: 0.24),
                                AppColors.primary.withValues(alpha: 0.02),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, DashboardPeriod p, String label) {
    final active = data.period == p;
    return InkWell(
      onTap: () => onPeriodChanged(p),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? context.cardColor : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: active && !context.isDark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 3,
                  ),
                ]
              : const [],
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.primary : context.mutedTextColor,
          ),
        ),
      ),
    );
  }
}

/// Compact warning strip shown ONLY when actionable issues exist.
class DashboardAlertStrip extends StatelessWidget {
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;

  const DashboardAlertStrip({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: DashboardCard(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        borderColorOverride: AppColors.warning.withValues(alpha: 0.45),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                LucideIcons.alertTriangle,
                size: 16,
                color: AppColors.warning,
              ),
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
                    subtitle,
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
            const SizedBox(width: 8),
            Text(
              actionLabel,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
