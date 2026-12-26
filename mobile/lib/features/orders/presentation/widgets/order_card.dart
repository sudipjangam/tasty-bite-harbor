import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../../core/offline/order_payload_helper.dart';
import '../../../../core/theme/app_theme.dart';

/// Dynamic-height order card with 1:1 parity to web Images 2 & 7.
///
/// Designed for zero overflow on 360px phones (no fixed height, wrapped item
/// chips & action controls).
class OrderCard extends StatelessWidget {
  const OrderCard({
    super.key,
    required this.order,
    this.currencySymbol = '₹',
    this.onTap,
    this.onEdit,
    this.onPrint,
    this.onComplete,
    this.onRevert,
    this.onRemind,
    this.onApprove,
    this.onReject,
    this.onCancelOrDelete,
    this.onPriorityChanged,
    this.canManagePriority = true,
    this.showDelete = true,
  });

  final Map<String, dynamic> order;
  final String currencySymbol;

  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onPrint;
  final VoidCallback? onComplete;
  final VoidCallback? onRevert;
  final VoidCallback? onRemind;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onCancelOrDelete;
  final ValueChanged<String>? onPriorityChanged;
  final bool canManagePriority;
  final bool showDelete;

  static final DateFormat _timeFmt = DateFormat('hh:mm a');

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final status = (order['status'] ?? 'pending').toString().toLowerCase().trim();
    final priority = (order['priority'] ?? 'normal').toString().toLowerCase().trim();
    final orderType = (order['order_type'] ?? '').toString().toLowerCase().trim();
    final paymentMethod =
        (order['payment_method'] ?? '').toString().toLowerCase().trim();
    final paymentStatus =
        (order['payment_status'] ?? '').toString().toLowerCase().trim();
    final isNc = orderType == 'nc' ||
        orderType == 'non-chargeable' ||
        paymentMethod == 'nc' ||
        paymentStatus == 'nc';

    final shortId = _shortId(order);
    final sourceBadge = _resolveSourceBadge(order);
    final statusStyle = _statusStyle(status, isDark);
    final accentColor = _topAccentColor(status);

    final title = _resolveTitle(order);
    final attendant = (order['attendant'] ?? order['server_name'] ?? '')
        .toString()
        .trim();
    final phone = (order['customer_phone'] ??
            order['Customer_MobileNumber'] ??
            '')
        .toString()
        .trim();

    final createdAt = DateTime.tryParse(order['created_at']?.toString() ?? '');
    final relAge = createdAt != null ? _relativeAge(createdAt) : 'just now';
    final clockStr = createdAt != null ? _timeFmt.format(createdAt.toLocal()) : '';

    final total = _toDouble(order['total']);
    final formattedTotal = NumberFormat.currency(
      locale: 'en_IN',
      symbol: currencySymbol,
      decimalDigits: total % 1 == 0 ? 0 : 2,
    ).format(isNc ? 0.0 : total);

    final paymentBadgeLabel = _paymentLabel(paymentMethod, paymentStatus, isNc);
    final items = OrderPayloadHelper.parseOrderItems(order);
    final visibleItems = items.take(8).toList();
    final remainingCount = items.length - visibleItems.length;

    final subtitleParts = <String>[
      if (attendant.isNotEmpty) 'Attendant: $attendant',
      relAge,
      if (clockStr.isNotEmpty) clockStr,
    ];

    final isPendingApproval = status == 'pending_approval';
    final isCompleted = status == 'completed';
    final isCancelled = status == 'cancelled';
    final isCompletable =
        status == 'pending' || status == 'preparing' || status == 'ready';
    final isPayLater = paymentMethod == 'pay_later' && !isCancelled;

    return Container(
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPendingApproval
              ? const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.55 : 0.45)
              : isCancelled
                  ? AppColors.destructive.withValues(alpha: isDark ? 0.4 : 0.25)
                  : context.borderColor,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Colored top accent bar
                Container(
                  height: 4,
                  color: accentColor,
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Row 1: #SHORTID + source/type badge + status pill (+ priority)
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '#$shortId',
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: sourceBadge.bg(isDark),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: sourceBadge.fg(isDark).withValues(alpha: 0.25),
                              ),
                            ),
                            child: Text(
                              sourceBadge.label,
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: sourceBadge.fg(isDark),
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: statusStyle.bg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: statusStyle.dot,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4.5),
                                Text(
                                  statusStyle.label,
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: statusStyle.fg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (priority == 'rush' || priority == 'vip')
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6.5,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: priority == 'vip'
                                    ? const Color(0xFF9333EA)
                                    : const Color(0xFFDC2626),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                priority.toUpperCase(),
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),

                      const SizedBox(height: 9),

                      // Title & subtitle + Total Amount block side-by-side when space allows
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    height: 1.2,
                                    color: context.textColor,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  subtitleParts.join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    color: context.mutedTextColor,
                                  ),
                                ),
                                if (phone.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.phone,
                                        size: 11,
                                        color: context.mutedTextColor,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          phone,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.inter(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color: context.mutedTextColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          // TOTAL AMOUNT block
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'TOTAL AMOUNT',
                                style: GoogleFonts.inter(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: context.mutedTextColor,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                formattedTotal,
                                style: GoogleFonts.poppins(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                  color: isCancelled
                                      ? context.mutedTextColor
                                      : context.textColor,
                                  decoration: isCancelled
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              if (paymentBadgeLabel != null) ...[
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6.5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: paymentBadgeLabel == 'PAY LATER'
                                        ? AppColors.warning
                                            .withValues(alpha: isDark ? 0.25 : 0.14)
                                        : paymentBadgeLabel == 'NC'
                                            ? AppColors.reserved
                                                .withValues(alpha: isDark ? 0.25 : 0.14)
                                            : AppColors.available
                                                .withValues(alpha: isDark ? 0.24 : 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    paymentBadgeLabel,
                                    style: GoogleFonts.inter(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.35,
                                      color: paymentBadgeLabel == 'PAY LATER'
                                          ? (isDark
                                              ? const Color(0xFFFCD34D)
                                              : const Color(0xFFB45309))
                                          : paymentBadgeLabel == 'NC'
                                              ? (isDark
                                                  ? const Color(0xFFC4B5FD)
                                                  : const Color(0xFF6D28D9))
                                              : (isDark
                                                  ? const Color(0xFF6EE7B7)
                                                  : const Color(0xFF047857)),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),

                      // Wrapped compact item chips (max 8 + "+N more")
                      if (visibleItems.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: [
                            ...visibleItems.map((item) {
                              final qty = (item['quantity'] as num?)?.toInt() ?? 1;
                              final name = item['name']?.toString() ?? 'Item';
                              final price = _toDouble(item['price']);
                              final chipText = price > 0
                                  ? '$qty× $name $currencySymbol${price.toStringAsFixed(price % 1 == 0 ? 0 : 2)}'
                                  : '$qty× $name';
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: context.surfaceMutedColor,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(color: context.borderColor),
                                ),
                                child: Text(
                                  chipText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: context.textColor,
                                  ),
                                ),
                              );
                            }),
                            if (remainingCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(
                                    alpha: isDark ? 0.2 : 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  '+$remainingCount more',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? const Color(0xFFA5B4FC)
                                        : AppColors.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 11),
                      Divider(height: 1, color: context.borderColor),
                      const SizedBox(height: 9),

                      // Footer timestamp
                      Row(
                        children: [
                          Icon(
                            LucideIcons.clock,
                            size: 12,
                            color: context.mutedTextColor,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Ordered $relAge',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),

                      // Action row (Wrap for zero overflow on 360px phones)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (onPriorityChanged != null && !isCancelled)
                            _PriorityDropdown(
                              value: priority,
                              enabled: canManagePriority,
                              onChanged: onPriorityChanged!,
                            ),

                          if (isPendingApproval && onReject != null)
                            _ActionChipButton(
                              label: 'Reject',
                              icon: LucideIcons.x,
                              fg: AppColors.destructive,
                              borderColor: AppColors.destructive,
                              onPressed: onReject!,
                            ),

                          if (isPendingApproval && onApprove != null)
                            _ActionChipButton(
                              label: 'Approve',
                              icon: LucideIcons.check,
                              fg: Colors.white,
                              bg: AppColors.available,
                              onPressed: onApprove!,
                            ),

                          if (isCompletable && onComplete != null)
                            _ActionChipButton(
                              label: 'Complete',
                              icon: LucideIcons.checkCircle2,
                              fg: Colors.white,
                              bg: AppColors.available,
                              onPressed: onComplete!,
                            ),

                          if (isPayLater && onRemind != null)
                            _ActionChipButton(
                              label: 'Remind',
                              icon: LucideIcons.messageCircle,
                              fg: isDark
                                  ? const Color(0xFFFCD34D)
                                  : const Color(0xFFB45309),
                              borderColor: AppColors.warning,
                              bg: AppColors.warning
                                  .withValues(alpha: isDark ? 0.16 : 0.08),
                              onPressed: onRemind!,
                            ),

                          if (onEdit != null && !isCancelled)
                            _ActionChipButton(
                              label: 'Edit',
                              icon: LucideIcons.pencil,
                              fg: context.textColor,
                              borderColor: context.borderColor,
                              bg: context.surfaceMutedColor,
                              onPressed: onEdit!,
                            ),

                          // Amber Revert shown ONLY when completed
                          if (isCompleted && onRevert != null)
                            _ActionChipButton(
                              label: 'Revert',
                              icon: LucideIcons.rotateCcw,
                              fg: isDark
                                  ? const Color(0xFFFCD34D)
                                  : const Color(0xFFB45309),
                              borderColor: const Color(0xFFF59E0B),
                              bg: const Color(0xFFF59E0B)
                                  .withValues(alpha: isDark ? 0.18 : 0.1),
                              onPressed: onRevert!,
                            ),

                          if (onPrint != null)
                            _ActionChipButton(
                              label: 'Print Bill',
                              icon: LucideIcons.printer,
                              fg: Colors.white,
                              bg: const Color(0xFF2563EB),
                              onPressed: onPrint!,
                            ),

                          if (showDelete &&
                              onCancelOrDelete != null &&
                              !isCancelled)
                            Material(
                              color: AppColors.destructive
                                  .withValues(alpha: isDark ? 0.18 : 0.08),
                              borderRadius: BorderRadius.circular(8),
                              child: InkWell(
                                onTap: onCancelOrDelete,
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: AppColors.destructive
                                          .withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: const Icon(
                                    LucideIcons.trash2,
                                    size: 14.5,
                                    color: AppColors.destructive,
                                  ),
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
        ),
      ),
    );
  }

  static Color _topAccentColor(String status) {
    switch (status) {
      case 'completed':
        return const Color(0xFF2563EB);
      case 'cancelled':
        return AppColors.destructive;
      case 'pending_approval':
        return const Color(0xFF8B5CF6);
      case 'pending':
      case 'preparing':
      case 'ready':
      case 'held':
      default:
        return const Color(0xFFF59E0B);
    }
  }

  static _StatusStyle _statusStyle(String status, bool isDark) {
    switch (status) {
      case 'completed':
        return _StatusStyle(
          label: 'Completed',
          dot: const Color(0xFF2563EB),
          fg: isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
          bg: const Color(0xFF2563EB).withValues(alpha: isDark ? 0.22 : 0.1),
        );
      case 'cancelled':
        return _StatusStyle(
          label: 'Cancelled',
          dot: AppColors.destructive,
          fg: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
          bg: AppColors.destructive.withValues(alpha: isDark ? 0.22 : 0.1),
        );
      case 'pending_approval':
        return _StatusStyle(
          label: 'QR Pending',
          dot: const Color(0xFF8B5CF6),
          fg: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
          bg: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.24 : 0.12),
        );
      case 'preparing':
        return _StatusStyle(
          label: 'Preparing',
          dot: const Color(0xFFF97316),
          fg: isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C),
          bg: const Color(0xFFF97316).withValues(alpha: isDark ? 0.22 : 0.12),
        );
      case 'ready':
        return _StatusStyle(
          label: 'Ready',
          dot: AppColors.available,
          fg: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
          bg: AppColors.available.withValues(alpha: isDark ? 0.22 : 0.12),
        );
      case 'held':
        return _StatusStyle(
          label: 'Held',
          dot: const Color(0xFF64748B),
          fg: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
          bg: const Color(0xFF64748B).withValues(alpha: isDark ? 0.24 : 0.12),
        );
      case 'pending':
      default:
        return _StatusStyle(
          label: 'Pending',
          dot: const Color(0xFFF59E0B),
          fg: isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
          bg: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.22 : 0.12),
        );
    }
  }

  static _SourceBadge _resolveSourceBadge(Map<String, dynamic> order) {
    final isQr = order['is_qr_order'] == true;
    final src = (order['source'] ?? '').toString().toLowerCase().trim();
    final type = (order['order_type'] ?? '').toString().toLowerCase().trim();

    if (isQr || src == 'qr') {
      return const _SourceBadge('QR', Color(0xFF7C3AED));
    }
    if (src == 'swiggy') {
      return const _SourceBadge('Swiggy', Color(0xFFEA580C));
    }
    if (src == 'zomato') {
      return const _SourceBadge('Zomato', Color(0xFFDC2626));
    }
    if (src == 'magicpin') {
      return const _SourceBadge('Magicpin', Color(0xFFDB2777));
    }
    if (src == 'urbanpiper') {
      return const _SourceBadge('UrbanPiper', Color(0xFF0284C7));
    }
    if (src == 'room_service' || type == 'room_service') {
      return const _SourceBadge('Room Service', Color(0xFF0D9488));
    }
    if (type == 'takeaway' || type == 'take_away' || type == 'take-away') {
      return const _SourceBadge('Takeaway', Color(0xFF4F46E5));
    }
    if (type == 'delivery') {
      return const _SourceBadge('Delivery', Color(0xFF0284C7));
    }
    if (type == 'nc' || type == 'non-chargeable') {
      return const _SourceBadge('NC', Color(0xFF9333EA));
    }
    if (src == 'quickserve') {
      return const _SourceBadge('QuickServe', Color(0xFFF97316));
    }
    if (type == 'dine_in' ||
        type == 'dine-in' ||
        src == 'table' ||
        (order['entity_name'] ?? '').toString().trim().isNotEmpty) {
      return const _SourceBadge('Dine-In', Color(0xFF2563EB));
    }
    if (src == 'manual') {
      return const _SourceBadge('Manual', Color(0xFF475569));
    }
    return const _SourceBadge('POS', Color(0xFF334155));
  }

  static String _shortId(Map<String, dynamic> order) {
    final numVal = order['order_number']?.toString().trim();
    if (numVal != null && numVal.isNotEmpty && numVal != 'null') {
      return numVal;
    }
    final rawId = order['id']?.toString() ?? '';
    return rawId.length > 6
        ? rawId.substring(0, 6).toUpperCase()
        : rawId.toUpperCase();
  }

  static String _resolveTitle(Map<String, dynamic> order) {
    final entity = (order['entity_name'] ?? '').toString().trim();
    final tableName = (order['table_name'] ?? '').toString().trim();
    final tableNum = (order['table_number'] ?? '').toString().trim();
    final cust = (order['customer_name'] ?? order['Customer_Name'] ?? '')
        .toString()
        .trim();

    if (entity.isNotEmpty) return entity;
    if (tableName.isNotEmpty) {
      return tableName.toLowerCase().startsWith('table')
          ? tableName
          : 'Table $tableName';
    }
    if (tableNum.isNotEmpty) {
      return tableNum.toLowerCase().startsWith('table')
          ? tableNum
          : 'Table $tableNum';
    }
    if (cust.isNotEmpty) return cust;
    return 'Walk-in Guest';
  }

  static String? _paymentLabel(String method, String status, bool isNc) {
    if (isNc) return 'NC';
    if (method == 'pay_later') return 'PAY LATER';
    if (method.isEmpty) {
      if (status == 'pending') return 'UNPAID';
      return null;
    }
    switch (method) {
      case 'cash':
        return 'CASH';
      case 'upi':
        return 'UPI';
      case 'card':
        return 'CARD';
      case 'split':
        return 'SPLIT';
      default:
        return method.replaceAll('_', ' ').toUpperCase();
    }
  }

  static String _relativeAge(DateTime created) {
    final diff = DateTime.now().toUtc().difference(created.toUtc());
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return '1d ago';
    return '${diff.inDays}d ago';
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '0') ?? 0.0;
  }
}

class _StatusStyle {
  const _StatusStyle({
    required this.label,
    required this.dot,
    required this.fg,
    required this.bg,
  });

  final String label;
  final Color dot;
  final Color fg;
  final Color bg;
}

class _SourceBadge {
  const _SourceBadge(this.label, this.color);

  final String label;
  final Color color;

  Color fg(bool isDark) => isDark ? Color.lerp(color, Colors.white, 0.4)! : color;
  Color bg(bool isDark) => color.withValues(alpha: isDark ? 0.2 : 0.09);
}

class _PriorityDropdown extends StatelessWidget {
  const _PriorityDropdown({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final safeValue =
        (value == 'rush' || value == 'vip') ? value : 'normal';
    final color = safeValue == 'vip'
        ? const Color(0xFF9333EA)
        : safeValue == 'rush'
            ? const Color(0xFFDC2626)
            : context.mutedTextColor;

    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: context.surfaceMutedColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: safeValue == 'normal'
              ? context.borderColor
              : color.withValues(alpha: 0.45),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: safeValue,
          isDense: true,
          borderRadius: BorderRadius.circular(10),
          dropdownColor: context.cardColor,
          icon: Icon(
            LucideIcons.chevronDown,
            size: 13,
            color: color,
          ),
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: safeValue == 'normal' ? context.textColor : color,
          ),
          items: const [
            DropdownMenuItem(value: 'normal', child: Text('Normal')),
            DropdownMenuItem(value: 'rush', child: Text('Rush')),
            DropdownMenuItem(value: 'vip', child: Text('VIP')),
          ],
          onChanged: enabled
              ? (val) {
                  if (val != null && val != safeValue) onChanged(val);
                }
              : null,
        ),
      ),
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  const _ActionChipButton({
    required this.label,
    required this.icon,
    required this.fg,
    this.bg,
    this.borderColor,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color fg;
  final Color? bg;
  final Color? borderColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg ?? Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: borderColor != null ? Border.all(color: borderColor!) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 4.5),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
