import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/table_model.dart';

/// Matches web `src/components/Tables/TableBookingDialog.tsx` & Images 4/5.
class TableBookingDialog extends StatefulWidget {
  final List<RestaurantTable> tables;
  final String? defaultTableId;
  final Future<void> Function({
    required String tableId,
    required String customerName,
    String? customerPhone,
    required int partySize,
    required String reservationDate,
    required String reservationTime,
    String? specialRequests,
  }) onSubmit;

  const TableBookingDialog({
    super.key,
    required this.tables,
    this.defaultTableId,
    required this.onSubmit,
  });

  static const List<String> timeSlots = [
    '12:00',
    '12:30',
    '13:00',
    '13:30',
    '14:00',
    '14:30',
    '18:30',
    '19:00',
    '19:30',
    '20:00',
    '20:30',
    '21:00',
    '21:30',
    '22:00',
  ];

  static Future<bool?> show(
    BuildContext context, {
    required List<RestaurantTable> tables,
    String? defaultTableId,
    required Future<void> Function({
      required String tableId,
      required String customerName,
      String? customerPhone,
      required int partySize,
      required String reservationDate,
      required String reservationTime,
      String? specialRequests,
    }) onSubmit,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => TableBookingDialog(
        tables: tables,
        defaultTableId: defaultTableId,
        onSubmit: onSubmit,
      ),
    );
  }

  @override
  State<TableBookingDialog> createState() => _TableBookingDialogState();
}

class _TableBookingDialogState extends State<TableBookingDialog> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _guestsCtrl = TextEditingController(text: '4');
  final _notesCtrl = TextEditingController();

  late DateTime _date;
  String _time = '19:30';
  String? _tableId;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _date = DateTime.now();
    if (widget.defaultTableId != null &&
        widget.tables.any((t) => t.id == widget.defaultTableId)) {
      _tableId = widget.defaultTableId;
    } else if (widget.tables.isNotEmpty) {
      _tableId = widget.tables.first.id;
    }
    _nameCtrl.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onFieldChanged);
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _guestsCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_submitting && _nameCtrl.text.trim().isNotEmpty && _tableId != null;

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() => _submitting = true);
    try {
      await widget.onSubmit(
        tableId: _tableId!,
        customerName: _nameCtrl.text.trim(),
        customerPhone: _phoneCtrl.text.trim().isEmpty
            ? null
            : _phoneCtrl.text.trim(),
        partySize: (int.tryParse(_guestsCtrl.text.trim()) ?? 4).clamp(1, 30),
        reservationDate: DateFormat('yyyy-MM-dd').format(_date),
        reservationTime: _time,
        specialRequests:
            _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to create booking: $e'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _formatTableOption(RestaurantTable t) {
    final hasPrefix = RegExp(r'^table\b', caseSensitive: false).hasMatch(t.name.trim());
    final label = hasPrefix ? t.name.trim() : 'Table ${t.name.trim()}';
    return '$label (${t.capacity} Pax)';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);
    final labelStyle = GoogleFonts.inter(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: context.textColor,
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      backgroundColor: isDark ? AppColors.cardDark : Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.25),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      LucideIcons.utensils,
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
                          'New Table Dining Booking',
                          style: GoogleFonts.poppins(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Reserve a dining table for a customer party',
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: context.mutedTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(false),
                    icon: Icon(LucideIcons.x,
                        size: 18, color: context.mutedTextColor),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: border),
              const SizedBox(height: 14),

              // Select Dining Table *
              Text('Select Dining Table *', style: labelStyle),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _tableId,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  filled: true,
                  fillColor: isDark ? AppColors.surfaceMutedDark : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFF0F172A),
                      width: 1.4,
                    ),
                  ),
                ),
                items: widget.tables
                    .map(
                      (t) => DropdownMenuItem(
                        value: t.id,
                        child: Text(
                          _formatTableOption(t),
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(fontSize: 13),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _submitting
                    ? null
                    : (v) => setState(() => _tableId = v),
              ),
              const SizedBox(height: 14),

              // Guest Name * | Phone Number
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _IconLabel(
                          icon: LucideIcons.user,
                          text: 'Guest Name *',
                          style: labelStyle,
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _nameCtrl,
                          style: GoogleFonts.inter(fontSize: 13),
                          decoration: _inputDeco(
                            isDark,
                            border,
                            'e.g. John Doe',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _IconLabel(
                          icon: LucideIcons.phone,
                          text: 'Phone Number',
                          style: labelStyle,
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _phoneCtrl,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          style: GoogleFonts.inter(fontSize: 13),
                          decoration: _inputDeco(
                            isDark,
                            border,
                            '10-digit number',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Date * | Time * | Guests
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _IconLabel(
                          icon: LucideIcons.calendar,
                          text: 'Date *',
                          style: labelStyle,
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: _submitting ? null : _pickDate,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            height: 42,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.surfaceMutedDark
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: border),
                            ),
                            alignment: Alignment.centerLeft,
                            child: Text(
                              DateFormat('dd/MM/yyyy').format(_date),
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: context.textColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _IconLabel(
                          icon: LucideIcons.clock,
                          text: 'Time *',
                          style: labelStyle,
                        ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<String>(
                          initialValue: _time,
                          isExpanded: true,
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            filled: true,
                            fillColor: isDark
                                ? AppColors.surfaceMutedDark
                                : Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: border),
                            ),
                          ),
                          items: TableBookingDialog.timeSlots
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(
                                    s,
                                    style: GoogleFonts.inter(fontSize: 12.5),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: _submitting
                              ? null
                              : (v) {
                                  if (v != null) setState(() => _time = v);
                                },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _IconLabel(
                          icon: LucideIcons.users,
                          text: 'Guests',
                          style: labelStyle,
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _guestsCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: GoogleFonts.inter(fontSize: 12.5),
                          decoration: _inputDeco(isDark, border, '4'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Notes
              Text(
                'Special Occasion / Dietary Notes (Optional)',
                style: labelStyle,
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _notesCtrl,
                maxLines: 3,
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: _inputDeco(
                  isDark,
                  border,
                  'e.g. Birthday celebration, window seat, high chair needed',
                ),
              ),
              const SizedBox(height: 18),

              // Full-width Confirm Booking button
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: _canSubmit ? _submit : null,
                  icon: _submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(LucideIcons.checkCircle2, size: 17),
                  label: Text(
                    'Confirm Booking',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                    disabledBackgroundColor: const Color(0xFF8B93A7),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // Full-width Cancel button
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  onPressed: _submitting
                      ? null
                      : () => Navigator.of(context).pop(false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.textColor,
                    side: BorderSide(color: border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDeco(bool isDark, Color border, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.inter(
        fontSize: 12,
        color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
      ),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
      filled: true,
      fillColor: isDark ? AppColors.surfaceMutedDark : Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
      ),
    );
  }
}

class _IconLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  final TextStyle style;

  const _IconLabel({
    required this.icon,
    required this.text,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12.5, color: const Color(0xFF4F46E5)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }
}
