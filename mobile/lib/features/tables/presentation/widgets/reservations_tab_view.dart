import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/table_management_service.dart';
import '../../models/table_model.dart';

/// Matches web `src/components/Tables/ReservationsList.tsx` & Image 2.
class ReservationsTabView extends StatefulWidget {
  final List<TableReservationModel> reservations;
  final bool isLoading;
  final Future<void> Function(String id, String status) onUpdateStatus;
  final Future<void> Function(String id) onDelete;

  const ReservationsTabView({
    super.key,
    required this.reservations,
    this.isLoading = false,
    required this.onUpdateStatus,
    required this.onDelete,
  });

  @override
  State<ReservationsTabView> createState() => _ReservationsTabViewState();
}

class _ReservationsTabViewState extends State<ReservationsTabView> {
  String _statusFilter = 'all';
  String _dateFilter = 'all';

  String _formatDate(String raw) {
    final dt = DateTime.tryParse(raw);
    if (dt == null) return raw;
    return DateFormat('MMM dd, yyyy').format(dt);
  }

  Future<void> _confirmDelete(String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Reservation'),
        content: Text(
          'Are you sure you want to delete $name\'s reservation? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.destructive,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.onDelete(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final filtered = TableManagementService.filterReservations(
      widget.reservations,
      statusFilter: _statusFilter,
      dateFilter: _dateFilter,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? AppColors.borderDark : const Color(0xFFE2E8F0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Two side-by-side filter dropdowns
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _statusFilter,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  filled: true,
                  fillColor: isDark ? AppColors.cardDark : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: border),
                  ),
                ),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All Statuses')),
                  DropdownMenuItem(value: 'pending', child: Text('Pending')),
                  DropdownMenuItem(value: 'confirmed', child: Text('Confirmed')),
                  DropdownMenuItem(value: 'seated', child: Text('Seated')),
                  DropdownMenuItem(value: 'completed', child: Text('Completed')),
                  DropdownMenuItem(value: 'cancelled', child: Text('Cancelled')),
                  DropdownMenuItem(value: 'no_show', child: Text('No Show')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _statusFilter = v);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _dateFilter,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  filled: true,
                  fillColor: isDark ? AppColors.cardDark : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: border),
                  ),
                ),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All Dates')),
                  DropdownMenuItem(value: 'today', child: Text('Today')),
                  DropdownMenuItem(value: 'upcoming', child: Text('Upcoming')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _dateFilter = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Column(
              children: [
                Icon(
                  LucideIcons.calendarX,
                  size: 32,
                  color: context.mutedTextColor,
                ),
                const SizedBox(height: 10),
                Text(
                  'No reservations found matching your filters.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: context.mutedTextColor,
                  ),
                ),
              ],
            ),
          )
        else
          ...filtered.map(
            (r) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.cardColor,
                  borderRadius: BorderRadius.circular(18),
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            r.customerName,
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: reservationStatusBg(r.status),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            r.status.replaceAll('_', ' ').toUpperCase(),
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: reservationStatusFg(r.status),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // 2x2 meta grid
                    Row(
                      children: [
                        Expanded(
                          child: _MetaItem(
                            icon: LucideIcons.calendar,
                            text: _formatDate(r.reservationDate),
                          ),
                        ),
                        Expanded(
                          child: _MetaItem(
                            icon: LucideIcons.clock,
                            text: r.reservationTime,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _MetaItem(
                            icon: LucideIcons.users,
                            text: '${r.partySize} people',
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'Table: ${r.tableName}',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                          ),
                        ),
                      ],
                    ),

                    if ((r.customerPhone ?? '').isNotEmpty ||
                        (r.customerEmail ?? '').isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        children: [
                          if ((r.customerPhone ?? '').isNotEmpty)
                            _MetaItem(
                              icon: LucideIcons.phone,
                              text: r.customerPhone!,
                              muted: true,
                            ),
                          if ((r.customerEmail ?? '').isNotEmpty)
                            _MetaItem(
                              icon: LucideIcons.mail,
                              text: r.customerEmail!,
                              muted: true,
                            ),
                        ],
                      ),
                    ],

                    if ((r.specialRequests ?? '').isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Special Requests:',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        r.specialRequests!,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: context.mutedTextColor,
                        ),
                      ),
                    ],

                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (r.status == 'confirmed')
                          ElevatedButton(
                            onPressed: () =>
                                widget.onUpdateStatus(r.id, 'seated'),
                            style: _primaryBtnStyle(),
                            child: const Text('Mark as Seated'),
                          ),
                        if (r.status == 'seated')
                          ElevatedButton(
                            onPressed: () =>
                                widget.onUpdateStatus(r.id, 'completed'),
                            style: _primaryBtnStyle(),
                            child: const Text('Complete'),
                          ),
                        if (r.status == 'confirmed')
                          OutlinedButton(
                            onPressed: () =>
                                widget.onUpdateStatus(r.id, 'no_show'),
                            style: _outlineBtnStyle(border),
                            child: const Text('No Show'),
                          ),
                        if (r.status == 'pending' || r.status == 'confirmed')
                          OutlinedButton(
                            onPressed: () =>
                                widget.onUpdateStatus(r.id, 'cancelled'),
                            style: _outlineBtnStyle(border),
                            child: const Text('Cancel'),
                          ),
                        OutlinedButton(
                          onPressed: () =>
                              _confirmDelete(r.id, r.customerName),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(42, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            side: BorderSide(color: border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Icon(
                            LucideIcons.trash2,
                            size: 16,
                            color: context.textColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  ButtonStyle _primaryBtnStyle() {
    return ElevatedButton.styleFrom(
      backgroundColor: const Color(0xFF1E293B),
      foregroundColor: Colors.white,
      elevation: 0,
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
    );
  }

  ButtonStyle _outlineBtnStyle(Color border) {
    return OutlinedButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      side: BorderSide(color: border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600),
    );
  }
}

class _MetaItem extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool muted;

  const _MetaItem({
    required this.icon,
    required this.text,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: context.mutedTextColor),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: muted ? context.mutedTextColor : context.textColor,
              fontWeight: muted ? FontWeight.w400 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
