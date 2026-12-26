import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/access/access_controller.dart';
import '../../../../core/network/supabase_config.dart';
import '../../../../core/offline/connectivity_service.dart';
import '../../../../core/offline/offline_sync_manager.dart';
import '../../../../core/theme/app_theme.dart';

class BillCancellationLogsSheet extends StatefulWidget {
  final List<Map<String, dynamic>>? initialLogs;

  const BillCancellationLogsSheet({super.key, this.initialLogs});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const BillCancellationLogsSheet(),
    );
  }

  @override
  State<BillCancellationLogsSheet> createState() =>
      _BillCancellationLogsSheetState();
}

class _BillCancellationLogsSheetState extends State<BillCancellationLogsSheet> {
  static const _snapshotNamespace = 'bill_cancellation_logs';
  final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  bool _loading = false;
  List<Map<String, dynamic>> _logs = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialLogs != null) {
      _logs = widget.initialLogs!;
    } else {
      _loadLogs();
    }
  }

  Future<void> _loadLogs() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;

    setState(() => _loading = true);
    List<Map<String, dynamic>> rows = [];

    if (ConnectivityService().isOnline.value) {
      try {
        final res = await SupabaseConfig.client
            .from('bill_cancellation_logs')
            .select()
            .eq('restaurant_id', rid)
            .order('created_at', ascending: false)
            .limit(50);
        rows = List<Map<String, dynamic>>.from(res);
        await OfflineSyncManager().saveSnapshot(_snapshotNamespace, rid, rows);
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[BillCancellationLogsSheet] fetch note: $e');
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (rows.isEmpty) {
      rows = await OfflineSyncManager().loadSnapshot(_snapshotNamespace, rid);
    }

    if (!mounted) return;
    setState(() {
      _logs = rows;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        MediaQuery.of(context).padding.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              const Icon(
                LucideIcons.fileWarning,
                size: 20,
                color: AppColors.destructive,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bill Cancellation Report',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              if (widget.initialLogs == null)
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: _loading ? null : _loadLogs,
                  icon: const Icon(LucideIcons.refreshCw, size: 17),
                ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(LucideIcons.x, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_logs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  'No bill cancellation events recorded.',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: context.mutedTextColor,
                  ),
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.55,
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _logs.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, idx) => _buildLogCard(context, _logs[idx]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLogCard(BuildContext context, Map<String, dynamic> log) {
    final status =
        (log['attempt_status']?.toString() ?? 'approved').toUpperCase();
    final isDenied = status == 'DENIED';
    final statusColor = isDenied ? AppColors.destructive : AppColors.success;
    final billNumber = log['bill_number']?.toString() ?? '—';
    final rawAmount = log['bill_amount'];
    final amount = rawAmount is num
        ? rawAmount.toDouble()
        : double.tryParse(rawAmount?.toString() ?? '0') ?? 0.0;
    final attemptedBy = log['attempted_by_name']?.toString().trim();
    final cancelledBy = log['cancelled_by_name']?.toString().trim();
    final actor = (attemptedBy != null && attemptedBy.isNotEmpty)
        ? attemptedBy
        : (cancelledBy != null && cancelledBy.isNotEmpty ? cancelledBy : 'Staff');
    final reason = log['reason']?.toString() ?? '';
    final createdAt = DateTime.tryParse(log['created_at']?.toString() ?? '');
    final timeLabel = createdAt != null
        ? DateFormat('dd MMM, hh:mm a').format(createdAt.toLocal())
        : '';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.surfaceMutedColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Bill #$billNumber • ${_currency.format(amount)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            timeLabel.isNotEmpty ? '$actor • $timeLabel' : actor,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              color: context.mutedTextColor,
            ),
          ),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              reason,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: context.textColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
