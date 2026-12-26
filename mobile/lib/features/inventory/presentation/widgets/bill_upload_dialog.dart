import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/inventory_service.dart';
import '../../models/inventory_item_model.dart';

/// Matches web `src/components/Inventory/BillUploadDialog.tsx` using `image_picker`.
class BillUploadDialog extends StatefulWidget {
  final ValueChanged<ExtractedBillData> onDataExtracted;

  const BillUploadDialog({
    super.key,
    required this.onDataExtracted,
  });

  static Future<void> show(
    BuildContext context, {
    required ValueChanged<ExtractedBillData> onDataExtracted,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => BillUploadDialog(onDataExtracted: onDataExtracted),
    );
  }

  @override
  State<BillUploadDialog> createState() => _BillUploadDialogState();
}

class _BillUploadDialogState extends State<BillUploadDialog> {
  final _picker = ImagePicker();
  Uint8List? _bytes;
  String _mimeType = 'image/jpeg';
  bool _processing = false;
  String? _error;

  Future<void> _pick(ImageSource source) async {
    setState(() => _error = null);
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 15 * 1024 * 1024) {
        if (!mounted) return;
        setState(() => _error = 'File is too large. Please pick under 15MB.');
        return;
      }
      final name = file.name.toLowerCase();
      final mime = name.endsWith('.png')
          ? 'image/png'
          : name.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _mimeType = mime;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not load image: $e');
    }
  }

  Future<void> _extract() async {
    if (_bytes == null || _processing) return;
    setState(() {
      _processing = true;
      _error = null;
    });
    try {
      final data = await InventoryService.extractBillWithAi(
        imageBytes: _bytes!,
        mimeType: _mimeType,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onDataExtracted(data);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _processing = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      clipBehavior: Clip.antiAlias,
      backgroundColor: isDark ? AppColors.cardDark : Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.1),
                  border: Border(bottom: BorderSide(color: context.borderColor)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF10B981), Color(0xFF0D9488)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(LucideIcons.sparkles,
                          color: Colors.white, size: 19),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Scan Bill / Invoice with AI',
                            style: GoogleFonts.poppins(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: context.textColor,
                            ),
                          ),
                          Text(
                            'Capture or upload bill photos to auto-extract items',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _processing
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(LucideIcons.x, size: 18),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(LucideIcons.alertCircle,
                                size: 16, color: AppColors.destructive),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _error!,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: const Color(0xFF991B1B),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_bytes == null) ...[
                      _PickZone(
                        icon: LucideIcons.camera,
                        title: 'Take Photo / Capture',
                        subtitle: 'Open mobile device camera',
                        color: const Color(0xFF059669),
                        onTap: () => _pick(ImageSource.camera),
                      ),
                      const SizedBox(height: 12),
                      _PickZone(
                        icon: LucideIcons.upload,
                        title: 'Select Files / Gallery',
                        subtitle: 'PNG, JPG, WEBP • Max 15MB',
                        color: const Color(0xFF2563EB),
                        onTap: () => _pick(ImageSource.gallery),
                      ),
                    ] else ...[
                      Stack(
                        children: [
                          Container(
                            height: 260,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: context.borderColor),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.memory(_bytes!, fit: BoxFit.contain),
                            ),
                          ),
                          if (!_processing)
                            Positioned(
                              top: 8,
                              right: 8,
                              child: IconButton(
                                onPressed: () => setState(() => _bytes = null),
                                icon: const Icon(LucideIcons.x,
                                    color: Colors.white, size: 18),
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black54,
                                ),
                              ),
                            ),
                          if (_processing)
                            Positioned.fill(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    CircularProgressIndicator(
                                      color: Color(0xFF34D399),
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      'Gemini AI is analyzing bill...',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _processing
                                  ? null
                                  : () => _pick(ImageSource.camera),
                              icon: const Icon(LucideIcons.camera, size: 15),
                              label: const Text('Retake'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _processing
                                  ? null
                                  : () => _pick(ImageSource.gallery),
                              icon: const Icon(LucideIcons.upload, size: 15),
                              label: const Text('Change'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _processing
                                ? null
                                : () => Navigator.of(context).pop(),
                            child: const Text('Cancel'),
                          ),
                        ),
                        if (_bytes != null) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: _processing ? null : _extract,
                              icon: _processing
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(LucideIcons.sparkles, size: 16),
                              label: Text(
                                _processing
                                    ? 'Extracting...'
                                    : 'Extract Details',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF059669),
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickZone extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _PickZone({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: color.withValues(alpha: 0.45),
            width: 1.5,
          ),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 26, color: color),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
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
    );
  }
}
