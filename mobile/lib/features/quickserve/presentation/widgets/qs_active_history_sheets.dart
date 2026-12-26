import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

/// Cleanly strips `([])` empty modifier artifacts seen in legacy order strings.
String cleanOrderItemText(String raw) {
  return raw
      .replaceAll(RegExp(r'\s*\(\[\]\)\s*'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Matches Image 3 (`Active Orders` sheet w/ orange-pink header, search, status chips).
class QsActiveOrdersSheet extends StatefulWidget {
  final List<Map<String, dynamic>> orders;
  final String currencySymbol;
  final Future<void> Function() onRefresh;
  final ValueChanged<Map<String, dynamic>>? onRecallOrder;

  const QsActiveOrdersSheet({
    super.key,
    required this.orders,
    this.currencySymbol = '₹',
    required this.onRefresh,
    this.onRecallOrder,
  });

  static Future<void> show(
    BuildContext context, {
    required List<Map<String, dynamic>> orders,
    String currencySymbol = '₹',
    required Future<void> Function() onRefresh,
    ValueChanged<Map<String, dynamic>>? onRecallOrder,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => QsActiveOrdersSheet(
        orders: orders,
        currencySymbol: currencySymbol,
        onRefresh: onRefresh,
        onRecallOrder: onRecallOrder,
      ),
    );
  }

  @override
  State<QsActiveOrdersSheet> createState() => _QsActiveOrdersSheetState();
}

class _QsActiveOrdersSheetState extends State<QsActiveOrdersSheet> {
  final _searchCtrl = TextEditingController();
  String _statusTab = 'all';
  bool _refreshing = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _normStatus(Map<String, dynamic> o) {
    final s = (o['status'] ?? '').toString().toLowerCase();
    if (s == 'completed' || s == 'done') return 'done';
    if (s == 'new' || s == 'pending') return 'new';
    if (s == 'preparing' || s == 'cooking') return 'preparing';
    if (s == 'ready') return 'ready';
    if (s == 'served') return 'served';
    return s;
  }

  bool _isUnpaid(Map<String, dynamic> o) {
    final ps = (o['payment_status'] ?? '').toString().toLowerCase();
    return ps != 'paid' && ps != 'nc';
  }

  String _relativeAge(String? iso) {
    final dt = DateTime.tryParse(iso ?? '');
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return 'about ${diff.inMinutes}m ago';
    return 'about ${diff.inHours} hour${diff.inHours == 1 ? "" : "s"} ago';
  }

  List<String> _itemLines(Map<String, dynamic> o) {
    final raw = o['items'];
    if (raw is! List) return const [];
    return raw.map((e) {
      if (e is String) return cleanOrderItemText(e);
      if (e is Map) {
        final q = e['quantity'] ?? 1;
        final n = e['name'] ?? 'Item';
        final p = e['price'];
        return p != null ? '${q}x $n @₹$p' : '${q}x $n';
      }
      return e.toString();
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final counts = <String, int>{
      'all': widget.orders.length,
      'new': widget.orders.where((o) => _normStatus(o) == 'new').length,
      'preparing':
          widget.orders.where((o) => _normStatus(o) == 'preparing').length,
      'ready': widget.orders.where((o) => _normStatus(o) == 'ready').length,
      'served': widget.orders.where((o) => _normStatus(o) == 'served').length,
      'unpaid': widget.orders.where(_isUnpaid).length,
      'done': widget.orders.where((o) => _normStatus(o) == 'done').length,
    };

    final filtered = widget.orders.where((o) {
      final matchTab = _statusTab == 'all' ||
          (_statusTab == 'unpaid' ? _isUnpaid(o) : _normStatus(o) == _statusTab);
      if (!matchTab) return false;
      if (q.isEmpty) return true;
      final name = (o['customer_name'] ?? '').toString().toLowerCase();
      final token = (o['order_number'] ?? '').toString().toLowerCase();
      final items = _itemLines(o).join(' ').toLowerCase();
      return name.contains(q) || token.contains(q) || items.contains(q);
    }).toList();

    final tabs = [
      ('all', 'All (${counts['all']})'),
      ('new', 'New (${counts['new']})'),
      ('preparing', 'Preparing (${counts['preparing']})'),
      ('ready', 'Ready (${counts['ready']})'),
      ('served', 'Served (${counts['served']})'),
      ('unpaid', 'Unpaid (${counts['unpaid']})'),
      ('done', 'Done (${counts['done']})'),
    ];

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Gradient header
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFF97316), Color(0xFFEC4899)],
              ),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.chefHat, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Active Orders',
                        style: GoogleFonts.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '${counts['new']} new, ${counts['preparing']} preparing, ${counts['ready']} ready',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _refreshing
                      ? null
                      : () async {
                          setState(() => _refreshing = true);
                          await widget.onRefresh();
                          if (mounted) setState(() => _refreshing = false);
                        },
                  icon: _refreshing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(LucideIcons.refreshCw,
                          color: Colors.white, size: 18),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x, color: Colors.white),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    hintText: 'Search by name, token, or item...',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: tabs.map((t) {
                    final active = _statusTab == t.$1;
                    return InkWell(
                      onTap: () => setState(() => _statusTab = t.$1),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          gradient: active
                              ? const LinearGradient(
                                  colors: [Color(0xFFF97316), Color(0xFFEC4899)],
                                )
                              : null,
                          color: active ? null : context.surfaceMutedColor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          t.$2,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : context.textColor,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'No orders matching this filter.',
                      style: GoogleFonts.inter(color: context.mutedTextColor),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final o = filtered[idx];
                      final st = _normStatus(o);
                      final id = o['id']?.toString() ?? '';
                      final token = o['order_number']?.toString() ??
                          (id.length >= 6 ? id.substring(0, 6).toUpperCase() : 'ORD');
                      final lines = _itemLines(o);
                      final total = (o['total'] as num?)?.toDouble() ?? 0;

                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: st == 'done'
                              ? const Color(0xFFF0F9FF)
                              : context.cardColor,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: st == 'done'
                                ? const Color(0xFFBAE6FD)
                                : context.borderColor,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFFF97316),
                                        Color(0xFFEC4899),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '#$token',
                                    style: GoogleFonts.poppins(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (o['customer_name']?.toString().trim().isNotEmpty ==
                                                true)
                                            ? o['customer_name'].toString()
                                            : 'POS',
                                        style: GoogleFonts.poppins(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        _relativeAge(o['created_at']?.toString()),
                                        style: GoogleFonts.inter(
                                          fontSize: 10.5,
                                          color: context.mutedTextColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  st.toUpperCase(),
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: st == 'done'
                                        ? const Color(0xFF2563EB)
                                        : const Color(0xFFD97706),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ...lines.take(5).map(
                                  (l) => Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Text(
                                      '• $l',
                                      style: GoogleFonts.inter(fontSize: 12.5),
                                    ),
                                  ),
                                ),
                            const SizedBox(height: 8),
                            const Divider(height: 1),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${widget.currencySymbol}${total.toStringAsFixed(0)}',
                                  style: GoogleFonts.poppins(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (widget.onRecallOrder != null && st != 'done')
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      Navigator.of(context).pop();
                                      widget.onRecallOrder!(o);
                                    },
                                    icon: const Icon(LucideIcons.rotateCcw,
                                        size: 14),
                                    label: const Text('Recall / Edit'),
                                  )
                                else
                                  Row(
                                    children: [
                                      const Icon(LucideIcons.checkCircle2,
                                          size: 15, color: Color(0xFF2563EB)),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Completed',
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF2563EB),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Matches Image 4 (`Today's Orders` expandable history sheet).
class QsHistorySheet extends StatelessWidget {
  final List<Map<String, dynamic>> orders;
  final String currencySymbol;

  const QsHistorySheet({
    super.key,
    required this.orders,
    this.currencySymbol = '₹',
  });

  static Future<void> show(
    BuildContext context, {
    required List<Map<String, dynamic>> orders,
    String currencySymbol = '₹',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => QsHistorySheet(
        orders: orders,
        currencySymbol: currencySymbol,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalRev = orders.fold<double>(
      0,
      (s, o) => s + ((o['total'] as num?)?.toDouble() ?? 0),
    );

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.clock,
                        size: 19, color: Color(0xFFEA580C)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "Today's Orders",
                        style: GoogleFonts.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(LucideIcons.x, size: 19),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${orders.length} order${orders.length == 1 ? "" : "s"}',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: context.mutedTextColor,
                      ),
                    ),
                    Text(
                      '$currencySymbol${totalRev.toStringAsFixed(2)}',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFEC4899),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: orders.isEmpty
                ? Center(
                    child: Text(
                      'No orders yet today.',
                      style: GoogleFonts.inter(color: context.mutedTextColor),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: orders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final o = orders[idx];
                      final items = o['items'] is List ? o['items'] as List : [];
                      final dt = DateTime.tryParse(o['created_at']?.toString() ?? '');
                      final total = (o['total'] as num?)?.toDouble() ?? 0;
                      return ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: context.borderColor),
                        ),
                        collapsedShape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: context.borderColor),
                        ),
                        title: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              (o['customer_name']?.toString().trim().isNotEmpty == true)
                                  ? o['customer_name'].toString()
                                  : 'POS',
                              style: GoogleFonts.poppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              dt != null
                                  ? DateFormat('hh:mm a').format(dt.toLocal())
                                  : '',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ],
                        ),
                        subtitle: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${items.length} items',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: context.mutedTextColor,
                              ),
                            ),
                            Text(
                              '$currencySymbol${total.toStringAsFixed(2)}',
                              style: GoogleFonts.poppins(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFFEA580C),
                              ),
                            ),
                          ],
                        ),
                        children: items
                            .map(
                              (e) => ListTile(
                                dense: true,
                                title: Text(
                                  e is String
                                      ? cleanOrderItemText(e)
                                      : '${(e as Map)['quantity'] ?? 1}x ${e['name'] ?? "Item"}',
                                  style: GoogleFonts.inter(fontSize: 12.5),
                                ),
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
