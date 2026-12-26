import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/table_management_service.dart';
import '../../models/table_model.dart';

/// Matches web `src/components/QR/QRCodeManagement.tsx` & Image 3.
class QrCodesTabView extends StatefulWidget {
  final List<RestaurantTable> tables;
  final List<TableQrCodeModel> qrCodes;
  final String restaurantId;
  final String? restaurantSlug;
  final String restaurantName;
  final bool isLoading;
  final Future<void> Function(String tableId) onGenerateOne;
  final Future<void> Function() onGenerateAll;

  const QrCodesTabView({
    super.key,
    required this.tables,
    required this.qrCodes,
    required this.restaurantId,
    this.restaurantSlug,
    required this.restaurantName,
    this.isLoading = false,
    required this.onGenerateOne,
    required this.onGenerateAll,
  });

  @override
  State<QrCodesTabView> createState() => _QrCodesTabViewState();
}

class _QrCodesTabViewState extends State<QrCodesTabView> {
  bool _showNfcGuide = false;
  bool _isGeneratingAll = false;
  final Set<String> _busyTableIds = {};
  String? _copiedKey;

  TableQrCodeModel? _qrForTable(String tableId) {
    for (final q in widget.qrCodes) {
      if (q.entityId == tableId) return q;
    }
    return null;
  }

  Future<void> _copy(String url, String key, String label) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    setState(() => _copiedKey = key);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied to clipboard'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _copiedKey == key) {
        setState(() => _copiedKey = null);
      }
    });
  }

  Future<void> _handleGenerateOne(String tableId) async {
    if (_busyTableIds.contains(tableId)) return;
    setState(() => _busyTableIds.add(tableId));
    try {
      await widget.onGenerateOne(tableId);
    } finally {
      if (mounted) setState(() => _busyTableIds.remove(tableId));
    }
  }

  Future<void> _handleGenerateAll() async {
    if (_isGeneratingAll || widget.tables.isEmpty) return;
    setState(() => _isGeneratingAll = true);
    try {
      await widget.onGenerateAll();
    } finally {
      if (mounted) setState(() => _isGeneratingAll = false);
    }
  }

  Widget _buildQrVisual(TableQrCodeModel qr, String qrUrl, {double size = 200}) {
    final stored = (qr.qrCodeUrl ?? '').trim();
    if (stored.startsWith('data:image/') && stored.contains(',')) {
      try {
        final b64 = stored.split(',').last;
        final bytes = base64Decode(b64);
        return Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => QrImageView(
            data: qrUrl,
            version: QrVersions.auto,
            size: size,
            backgroundColor: Colors.white,
          ),
        );
      } catch (_) {}
    }
    return QrImageView(
      data: qrUrl,
      version: QrVersions.auto,
      size: size,
      backgroundColor: Colors.white,
      errorCorrectionLevel: QrErrorCorrectLevel.H,
    );
  }

  void _openPreview(RestaurantTable table, TableQrCodeModel qr, TableStandUrls urls) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'QR & NFC Stand Preview',
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${widget.restaurantName} • ${table.name}',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(LucideIcons.x, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        widget.restaurantName,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Scan to Order • ${table.name}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(child: _buildQrVisual(qr, urls.qrUrl, size: 210)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _UrlBox(
                  title: 'PRINTABLE QR URL (?SRC=QR)',
                  url: urls.qrUrl,
                  accentColor: const Color(0xFF2563EB),
                  bgColor: const Color(0xFFF8FAFC),
                  borderColor: const Color(0xFFE2E8F0),
                  isCopied: _copiedKey == 'preview-qr-${table.id}',
                  buttonText: null,
                  onCopy: () =>
                      _copy(urls.qrUrl, 'preview-qr-${table.id}', 'Printable QR URL'),
                ),
                const SizedBox(height: 8),
                _UrlBox(
                  title: 'NFC TAG URL (?SRC=NFC)',
                  url: urls.nfcUrl,
                  accentColor: const Color(0xFF7C3AED),
                  bgColor: const Color(0xFFF5F3FF),
                  borderColor: const Color(0xFFDDD6FE),
                  isCopied: _copiedKey == 'preview-nfc-${table.id}',
                  buttonText: 'Copy NFC',
                  onCopy: () =>
                      _copy(urls.nfcUrl, 'preview-nfc-${table.id}', 'NFC Tag URL'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);
    final pendingCount =
        widget.tables.where((t) => _qrForTable(t.id) == null).length;
    final totalQrScans =
        widget.qrCodes.fold<int>(0, (s, q) => s + q.qrScanCount);
    final totalNfcTaps =
        widget.qrCodes.fold<int>(0, (s, q) => s + q.nfcTapCount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header section
        Text(
          'QR & NFC Stand Management',
          style: GoogleFonts.poppins(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: context.textColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Generate printable QR cards and NFC tap links for tables',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: context.mutedTextColor,
          ),
        ),
        const SizedBox(height: 12),

        // NFC Setup Guide toggle
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _showNfcGuide = !_showNfcGuide),
            icon: const Icon(LucideIcons.smartphone,
                size: 16, color: Color(0xFF4F46E5)),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'NFC Setup Guide',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.textColor,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  _showNfcGuide
                      ? LucideIcons.chevronUp
                      : LucideIcons.chevronDown,
                  size: 15,
                  color: context.mutedTextColor,
                ),
              ],
            ),
            style: OutlinedButton.styleFrom(
              backgroundColor: context.cardColor,
              side: BorderSide(color: const Color(0xFFC7D2FE)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Generate All button
        Align(
          alignment: Alignment.centerLeft,
          child: _GradientActionButton(
            label: _isGeneratingAll
                ? 'Generating...'
                : 'Generate All QR & NFC Links',
            icon: LucideIcons.qrCode,
            isLoading: _isGeneratingAll,
            onTap: widget.tables.isEmpty || _isGeneratingAll
                ? null
                : _handleGenerateAll,
          ),
        ),

        if (_showNfcGuide) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1E1B4B).withValues(alpha: 0.45)
                  : const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF4338CA)
                    : const Color(0xFFC7D2FE),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.radio,
                        size: 18, color: Color(0xFF4F46E5)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'How to Write NFC Table Stands from Your Phone',
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? const Color(0xFFE0E7FF)
                              : const Color(0xFF312E81),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const _GuideStep(
                  step: '1. Copy NFC Tag URL',
                  body:
                      'Tap Copy NFC on any active table card below (ends with ?src=nfc).',
                ),
                const _GuideStep(
                  step: '2. Open NFC Tools App',
                  body:
                      'Install free NFC Tools -> Write -> Add a record -> URL / URI.',
                ),
                const _GuideStep(
                  step: '3. Tap Stand to Write',
                  body:
                      'Paste the ?src=nfc URL, tap Write, and hold your phone to the NFC stand.',
                ),
                const _GuideStep(
                  step: '4. Separate Analytics',
                  body:
                      'NFC taps (?src=nfc) and QR scans (?src=qr) are tracked separately.',
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),

        // 2x2 KPI Grid
        Row(
          children: [
            Expanded(
              child: _QrKpiCard(
                label: 'Total Tables',
                value: '${widget.tables.length}',
                sublabel: '$pendingCount pending setup',
                valueColor: context.textColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _QrKpiCard(
                label: 'Active QR & NFC Stands',
                value: '${widget.qrCodes.length}',
                sublabel: 'Ready for print & NFC',
                valueColor: const Color(0xFF16A34A),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _QrKpiCard(
                label: 'Total QR Scans',
                icon: LucideIcons.scanLine,
                iconColor: const Color(0xFF2563EB),
                value: '$totalQrScans',
                sublabel: 'From ?src=qr scans',
                valueColor: const Color(0xFF2563EB),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _QrKpiCard(
                label: 'Total NFC Taps',
                icon: LucideIcons.radio,
                iconColor: const Color(0xFF9333EA),
                value: '$totalNfcTaps',
                sublabel: 'From ?src=nfc taps',
                valueColor: const Color(0xFF9333EA),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Per-table QR & NFC Cards
        if (widget.tables.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Center(
              child: Text(
                'Add tables first to generate QR & NFC stands.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: context.mutedTextColor,
                ),
              ),
            ),
          )
        else
          ...widget.tables.map((table) {
            final qr = _qrForTable(table.id);
            final isBusy = _busyTableIds.contains(table.id);
            final urls = qr != null
                ? TableManagementService.computeStandUrls(
                    qr: qr,
                    entityName: table.name,
                    restaurantSlug: widget.restaurantSlug,
                    restaurantId: widget.restaurantId,
                  )
                : null;

            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.cardColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            table.name,
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                        ),
                        if (qr != null && qr.isActive)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Active',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF15803D),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Table • Capacity: ${table.capacity}',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: context.mutedTextColor,
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (qr != null && urls != null) ...[
                      // QR display box
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Center(
                          child: _buildQrVisual(qr, urls.qrUrl, size: 210),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // QR | NFC count badges
                      Row(
                        children: [
                          Expanded(
                            child: _MiniStatBadge(
                              icon: LucideIcons.scanLine,
                              label: 'QR',
                              count: qr.qrScanCount,
                              color: const Color(0xFF2563EB),
                              bgColor: isDark
                                  ? const Color(0xFF172554)
                                  : const Color(0xFFEFF6FF),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _MiniStatBadge(
                              icon: LucideIcons.radio,
                              label: 'NFC',
                              count: qr.nfcTapCount,
                              color: const Color(0xFF9333EA),
                              bgColor: isDark
                                  ? const Color(0xFF2E1065)
                                  : const Color(0xFFF5F3FF),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      _UrlBox(
                        title: 'PRINTABLE QR URL (?SRC=QR)',
                        url: urls.qrUrl,
                        accentColor: const Color(0xFF2563EB),
                        bgColor: isDark
                            ? AppColors.surfaceMutedDark
                            : const Color(0xFFF8FAFC),
                        borderColor: border,
                        isCopied: _copiedKey == 'qr-${table.id}',
                        buttonText: null,
                        onCopy: () => _copy(
                          urls.qrUrl,
                          'qr-${table.id}',
                          'Printable QR URL',
                        ),
                      ),
                      const SizedBox(height: 8),

                      _UrlBox(
                        title: 'NFC TAG URL (?SRC=NFC)',
                        url: urls.nfcUrl,
                        accentColor: const Color(0xFF7C3AED),
                        bgColor: isDark
                            ? const Color(0xFF2E1065).withValues(alpha: 0.45)
                            : const Color(0xFFF5F3FF),
                        borderColor: isDark
                            ? const Color(0xFF6D28D9)
                            : const Color(0xFFDDD6FE),
                        isCopied: _copiedKey == 'nfc-${table.id}',
                        buttonText: 'Copy NFC',
                        onCopy: () => _copy(
                          urls.nfcUrl,
                          'nfc-${table.id}',
                          'NFC Tag URL',
                        ),
                      ),
                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _openPreview(table, qr, urls),
                              icon: const Icon(LucideIcons.eye, size: 15),
                              label: const Text('Preview'),
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                side: BorderSide(color: border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _copy(
                                urls.qrUrl,
                                'dl-${table.id}',
                                'Stand QR URL (open on web for PNG download)',
                              ),
                              icon: const Icon(LucideIcons.download, size: 15),
                              label: const Text('Download'),
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                side: BorderSide(color: border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      TextButton.icon(
                        onPressed: isBusy
                            ? null
                            : () => _handleGenerateOne(table.id),
                        icon: isBusy
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(LucideIcons.refreshCw, size: 14),
                        label: const Text('Regenerate'),
                      ),
                    ] else ...[
                      // Unconfigured dashed placeholder
                      Container(
                        height: 220,
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.surfaceMutedDark
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF475569)
                                : const Color(0xFFCBD5E1),
                            width: 1.5,
                          ),
                        ),
                        child: Center(
                          child: Icon(
                            LucideIcons.qrCode,
                            size: 46,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _GradientActionButton(
                        label: isBusy ? 'Generating...' : 'Generate QR & NFC',
                        icon: LucideIcons.qrCode,
                        isLoading: isBusy,
                        expand: true,
                        onTap: isBusy
                            ? null
                            : () => _handleGenerateOne(table.id),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _GradientActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isLoading;
  final bool expand;
  final VoidCallback? onTap;

  const _GradientActionButton({
    required this.label,
    required this.icon,
    this.isLoading = false,
    this.expand = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final child = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Ink(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF6D28D9), Color(0xFFDB2777)],
          ),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFDB2777).withValues(alpha: 0.28),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading)
              const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            else
              Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Opacity(opacity: onTap == null ? 0.65 : 1, child: child);
  }
}

class _QrKpiCard extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? iconColor;
  final String value;
  final String sublabel;
  final Color valueColor;

  const _QrKpiCard({
    required this.label,
    this.icon,
    this.iconColor,
    required this.value,
    required this.sublabel,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppColors.borderDark : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: iconColor),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sublabel,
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
}

class _MiniStatBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final Color bgColor;

  const _MiniStatBadge({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
    required this.bgColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
          Text(
            '$count',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _UrlBox extends StatelessWidget {
  final String title;
  final String url;
  final Color accentColor;
  final Color bgColor;
  final Color borderColor;
  final bool isCopied;
  final String? buttonText;
  final VoidCallback onCopy;

  const _UrlBox({
    required this.title,
    required this.url,
    required this.accentColor,
    required this.bgColor,
    required this.borderColor,
    required this.isCopied,
    this.buttonText,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: accentColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.robotoMono(
                    fontSize: 10.5,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (buttonText != null)
            InkWell(
              onTap: onCopy,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isCopied ? LucideIcons.check : LucideIcons.copy,
                      size: 13,
                      color: isCopied ? const Color(0xFF16A34A) : accentColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isCopied ? 'Copied' : buttonText!,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isCopied ? const Color(0xFF16A34A) : accentColor,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onCopy,
              icon: Icon(
                isCopied ? LucideIcons.check : LucideIcons.copy,
                size: 15,
                color: isCopied
                    ? const Color(0xFF16A34A)
                    : context.mutedTextColor,
              ),
            ),
        ],
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  final String step;
  final String body;

  const _GuideStep({required this.step, required this.body});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            step,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
          Text(
            body,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: context.mutedTextColor,
            ),
          ),
        ],
      ),
    );
  }
}
