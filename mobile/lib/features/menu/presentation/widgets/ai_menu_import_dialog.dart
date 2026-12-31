import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/menu_management_service.dart';
import '../../models/menu_item_model.dart';

/// Mirror of web `AIImportDialog.tsx` & screenshot 5 (`AI Menu Import & Parser`).
class AiMenuImportDialog extends StatefulWidget {
  final String restaurantId;
  final List<String> existingCategories;
  final Set<String> existingNamesLower;
  final MenuManagementService? service;
  final VoidCallback onImported;

  const AiMenuImportDialog({
    super.key,
    required this.restaurantId,
    required this.existingCategories,
    required this.existingNamesLower,
    this.service,
    required this.onImported,
  });

  static Future<void> show(
    BuildContext context, {
    required String restaurantId,
    required List<String> existingCategories,
    required Set<String> existingNamesLower,
    MenuManagementService? service,
    required VoidCallback onImported,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiMenuImportDialog(
        restaurantId: restaurantId,
        existingCategories: existingCategories,
        existingNamesLower: existingNamesLower,
        service: service,
        onImported: onImported,
      ),
    );
  }

  @override
  State<AiMenuImportDialog> createState() => _AiMenuImportDialogState();
}

class _AiMenuImportDialogState extends State<AiMenuImportDialog> {
  final _textCtrl = TextEditingController();
  final _picker = ImagePicker();
  late final MenuManagementService _service =
      widget.service ?? MenuManagementService();

  String _activeTab = 'text'; // 'text' | 'image'
  final List<({String name, Uint8List bytes, String mime})> _images = [];
  List<ParsedMenuItemDraft> _drafts = [];
  bool _isParsing = false;
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImages(ImageSource source) async {
    try {
      if (source == ImageSource.gallery) {
        final picked = await _picker.pickMultiImage(imageQuality: 85);
        for (final x in picked) {
          final bytes = await x.readAsBytes();
          final ext = x.name.split('.').last.toLowerCase();
          final mime = ext == 'png' ? 'image/png' : 'image/jpeg';
          _images.add((name: x.name, bytes: bytes, mime: mime));
        }
      } else {
        final x = await _picker.pickImage(
          source: ImageSource.camera,
          imageQuality: 85,
        );
        if (x != null) {
          final bytes = await x.readAsBytes();
          _images.add((name: x.name, bytes: bytes, mime: 'image/jpeg'));
        }
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = 'Image pick failed: $e');
    }
  }

  Future<void> _handleParse() async {
    setState(() {
      _error = null;
      _isParsing = true;
    });
    try {
      if (_activeTab == 'text' && _textCtrl.text.trim().isEmpty) {
        throw Exception('Please paste a menu list first.');
      }
      if (_activeTab == 'image' && _images.isEmpty) {
        throw Exception('Please upload or capture at least one menu photo.');
      }

      final b64 = _activeTab == 'image'
          ? _images
              .map((img) => 'data:${img.mime};base64,${base64Encode(img.bytes)}')
              .toList()
          : null;

      final items = await _service.parseMenuWithAi(
        text: _activeTab == 'text' ? _textCtrl.text.trim() : null,
        base64Images: b64,
        existingCategories: widget.existingCategories,
      );
      if (!mounted) return;
      setState(() => _drafts = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isParsing = false);
    }
  }

  Future<void> _handleImport() async {
    setState(() {
      _error = null;
      _isSaving = true;
    });
    try {
      final res = await _service.importParsedItems(
        restaurantId: widget.restaurantId,
        drafts: _drafts,
        existingNamesLower: widget.existingNamesLower,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF047857),
          content: Text(
            'Imported ${res.imported} item(s)${res.skipped > 0 ? ' (${res.skipped} duplicate(s) skipped)' : ''}.',
          ),
        ),
      );
      widget.onImported();
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dupCount = _drafts
        .where((d) =>
            widget.existingNamesLower.contains(d.name.trim().toLowerCase()))
        .length;
    final selectedCount = _drafts.where((d) => d.selected).length;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Mint Header matching screenshot 5
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFECFDF5), Color(0xFFD1FAE5)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF059669).withValues(alpha: 0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    LucideIcons.sparkles,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI Menu Import & Parser',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF047857),
                        ),
                      ),
                      Text(
                        'Generate or extract menu items from text list or photos instantly',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x,
                      size: 19, color: Color(0xFF475569)),
                ),
              ],
            ),
          ),

          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: _drafts.isEmpty
                  ? _buildInputView(context)
                  : _buildReviewView(context, dupCount),
            ),
          ),

          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: _drafts.isEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ElevatedButton.icon(
                          onPressed: _isParsing ? null : _handleParse,
                          icon: _isParsing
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
                            _isParsing ? 'Parsing...' : 'Parse Menu',
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            disabledBackgroundColor:
                                const Color(0xFF10B981).withValues(alpha: 0.45),
                            disabledForegroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 26,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            LucideIcons.info,
                            size: 13,
                            color: context.mutedTextColor,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Gemini AI will extract categories, prices, and size variants automatically.',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Row(
                    children: [
                      OutlinedButton(
                        onPressed: _isSaving
                            ? null
                            : () => setState(() => _drafts = []),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Back'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isSaving || selectedCount == 0
                              ? null
                              : _handleImport,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(LucideIcons.check, size: 16),
                          label: Text(
                            _isSaving
                                ? 'Importing...'
                                : 'Import $selectedCount Item(s)',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputView(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 2-tab pill switcher
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: context.surfaceMutedColor,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              _tabBtn(
                id: 'text',
                icon: LucideIcons.fileText,
                label: 'Paste Menu List',
              ),
              _tabBtn(
                id: 'image',
                icon: LucideIcons.image,
                label: 'Upload / Camera',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        if (_activeTab == 'text') ...[
          Text(
            'Paste unstructured menu list below:',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: context.borderColor,
                width: 1.5,
              ),
              color: context.cardColor,
            ),
            child: TextField(
              controller: _textCtrl,
              maxLines: 9,
              minLines: 7,
              style: GoogleFonts.inter(fontSize: 13),
              decoration: InputDecoration(
                border: InputBorder.none,
                contentPadding: const EdgeInsets.all(14),
                hintText:
                    'Example:\nPaneer Tikka - 250\nChicken Biryani - Half: 180, Full: 320 (Chef Special)\nChocolate Shake - 120\nVeg Manchurian (Dry) - 150/220',
                hintStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: context.mutedTextColor,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickImages(ImageSource.gallery),
                  icon: const Icon(LucideIcons.upload, size: 16),
                  label: const Text('Gallery'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickImages(ImageSource.camera),
                  icon: const Icon(LucideIcons.camera, size: 16),
                  label: const Text('Camera'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_images.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF6EE7B7),
                  width: 1.5,
                ),
                color: const Color(0xFFECFDF5).withValues(alpha: 0.45),
              ),
              child: Column(
                children: [
                  const Icon(
                    LucideIcons.image,
                    size: 32,
                    color: Color(0xFF059669),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Add 1 or more menu photos',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF047857),
                    ),
                  ),
                  Text(
                    'Clear, well-lit photos give best accuracy',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: context.mutedTextColor,
                    ),
                  ),
                ],
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(_images.length, (i) {
                return Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _images[i].bytes,
                        width: 86,
                        height: 86,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 3,
                      right: 3,
                      child: InkWell(
                        onTap: () => setState(() => _images.removeAt(i)),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: const BoxDecoration(
                            color: Colors.black87,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            LucideIcons.x,
                            size: 12,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ),
        ],

        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Text(
              _error!,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFFB91C1C),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildReviewView(BuildContext context, int dupCount) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Extracted ${_drafts.length} items (${_drafts.length - dupCount} new)',
              style: GoogleFonts.poppins(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (dupCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$dupCount already in menu',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_error != null) ...[
          Text(
            _error!,
            style: GoogleFonts.inter(fontSize: 12, color: AppColors.destructive),
          ),
          const SizedBox(height: 8),
        ],
        ..._drafts.asMap().entries.map((entry) {
          final idx = entry.key;
          final d = entry.value;
          final isDup =
              widget.existingNamesLower.contains(d.name.trim().toLowerCase());
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDup
                  ? const Color(0xFFFFFBEB)
                  : context.surfaceMutedColor.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDup ? const Color(0xFFFCD34D) : context.borderColor,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: d.selected,
                  activeColor: const Color(0xFF059669),
                  onChanged: (v) => setState(() => d.selected = v ?? false),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.name,
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${d.category} • ₹${d.price.toStringAsFixed(0)}${d.variants.isNotEmpty ? ' • ${d.variants.map((v) => '${v.name}: ₹${v.price.toStringAsFixed(0)}').join(', ')}' : ''}',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                      if (isDup)
                        const Text(
                          'Duplicate (will be skipped)',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFB45309),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _drafts.removeAt(idx)),
                  icon: const Icon(
                    LucideIcons.trash2,
                    size: 15,
                    color: Color(0xFFEF4444),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _tabBtn({
    required String id,
    required IconData icon,
    required String label,
  }) {
    final active = _activeTab == id;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _activeTab = id),
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active ? context.cardColor : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14.5,
                color: active ? context.textColor : context.mutedTextColor,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    color: active ? context.textColor : context.mutedTextColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
