import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

enum QsrTableCardStatus { available, occupied, late, ready, unknown }

/// 2-column QSR table card with dynamic elapsed timer, safe non-overlapping
/// pending/amount pills, bottom-row Shift chip, and frosted loading state.
class QsrTableCard extends StatelessWidget {
  final String name;
  final int capacity;
  final QsrTableCardStatus status;
  final int pendingCount;
  final double pendingAmount;
  final int? elapsedMinutes;
  final bool isSelected;
  final bool isLoading;
  final VoidCallback? onTap;
  final VoidCallback? onShift;
  final NumberFormat? currencyFormatter;

  const QsrTableCard({
    super.key,
    required this.name,
    this.capacity = 4,
    this.status = QsrTableCardStatus.available,
    this.pendingCount = 0,
    this.pendingAmount = 0,
    this.elapsedMinutes,
    this.isSelected = false,
    this.isLoading = false,
    this.onTap,
    this.onShift,
    this.currencyFormatter,
  });

  static QsrTableCardStatus resolveStatus({
    required String rawStatus,
    int? elapsedMinutes,
    int pendingCount = 0,
    bool hasReadyOrder = false,
  }) {
    final normalized = rawStatus.trim().toLowerCase();
    if (normalized == 'unknown') return QsrTableCardStatus.unknown;
    if (hasReadyOrder || normalized == 'ready' || normalized == 'delivered') {
      return QsrTableCardStatus.ready;
    }
    final isBusy = normalized == 'occupied' ||
        normalized == 'busy' ||
        normalized == 'billed' ||
        pendingCount > 0;
    if (!isBusy) return QsrTableCardStatus.available;
    if (elapsedMinutes != null && elapsedMinutes >= 30) {
      return QsrTableCardStatus.late;
    }
    return QsrTableCardStatus.occupied;
  }

  static String? formatElapsed(int? minutes) {
    if (minutes == null || minutes < 0) return null;
    if (minutes == 0) return 'Just now';
    if (minutes < 60) return '${minutes}m';
    if (minutes < 1440) {
      final h = minutes ~/ 60;
      final m = minutes % 60;
      return m == 0 ? '${h}h' : '${h}h ${m}m';
    }
    final d = minutes ~/ 1440;
    final h = (minutes % 1440) ~/ 60;
    return h == 0 ? '${d}d' : '${d}d ${h}h';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final formatter = currencyFormatter ??
        NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        );

    final isLate = status == QsrTableCardStatus.late ||
        (status == QsrTableCardStatus.occupied &&
            elapsedMinutes != null &&
            elapsedMinutes! >= 30);
    final effectiveStatus = isLate ? QsrTableCardStatus.late : status;
    final palette = _TablePalette.forStatus(
      effectiveStatus,
      isSelected: isSelected,
      isDark: isDark,
    );
    final elapsedText = effectiveStatus == QsrTableCardStatus.available
        ? null
        : formatElapsed(elapsedMinutes);
    final showPendingPill =
        pendingCount > 0 && effectiveStatus != QsrTableCardStatus.available;
    final showAmountPill =
        pendingAmount > 0 && effectiveStatus != QsrTableCardStatus.available;
    final showShift = onShift != null &&
        (effectiveStatus == QsrTableCardStatus.occupied ||
            effectiveStatus == QsrTableCardStatus.late ||
            effectiveStatus == QsrTableCardStatus.ready);

    return Semantics(
      button: onTap != null && !isLoading,
      enabled: !isLoading,
      liveRegion: isLoading,
      label: isLoading
          ? 'Loading $name'
          : '$name, $capacity guests, ${palette.statusLabel}${elapsedText != null ? ', $elapsedText' : ''}${showPendingPill ? ', $pendingCount pending' : ''}',
      child: Padding(
        padding: const EdgeInsets.only(top: 9, left: 3, right: 3),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: isLoading ? null : onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  constraints: const BoxConstraints(minHeight: 96),
                  padding: const EdgeInsets.fromLTRB(10, 14, 10, 9),
                  decoration: BoxDecoration(
                    gradient: palette.background,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: palette.border,
                      width: isSelected ? 2.2 : 1.6,
                    ),
                    boxShadow: [
                      if (isSelected)
                        BoxShadow(
                          color:
                              const Color(0xFF3B82F6).withValues(alpha: 0.25),
                          blurRadius: 10,
                          spreadRadius: 1,
                        )
                      else
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: isDark ? 0.22 : 0.05),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: palette.titleColor,
                                height: 1.15,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: palette.chipBg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.users,
                                  size: 10,
                                  color: palette.chipFg,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '$capacity',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: palette.chipFg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (elapsedText != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.clock,
                                size: 11,
                                color: palette.metaColor,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  elapsedText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: palette.metaColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: palette.statusBadgeBg,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                palette.statusLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.4,
                                  color: palette.statusBadgeFg,
                                  height: 1.05,
                                ),
                              ),
                            ),
                          ),
                          if (showShift) ...[
                            const Spacer(),
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(7),
                                onTap: isLoading ? null : onShift,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF1E293B)
                                            .withValues(alpha: 0.92)
                                        : Colors.white.withValues(alpha: 0.92),
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF6366F1)
                                          : const Color(0xFFC7D2FE),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.arrowLeftRight,
                                        size: 10,
                                        color: isDark
                                            ? const Color(0xFFA5B4FC)
                                            : const Color(0xFF4338CA),
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        'Shift',
                                        style: GoogleFonts.poppins(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? const Color(0xFFA5B4FC)
                                              : const Color(0xFF4338CA),
                                          height: 1.05,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (showPendingPill)
              Positioned(
                top: -8,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.pendingPillBg,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: palette.pendingPillBg.withValues(alpha: 0.35),
                        blurRadius: 4,
                        offset: const Offset(0, 1.5),
                      ),
                    ],
                  ),
                  child: Text(
                    '$pendingCount Pending',
                    maxLines: 1,
                    softWrap: false,
                    style: GoogleFonts.inter(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
            if (showAmountPill)
              Positioned(
                top: -8,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.amountPillBg,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: palette.amountPillBg.withValues(alpha: 0.35),
                        blurRadius: 4,
                        offset: const Offset(0, 1.5),
                      ),
                    ],
                  ),
                  child: Text(
                    formatter.format(pendingAmount),
                    maxLines: 1,
                    softWrap: false,
                    style: GoogleFonts.inter(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
            if (isLoading)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 1.5, sigmaY: 1.5),
                    child: Container(
                      color: isDark
                          ? const Color(0xFF0F172A).withValues(alpha: 0.72)
                          : Colors.white.withValues(alpha: 0.78),
                      alignment: Alignment.center,
                      child: const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Color(0xFF2563EB),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TablePalette {
  final LinearGradient background;
  final Color border;
  final Color titleColor;
  final Color metaColor;
  final Color chipBg;
  final Color chipFg;
  final Color statusBadgeBg;
  final Color statusBadgeFg;
  final String statusLabel;
  final Color pendingPillBg;
  final Color amountPillBg;

  const _TablePalette({
    required this.background,
    required this.border,
    required this.titleColor,
    required this.metaColor,
    required this.chipBg,
    required this.chipFg,
    required this.statusBadgeBg,
    required this.statusBadgeFg,
    required this.statusLabel,
    required this.pendingPillBg,
    required this.amountPillBg,
  });

  factory _TablePalette.forStatus(
    QsrTableCardStatus status, {
    required bool isSelected,
    required bool isDark,
  }) {
    final overrideBorder = isSelected ? const Color(0xFF3B82F6) : null;
    switch (status) {
      case QsrTableCardStatus.available:
        return _TablePalette(
          background: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF064E3B), const Color(0xFF065F46)]
                : [const Color(0xFFECFDF5), const Color(0xFFD1FAE5)],
          ),
          border: overrideBorder ?? const Color(0xFF34D399),
          titleColor: isDark ? const Color(0xFFA7F3D0) : const Color(0xFF065F46),
          metaColor: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
          chipBg: isDark
              ? Colors.white.withValues(alpha: 0.14)
              : const Color(0xFFA7F3D0).withValues(alpha: 0.65),
          chipFg: isDark ? const Color(0xFFD1FAE5) : const Color(0xFF065F46),
          statusBadgeBg: isDark
              ? const Color(0xFF10B981).withValues(alpha: 0.28)
              : const Color(0xFF10B981).withValues(alpha: 0.16),
          statusBadgeFg:
              isDark ? const Color(0xFFD1FAE5) : const Color(0xFF047857),
          statusLabel: 'AVAILABLE',
          pendingPillBg: const Color(0xFF10B981),
          amountPillBg: const Color(0xFF059669),
        );
      case QsrTableCardStatus.occupied:
        return _TablePalette(
          background: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF451A03), const Color(0xFF7C2D12)]
                : [const Color(0xFFFFF7ED), const Color(0xFFFFEDD5)],
          ),
          border: overrideBorder ?? const Color(0xFFF59E0B),
          titleColor: isDark ? const Color(0xFFFDE68A) : const Color(0xFF9A3412),
          metaColor: isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C),
          chipBg: isDark
              ? Colors.white.withValues(alpha: 0.14)
              : const Color(0xFFFED7AA).withValues(alpha: 0.7),
          chipFg: isDark ? const Color(0xFFFEF3C7) : const Color(0xFF9A3412),
          statusBadgeBg: isDark
              ? const Color(0xFFF59E0B).withValues(alpha: 0.28)
              : const Color(0xFFF59E0B).withValues(alpha: 0.18),
          statusBadgeFg:
              isDark ? const Color(0xFFFEF3C7) : const Color(0xFFB45309),
          statusLabel: 'OCCUPIED',
          pendingPillBg: const Color(0xFFF59E0B),
          amountPillBg: const Color(0xFFEA580C),
        );
      case QsrTableCardStatus.late:
        return _TablePalette(
          background: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF450A0A), const Color(0xFF7F1D1D)]
                : [const Color(0xFFFEE2E2), const Color(0xFFFECACA)],
          ),
          border: overrideBorder ?? const Color(0xFFEF4444),
          titleColor: isDark ? const Color(0xFFFECACA) : const Color(0xFF991B1B),
          metaColor: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
          chipBg: isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.65),
          chipFg: isDark ? const Color(0xFFFEE2E2) : const Color(0xFF991B1B),
          statusBadgeBg: const Color(0xFFEF4444),
          statusBadgeFg: Colors.white,
          statusLabel: 'LATE',
          pendingPillBg: const Color(0xFFDC2626),
          amountPillBg: const Color(0xFFB91C1C),
        );
      case QsrTableCardStatus.ready:
        return _TablePalette(
          background: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF312E81), const Color(0xFF4C1D95)]
                : [const Color(0xFFF3E8FF), const Color(0xFFE0E7FF)],
          ),
          border: overrideBorder ?? const Color(0xFFA855F7),
          titleColor: isDark ? const Color(0xFFDDD6FE) : const Color(0xFF5B21B6),
          metaColor: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
          chipBg: isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.7),
          chipFg: isDark ? const Color(0xFFEDE9FE) : const Color(0xFF5B21B6),
          statusBadgeBg: isDark
              ? const Color(0xFF8B5CF6).withValues(alpha: 0.34)
              : const Color(0xFF8B5CF6).withValues(alpha: 0.16),
          statusBadgeFg:
              isDark ? const Color(0xFFEDE9FE) : const Color(0xFF6D28D9),
          statusLabel: 'READY',
          pendingPillBg: const Color(0xFF7C3AED),
          amountPillBg: const Color(0xFF6D28D9),
        );
      case QsrTableCardStatus.unknown:
        return _TablePalette(
          background: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF1E293B), const Color(0xFF334155)]
                : [const Color(0xFFF1F5F9), const Color(0xFFE2E8F0)],
          ),
          border: overrideBorder ?? const Color(0xFF94A3B8),
          titleColor: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
          metaColor: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
          chipBg: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.75),
          chipFg: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
          statusBadgeBg: isDark
              ? const Color(0xFF64748B).withValues(alpha: 0.3)
              : const Color(0xFF64748B).withValues(alpha: 0.16),
          statusBadgeFg:
              isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
          statusLabel: 'CHECK',
          pendingPillBg: const Color(0xFF64748B),
          amountPillBg: const Color(0xFF475569),
        );
    }
  }
}
