import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

/// Controller managing top-floating [OwnerToastOverlay] entries safely.
///
/// Automatically replaces any currently displayed toast so owner security
/// notifications never leak overlays or pile up awkwardly.
class OwnerToastController {
  OwnerToastController();

  OverlayEntry? _activeEntry;
  Timer? _autoDismissTimer;
  bool _disposed = false;

  bool get isShowing => _activeEntry != null;

  void show(
    BuildContext context, {
    required String title,
    required String message,
    bool isError = false,
    Duration duration = const Duration(seconds: 6),
    VoidCallback? onTap,
  }) {
    if (_disposed || !context.mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    dismiss();

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _OwnerToastOverlayHost(
        title: title,
        message: message,
        isError: isError,
        duration: duration,
        onTap: onTap,
        onDismiss: () {
          if (_activeEntry == entry) {
            dismiss();
          } else if (entry.mounted) {
            entry.remove();
          }
        },
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);

    _autoDismissTimer = Timer(duration, () {
      if (_activeEntry == entry) {
        dismiss();
      }
    });
  }

  void dismiss() {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    final entry = _activeEntry;
    _activeEntry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  void dispose() {
    _disposed = true;
    dismiss();
  }
}

/// Top-floating owner notification card matching Web Bill Cancel & PIN Approved
/// toast notifications (green-tinted for approved, red-tinted for denied).
class OwnerToastOverlay {
  static final OwnerToastController _sharedController = OwnerToastController();

  /// Displays a floating toast card at the top of the root [Overlay].
  static OwnerToastController show(
    BuildContext context, {
    required String title,
    required String message,
    bool isError = false,
    Duration duration = const Duration(seconds: 6),
    VoidCallback? onTap,
    OwnerToastController? controller,
  }) {
    final target = controller ?? _sharedController;
    target.show(
      context,
      title: title,
      message: message,
      isError: isError,
      duration: duration,
      onTap: onTap,
    );
    return target;
  }

  /// Dismisses the currently visible shared toast, if any.
  static void dismiss() => _sharedController.dismiss();
}

class _OwnerToastOverlayHost extends StatefulWidget {
  final String title;
  final String message;
  final bool isError;
  final Duration duration;
  final VoidCallback? onTap;
  final VoidCallback onDismiss;

  const _OwnerToastOverlayHost({
    required this.title,
    required this.message,
    required this.isError,
    required this.duration,
    required this.onDismiss,
    this.onTap,
  });

  @override
  State<_OwnerToastOverlayHost> createState() => _OwnerToastOverlayHostState();
}

class _OwnerToastOverlayHostState extends State<_OwnerToastOverlayHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<Offset> _slideAnimation;
  late final Animation<double> _fadeAnimation;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 180),
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -0.35),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOut,
    );
    _animController.forward();
  }

  Future<void> _handleDismiss() async {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    try {
      await _animController.reverse();
    } catch (_) {
      // Ignore if unmounted mid-animation.
    }
    if (mounted) {
      widget.onDismiss();
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPadding = MediaQuery.paddingOf(context).top;

    final Color bgColor;
    final Color borderColor;
    final Color iconBgColor;
    final Color accentColor;
    final Color titleColor;
    final Color messageColor;

    if (widget.isError) {
      bgColor = isDark ? const Color(0xFF2B1215) : const Color(0xFFFEF2F2);
      borderColor = isDark ? const Color(0xFF991B1B) : const Color(0xFFFCA5A5);
      iconBgColor = isDark ? const Color(0xFF450A0A) : const Color(0xFFFEE2E2);
      accentColor = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
      titleColor = isDark ? const Color(0xFFFECACA) : const Color(0xFF991B1B);
      messageColor = isDark ? const Color(0xFFFCA5A5) : const Color(0xFF7F1D1D);
    } else {
      bgColor = isDark ? const Color(0xFF06281E) : const Color(0xFFECFDF5);
      borderColor = isDark ? const Color(0xFF047857) : const Color(0xFF6EE7B7);
      iconBgColor = isDark ? const Color(0xFF064E3B) : const Color(0xFFD1FAE5);
      accentColor = isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
      titleColor = isDark ? const Color(0xFFD1FAE5) : const Color(0xFF065F46);
      messageColor = isDark ? const Color(0xFFA7F3D0) : const Color(0xFF047857);
    }

    return Positioned(
      top: topPadding + 12,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SlideTransition(
            position: _slideAnimation,
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: Material(
                color: Colors.transparent,
                child: GestureDetector(
                  onTap: () {
                    if (widget.onTap != null) {
                      widget.onTap!();
                    }
                    _handleDismiss();
                  },
                  onVerticalDragUpdate: (details) {
                    if ((details.primaryDelta ?? 0) < -6) {
                      _handleDismiss();
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor, width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: iconBgColor,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            widget.isError
                                ? LucideIcons.shieldAlert
                                : LucideIcons.checkCircle2,
                            color: accentColor,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: titleColor,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w500,
                                  color: messageColor,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          onPressed: _handleDismiss,
                          icon: Icon(
                            LucideIcons.x,
                            size: 16,
                            color: messageColor.withValues(alpha: 0.8),
                          ),
                          tooltip: 'Dismiss',
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          splashRadius: 16,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
