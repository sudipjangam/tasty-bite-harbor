import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/offline/order_payload_helper.dart';
import '../../../../core/theme/app_theme.dart';

/// Top banner for live QR order approvals, matching the web `QROrderApprovalQueue`.
///
/// Features:
/// - Chime On / Chime Off toggle persisted under `qr_approval_chime_enabled`
/// - Synthesized D5 -> A5 triangle chime (no audio asset required) with safe fallback
/// - 1-second wait-timer ticks (`<2m` normal, `2-4m` amber, `>=5m` pulsing red)
/// - Collapsible queue cards with Reject (preset reasons dialog), Accept -> Kitchen,
///   and Mark Served actions.
class QrApprovalQueueBanner extends StatefulWidget {
  const QrApprovalQueueBanner({
    super.key,
    required this.orders,
    required this.onAccept,
    required this.onReject,
    required this.onMarkServed,
    this.currencySymbol = '₹',
    this.busyOrderIds = const <String>{},
    this.initiallyExpanded = true,
  });

  /// Can be either the pre-filtered QR queue or the full orders list.
  final List<Map<String, dynamic>> orders;
  final Future<void> Function(String orderId) onAccept;
  final Future<void> Function(String orderId, String reason) onReject;
  final Future<void> Function(String orderId) onMarkServed;
  final String currencySymbol;
  final Set<String> busyOrderIds;
  final bool initiallyExpanded;

  static const String chimePrefKey = 'qr_approval_chime_enabled';

  static const List<String> rejectReasons = [
    'Item out of stock',
    'Kitchen unable to fulfill right now',
    'Duplicate order',
    'Invalid table / room number',
    'Restaurant closing soon',
    'Other',
  ];

  @override
  State<QrApprovalQueueBanner> createState() => _QrApprovalQueueBannerState();
}

class _QrApprovalQueueBannerState extends State<QrApprovalQueueBanner>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  bool _appResumed = true;
  bool _chimeEnabled = true;
  bool _expanded = true;
  bool _prefsLoaded = false;

  final Set<String> _seenPendingIds = <String>{};
  final Set<String> _localBusyIds = <String>{};
  Timer? _tickTimer;
  DateTime _now = DateTime.now();
  AudioPlayer? _audioPlayer;
  late final AnimationController _pulseController;

  List<Map<String, dynamic>> get _queueOrders {
    final list = widget.orders.where((o) {
      final status = (o['status'] ?? '').toString().toLowerCase();
      final isQr = o['is_qr_order'] == true ||
          (o['source'] ?? '').toString().toLowerCase() == 'qr';
      if (status == 'pending_approval') return true;
      if (isQr && status == 'ready') return true;
      return false;
    }).toList();

    list.sort((a, b) {
      final sa = (a['status'] ?? '').toString().toLowerCase();
      final sb = (b['status'] ?? '').toString().toLowerCase();
      if (sa != sb) {
        if (sa == 'pending_approval') return -1;
        if (sb == 'pending_approval') return 1;
      }
      final ca = (a['created_at'] ?? '').toString();
      final cb = (b['created_at'] ?? '').toString();
      return ca.compareTo(cb);
    });
    return list;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _expanded = widget.initiallyExpanded;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);
    _seedInitialPendingIds();
    _loadChimePref();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant QrApprovalQueueBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkForNewPendingOrders();
    _syncTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tickTimer?.cancel();
    _pulseController.dispose();
    _audioPlayer?.dispose();
    super.dispose();
  }

  void _seedInitialPendingIds() {
    for (final o in _queueOrders) {
      final status = (o['status'] ?? '').toString().toLowerCase();
      final id = o['id']?.toString() ?? '';
      if (status == 'pending_approval' && id.isNotEmpty) {
        _seenPendingIds.add(id);
      }
    }
  }

  void _checkForNewPendingOrders() {
    final currentPendingIds = <String>{};
    var hasNew = false;
    for (final o in _queueOrders) {
      final status = (o['status'] ?? '').toString().toLowerCase();
      final id = o['id']?.toString() ?? '';
      if (status != 'pending_approval' || id.isEmpty) continue;
      currentPendingIds.add(id);
      if (!_seenPendingIds.contains(id)) {
        hasNew = true;
      }
    }
    _seenPendingIds
      ..clear()
      ..addAll(currentPendingIds);

    if (hasNew && _chimeEnabled && _prefsLoaded) {
      unawaited(_playChime(preview: false));
      if (!_expanded && mounted) {
        setState(() => _expanded = true);
      }
    }
  }

  void _syncTicker() {
    final nonEmpty = _queueOrders.isNotEmpty;
    if (nonEmpty && _tickTimer == null) {
      _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_appResumed || !TickerMode.of(context)) return;
        setState(() => _now = DateTime.now());
      });
    } else if (!nonEmpty && _tickTimer != null) {
      _tickTimer?.cancel();
      _tickTimer = null;
    }
  }

  Future<void> _loadChimePref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(QrApprovalQueueBanner.chimePrefKey) ?? true;
      if (!mounted) return;
      setState(() {
        _chimeEnabled = enabled;
        _prefsLoaded = true;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _prefsLoaded = true);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
  }

  Future<void> _toggleChime() async {
    final next = !_chimeEnabled;
    setState(() => _chimeEnabled = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(QrApprovalQueueBanner.chimePrefKey, next);
    } catch (_) {}
    if (next) {
      unawaited(_playChime(preview: true));
    }
  }

  Future<void> _playChime({required bool preview}) async {
    try {
      _audioPlayer ??= AudioPlayer();
      final bytes = preview
          ? _buildTriangleChimeWav(const [784.0], noteMs: 140, gapMs: 0)
          : _buildTriangleChimeWav(const [587.33, 880.0], noteMs: 165, gapMs: 45);
      await _audioPlayer!.stop();
      await _audioPlayer!.play(BytesSource(bytes, mimeType: 'audio/wav'));
      if (!preview) {
        unawaited(HapticFeedback.mediumImpact());
      }
    } catch (_) {
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }
  }

  /// Generates a clean mono 16-bit PCM WAV triangle chime in memory.
  static Uint8List _buildTriangleChimeWav(
    List<double> frequencies, {
    int sampleRate = 22050,
    int noteMs = 160,
    int gapMs = 40,
  }) {
    final noteSamples = (sampleRate * noteMs / 1000).round();
    final gapSamples = (sampleRate * gapMs / 1000).round();
    final totalSamples =
        frequencies.length * noteSamples + math.max(0, frequencies.length - 1) * gapSamples;
    final dataSize = totalSamples * 2;
    final byteData = ByteData(44 + dataSize);

    void writeAscii(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        byteData.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    // RIFF header
    writeAscii(0, 'RIFF');
    byteData.setUint32(4, 36 + dataSize, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    byteData.setUint32(16, 16, Endian.little); // PCM chunk size
    byteData.setUint16(20, 1, Endian.little); // PCM format
    byteData.setUint16(22, 1, Endian.little); // mono
    byteData.setUint32(24, sampleRate, Endian.little);
    byteData.setUint32(28, sampleRate * 2, Endian.little);
    byteData.setUint16(32, 2, Endian.little);
    byteData.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    byteData.setUint32(40, dataSize, Endian.little);

    var cursor = 0;
    for (var fi = 0; fi < frequencies.length; fi++) {
      final freq = frequencies[fi];
      for (var i = 0; i < noteSamples; i++) {
        final t = i / sampleRate;
        final phase = (t * freq) % 1.0;
        // Triangle wave in [-1, 1]
        final tri = 4.0 * (phase < 0.5 ? phase : 1.0 - phase) - 1.0;
        // Smooth attack & decay envelope
        final attack = math.min(1.0, i / (sampleRate * 0.012));
        final decay = math.exp(-3.4 * (i / noteSamples));
        final sample = (tri * attack * decay * 0.36 * 32767).round().clamp(-32768, 32767);
        byteData.setInt16(44 + cursor * 2, sample, Endian.little);
        cursor++;
      }
      if (fi < frequencies.length - 1) {
        cursor += gapSamples;
      }
    }
    return byteData.buffer.asUint8List();
  }

  Future<void> _runBusy(String orderId, Future<void> Function() task) async {
    if (_localBusyIds.contains(orderId) || widget.busyOrderIds.contains(orderId)) {
      return;
    }
    setState(() => _localBusyIds.add(orderId));
    try {
      await task();
    } finally {
      if (mounted) {
        setState(() => _localBusyIds.remove(orderId));
      }
    }
  }

  Future<void> _showRejectDialog(Map<String, dynamic> order) async {
    final orderId = order['id']?.toString() ?? '';
    if (orderId.isEmpty) return;

    String selectedReason = QrApprovalQueueBanner.rejectReasons.first;
    final customCtrl = TextEditingController();
    String? errorText;

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isOther = selectedReason == 'Other';
          final shortId = _shortOrderId(order);
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.destructive.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    LucideIcons.xCircle,
                    color: AppColors.destructive,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Reject QR Order #$shortId',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: ctx.textColor,
                    ),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Select a reason shown to the guest:',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: ctx.mutedTextColor,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...QrApprovalQueueBanner.rejectReasons.map((reason) {
                    final active = selectedReason == reason;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        setDialogState(() {
                          selectedReason = reason;
                          errorText = null;
                        });
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        decoration: BoxDecoration(
                          color: active
                              ? AppColors.destructive.withValues(alpha: 0.08)
                              : ctx.surfaceMutedColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: active ? AppColors.destructive : ctx.borderColor,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              active ? LucideIcons.checkCircle2 : LucideIcons.circle,
                              size: 16,
                              color: active ? AppColors.destructive : ctx.mutedTextColor,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                reason,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                  color: ctx.textColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  if (isOther) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: customCtrl,
                      maxLines: 2,
                      autofocus: true,
                      onChanged: (_) {
                        if (errorText != null) {
                          setDialogState(() => errorText = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Custom reason',
                        hintText: 'Explain why this order is rejected',
                        errorText: errorText,
                        isDense: true,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Back'),
              ),
              ElevatedButton(
                onPressed: () {
                  if (isOther) {
                    final custom = customCtrl.text.trim();
                    if (custom.isEmpty) {
                      setDialogState(() => errorText = 'Please enter a reason');
                      return;
                    }
                    Navigator.pop(ctx, custom);
                  } else {
                    Navigator.pop(ctx, selectedReason);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.destructive,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Reject Order'),
              ),
            ],
          );
        },
      ),
    );
    customCtrl.dispose();

    if (result != null && result.isNotEmpty) {
      await _runBusy(orderId, () => widget.onReject(orderId, result));
    }
  }

  static String _shortOrderId(Map<String, dynamic> order) {
    final numVal = order['order_number']?.toString().trim();
    if (numVal != null && numVal.isNotEmpty && numVal != 'null') {
      return numVal;
    }
    final rawId = order['id']?.toString() ?? '';
    return rawId.length > 6 ? rawId.substring(0, 6).toUpperCase() : rawId.toUpperCase();
  }

  Duration _waitDuration(Map<String, dynamic> order) {
    final created = DateTime.tryParse(order['created_at']?.toString() ?? '');
    if (created == null) return Duration.zero;
    final diff = _now.toUtc().difference(created.toUtc());
    return diff.isNegative ? Duration.zero : diff;
  }

  String _formatTimer(Duration d) {
    final mins = d.inMinutes;
    final secs = d.inSeconds % 60;
    if (mins >= 60) {
      final hrs = d.inHours;
      return '${hrs}h ${mins % 60}m';
    }
    return '${mins}m ${secs.toString().padLeft(2, '0')}s';
  }

  @override
  Widget build(BuildContext context) {
    final queue = _queueOrders;
    final pendingCount = queue
        .where((o) => (o['status'] ?? '').toString().toLowerCase() == 'pending_approval')
        .length;
    final readyCount = queue
        .where((o) => (o['status'] ?? '').toString().toLowerCase() == 'ready')
        .length;

    final isDark = context.isDark;
    final subtitleText = queue.isEmpty
        ? 'No pending QR orders'
        : '$pendingCount awaiting approval · $readyCount ready';

    return Container(
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: pendingCount > 0
              ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.5 : 0.45)
              : context.borderColor,
          width: pendingCount > 0 ? 1.2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: pendingCount > 0
                ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.14 : 0.08)
                : Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header row
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: queue.isEmpty
                ? null
                : () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  // Dark navy QR badge icon
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                          ),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0F172A).withValues(alpha: 0.28),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Icon(
                          LucideIcons.qrCode,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      if (pendingCount > 0)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF97316),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: context.cardColor, width: 1.5),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$pendingCount',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  // Title & Live subtitle
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'QR Order Approval Queue',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: pendingCount > 0
                                    ? const Color(0xFFF97316)
                                    : AppColors.available,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Live · $subtitleText',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: pendingCount > 0
                                      ? (isDark
                                          ? const Color(0xFFFBBF24)
                                          : const Color(0xFFB45309))
                                      : context.mutedTextColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Chime On / Off button
                  Material(
                    color: _chimeEnabled
                        ? (isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF1F5F9))
                        : context.surfaceMutedColor,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      onTap: _toggleChime,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _chimeEnabled
                                ? const Color(0xFF334155).withValues(alpha: isDark ? 0.9 : 0.25)
                                : context.borderColor,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _chimeEnabled ? LucideIcons.volume2 : LucideIcons.volumeX,
                              size: 13.5,
                              color: _chimeEnabled
                                  ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                  : context.mutedTextColor,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _chimeEnabled ? 'Chime On' : 'Chime Off',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: _chimeEnabled
                                    ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                    : context.mutedTextColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (queue.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Icon(
                      _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: 18,
                      color: context.mutedTextColor,
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Collapsible queue list
          if (queue.isNotEmpty && _expanded) ...[
            Divider(height: 1, color: context.borderColor),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: List.generate(queue.length, (i) {
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: i == queue.length - 1 ? 0 : 10,
                    ),
                    child: _buildQueueItemCard(context, queue[i]),
                  );
                }),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQueueItemCard(BuildContext context, Map<String, dynamic> order) {
    final isDark = context.isDark;
    final orderId = order['id']?.toString() ?? '';
    final shortId = _shortOrderId(order);
    final status = (order['status'] ?? '').toString().toLowerCase();
    final isPending = status == 'pending_approval';
    final busy = _localBusyIds.contains(orderId) || widget.busyOrderIds.contains(orderId);
    final wait = _waitDuration(order);
    final mins = wait.inMinutes;

    final isUrgent = isPending && mins >= 5;
    final isWarn = isPending && mins >= 2 && mins < 5;

    final Color timerBg;
    final Color timerFg;
    if (isUrgent) {
      timerBg = AppColors.destructive.withValues(alpha: isDark ? 0.25 : 0.12);
      timerFg = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626);
    } else if (isWarn) {
      timerBg = AppColors.warning.withValues(alpha: isDark ? 0.24 : 0.14);
      timerFg = isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);
    } else {
      timerBg = isPending
          ? AppColors.available.withValues(alpha: isDark ? 0.2 : 0.1)
          : AppColors.reserved.withValues(alpha: isDark ? 0.2 : 0.1);
      timerFg = isPending
          ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857))
          : (isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9));
    }

    final target = _resolveTarget(order);
    final guestName = (order['customer_name'] ?? '').toString().trim();
    final showGuest = guestName.isNotEmpty && guestName.toLowerCase() != target.toLowerCase();
    final items = OrderPayloadHelper.parseOrderItems(order);
    final total = _toDouble(order['total']);
    final notes = (order['delivery_notes'] ?? '').toString().trim();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.surfaceMutedColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isUrgent
              ? AppColors.destructive.withValues(alpha: 0.6)
              : isWarn
                  ? AppColors.warning.withValues(alpha: 0.5)
                  : context.borderColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: ID + Target + Wait timer
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '#$shortId',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  showGuest ? '$target · $guestName' : target,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.textColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // Wait timer badge (pulses red at >= 5m)
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  final opacity = isUrgent ? (0.58 + 0.42 * _pulseController.value) : 1.0;
                  return Opacity(opacity: opacity, child: child);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: timerBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.clock, size: 11, color: timerFg),
                      const SizedBox(width: 4),
                      Text(
                        isPending ? _formatTimer(wait) : 'Ready',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: timerFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Items preview chips
          if (items.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                ...items.take(6).map((item) {
                  final qty = (item['quantity'] as num?)?.toInt() ?? 1;
                  final name = item['name']?.toString() ?? 'Item';
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Text(
                      '$qty× $name',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: context.textColor,
                      ),
                    ),
                  );
                }),
                if (items.length > 6)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '+${items.length - 6} more',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ),
              ],
            ),

          if (notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Note: $notes',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: context.mutedTextColor,
              ),
            ),
          ],

          const SizedBox(height: 10),

          // Footer: Total + Actions (Wrap for 360px safety)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                '${widget.currencySymbol}${total.toStringAsFixed(total % 1 == 0 ? 0 : 2)}',
                style: GoogleFonts.poppins(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (isPending)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _showRejectDialog(order),
                      icon: const Icon(LucideIcons.x, size: 13),
                      label: const Text('Reject'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.destructive,
                        side: const BorderSide(color: AppColors.destructive),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () => _runBusy(orderId, () => widget.onAccept(orderId)),
                      icon: const Icon(LucideIcons.chefHat, size: 13.5),
                      label: const Text('Accept → Kitchen'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.available,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                  ],
                )
              else
                ElevatedButton.icon(
                  onPressed: () => _runBusy(orderId, () => widget.onMarkServed(orderId)),
                  icon: const Icon(LucideIcons.checkCheck, size: 14),
                  label: const Text('Mark Served'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _resolveTarget(Map<String, dynamic> order) {
    final entity = (order['entity_name'] ?? '').toString().trim();
    if (entity.isNotEmpty) return entity;
    final tableName = (order['table_name'] ?? '').toString().trim();
    if (tableName.isNotEmpty) {
      return tableName.toLowerCase().startsWith('table')
          ? tableName
          : 'Table $tableName';
    }
    final tableNum = (order['table_number'] ?? '').toString().trim();
    if (tableNum.isNotEmpty) {
      return tableNum.toLowerCase().startsWith('table')
          ? tableNum
          : 'Table $tableNum';
    }
    final cust = (order['customer_name'] ?? '').toString().trim();
    if (cust.isNotEmpty) return cust;
    return 'QR Guest';
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '0') ?? 0.0;
  }
}
