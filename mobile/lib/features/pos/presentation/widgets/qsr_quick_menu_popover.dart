import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

/// Quick actions modal/popover sheet featuring the emerald-teal Today's Revenue
/// banner and shortcuts for Active/Past/Held orders, Printer, Refresh, and Clear Cart.
class QsrQuickMenuPopover extends StatelessWidget {
  final double todaysRevenue;
  final int activeOrdersCount;
  final int pastOrdersCount;
  final int heldOrdersCount;
  final bool isPrinterConnected;
  final int printerPaperSizeMm;
  final bool isRefreshing;
  final NumberFormat? currencyFormatter;
  final VoidCallback? onActiveOrders;
  final VoidCallback? onPastOrders;
  final VoidCallback? onHeldOrders;
  final VoidCallback? onConnectPrinter;
  final VoidCallback? onRefreshTables;
  final VoidCallback? onClearCart;

  const QsrQuickMenuPopover({
    super.key,
    required this.todaysRevenue,
    this.activeOrdersCount = 0,
    this.pastOrdersCount = 0,
    this.heldOrdersCount = 0,
    this.isPrinterConnected = false,
    this.printerPaperSizeMm = 80,
    this.isRefreshing = false,
    this.currencyFormatter,
    this.onActiveOrders,
    this.onPastOrders,
    this.onHeldOrders,
    this.onConnectPrinter,
    this.onRefreshTables,
    this.onClearCart,
  });

  static Future<void> show(
    BuildContext context, {
    required double todaysRevenue,
    int activeOrdersCount = 0,
    int pastOrdersCount = 0,
    int heldOrdersCount = 0,
    bool isPrinterConnected = false,
    int printerPaperSizeMm = 80,
    bool isRefreshing = false,
    NumberFormat? currencyFormatter,
    VoidCallback? onActiveOrders,
    VoidCallback? onPastOrders,
    VoidCallback? onHeldOrders,
    VoidCallback? onConnectPrinter,
    VoidCallback? onRefreshTables,
    VoidCallback? onClearCart,
  }) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final content = QsrQuickMenuPopover(
      todaysRevenue: todaysRevenue,
      activeOrdersCount: activeOrdersCount,
      pastOrdersCount: pastOrdersCount,
      heldOrdersCount: heldOrdersCount,
      isPrinterConnected: isPrinterConnected,
      printerPaperSizeMm: printerPaperSizeMm,
      isRefreshing: isRefreshing,
      currencyFormatter: currencyFormatter,
      onActiveOrders: onActiveOrders != null
          ? () {
              Navigator.of(context).pop();
              onActiveOrders();
            }
          : null,
      onPastOrders: onPastOrders != null
          ? () {
              Navigator.of(context).pop();
              onPastOrders();
            }
          : null,
      onHeldOrders: onHeldOrders != null
          ? () {
              Navigator.of(context).pop();
              onHeldOrders();
            }
          : null,
      onConnectPrinter: onConnectPrinter != null
          ? () {
              Navigator.of(context).pop();
              onConnectPrinter();
            }
          : null,
      onRefreshTables: onRefreshTables != null
          ? () {
              Navigator.of(context).pop();
              onRefreshTables();
            }
          : null,
      onClearCart: onClearCart != null
          ? () {
              Navigator.of(context).pop();
              onClearCart();
            }
          : null,
    );

    if (isWide) {
      return showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: content,
          ),
        ),
      );
    }

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => content,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final cardBg = isDark ? AppColors.cardDark : Colors.white;
    final borderCol = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);
    final formatter = currencyFormatter ??
        NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        );

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: isWide
            ? BorderRadius.circular(22)
            : const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: borderCol),
        boxShadow: const [
          BoxShadow(
            color: Color(0x330F172A),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 18),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF059669), Color(0xFF0D9488)],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isWide)
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "TODAY'S REVENUE",
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.9,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            formatter.format(todaysRevenue),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(
                        LucideIcons.trendingUp,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        LucideIcons.x,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              10,
              10,
              10,
              (isWide ? 12 : MediaQuery.of(context).padding.bottom + 12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _QuickActionTile(
                  icon: LucideIcons.chefHat,
                  iconBg: const Color(0xFFFFF7ED),
                  iconColor: const Color(0xFFEA580C),
                  title: 'Active Orders',
                  subtitle: 'Live kitchen & pending tickets',
                  trailingBadge: activeOrdersCount > 0
                      ? _CountBadge(
                          label: '$activeOrdersCount',
                          bg: const Color(0xFFF97316),
                          fg: Colors.white,
                        )
                      : null,
                  onTap: onActiveOrders,
                ),
                _QuickActionTile(
                  icon: LucideIcons.history,
                  iconBg: const Color(0xFFEEF2FF),
                  iconColor: const Color(0xFF4F46E5),
                  title: 'Past Orders',
                  subtitle: 'Completed, cancelled & reprints',
                  trailingBadge: pastOrdersCount > 0
                      ? _CountBadge(
                          label: '$pastOrdersCount',
                          bg: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                          fg: isDark
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFF334155),
                        )
                      : null,
                  onTap: onPastOrders,
                ),
                _QuickActionTile(
                  icon: LucideIcons.pauseCircle,
                  iconBg: const Color(0xFFFFFBEB),
                  iconColor: const Color(0xFFD97706),
                  title: 'Held Orders',
                  subtitle: 'Parked bills awaiting recall',
                  trailingBadge: heldOrdersCount > 0
                      ? _CountBadge(
                          label: '$heldOrdersCount',
                          bg: const Color(0xFFF59E0B),
                          fg: Colors.white,
                        )
                      : null,
                  onTap: onHeldOrders,
                ),
                _QuickActionTile(
                  icon: LucideIcons.printer,
                  iconBg: isPrinterConnected
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFF1F5F9),
                  iconColor: isPrinterConnected
                      ? const Color(0xFF059669)
                      : const Color(0xFF475569),
                  title: 'Connect Printer',
                  subtitle: isPrinterConnected
                      ? 'Connected • ${printerPaperSizeMm}mm paper'
                      : 'Not connected • ${printerPaperSizeMm}mm',
                  leadingDotColor: isPrinterConnected
                      ? const Color(0xFF10B981)
                      : const Color(0xFF94A3B8),
                  onTap: onConnectPrinter,
                ),
                _QuickActionTile(
                  icon: LucideIcons.refreshCw,
                  iconBg: const Color(0xFFEFF6FF),
                  iconColor: const Color(0xFF2563EB),
                  title: 'Refresh Tables',
                  subtitle: 'Sync floor status & orders',
                  trailingOverride: isRefreshing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                  onTap: onRefreshTables,
                ),
                if (onClearCart != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Divider(height: 1, color: borderCol),
                  ),
                  _QuickActionTile(
                    icon: LucideIcons.trash2,
                    iconBg: const Color(0xFFFEF2F2),
                    iconColor: const Color(0xFFDC2626),
                    title: 'Clear Cart',
                    titleColor: const Color(0xFFDC2626),
                    subtitle: 'Remove all items from current bill',
                    onTap: onClearCart,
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

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final Color? titleColor;
  final String? subtitle;
  final Color? leadingDotColor;
  final Widget? trailingBadge;
  final Widget? trailingOverride;
  final VoidCallback? onTap;

  const _QuickActionTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    this.titleColor,
    this.subtitle,
    this.leadingDotColor,
    this.trailingBadge,
    this.trailingOverride,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final fg = titleColor ?? context.textColor;
    final muted = context.mutedTextColor;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: isDark
                          ? iconColor.withValues(alpha: 0.18)
                          : iconBg,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(icon, size: 18, color: iconColor),
                  ),
                  if (leadingDotColor != null)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: leadingDotColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark ? AppColors.cardDark : Colors.white,
                            width: 1.8,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: fg,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailingBadge != null) ...[
                const SizedBox(width: 8),
                trailingBadge!,
              ],
              const SizedBox(width: 6),
              trailingOverride ??
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: muted.withValues(alpha: 0.7),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _CountBadge({
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
          height: 1.1,
        ),
      ),
    );
  }
}
