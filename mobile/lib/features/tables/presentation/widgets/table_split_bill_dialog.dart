import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../models/table_model.dart';

/// Matches web `src/components/Tables/TableSplitBillDialog.tsx`.
class TableSplitBillDialog extends StatefulWidget {
  final RestaurantTable table;
  final Future<void> Function(List<SplitCheckModel> checks) onSettle;

  const TableSplitBillDialog({
    super.key,
    required this.table,
    required this.onSettle,
  });

  static Future<bool?> show(
    BuildContext context, {
    required RestaurantTable table,
    required Future<void> Function(List<SplitCheckModel> checks) onSettle,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => TableSplitBillDialog(
        table: table,
        onSettle: onSettle,
      ),
    );
  }

  @override
  State<TableSplitBillDialog> createState() => _TableSplitBillDialogState();
}

class _TableSplitBillDialogState extends State<TableSplitBillDialog> {
  String _mode = 'equal'; // equal | itemized | seats
  int _paxCount = 2;
  bool _submitting = false;

  late List<({String guestName, String method})> _equalPayments;
  late List<SplitCheckModel> _itemizedChecks;
  late List<SplitCheckModel> _seatChecks;

  double get _grandTotal =>
      widget.table.activeOrder?.total ?? widget.table.activeTotal ?? 0;

  @override
  void initState() {
    super.initState();
    _rebuildEqual();
    _initChecks();
  }

  void _rebuildEqual() {
    _equalPayments = List.generate(
      _paxCount,
      (i) => (
        guestName: 'Guest ${i + 1}',
        method: i % 2 == 0 ? 'upi' : 'cash',
      ),
    );
  }

  void _initChecks() {
    final items = widget.table.activeOrder?.items ?? const [];
    final mid = (items.length / 2).ceil();
    final c1Items = items
        .take(mid)
        .map((i) => SplitCheckItemModel(
              itemId: i.id,
              name: i.name,
              quantity: i.quantity,
              unitPrice: i.price,
              totalPrice: i.lineTotal,
            ))
        .toList();
    final c2Items = items
        .skip(mid)
        .map((i) => SplitCheckItemModel(
              itemId: i.id,
              name: i.name,
              quantity: i.quantity,
              unitPrice: i.price,
              totalPrice: i.lineTotal,
            ))
        .toList();

    _itemizedChecks = [
      _buildCheck('check-1', 1, 'Check A (Guest 1)', c1Items, 'upi'),
      _buildCheck('check-2', 2, 'Check B (Guest 2)', c2Items, 'cash'),
    ];

    final cap = widget.table.capacity.clamp(2, 6);
    _seatChecks = List.generate(cap, (idx) {
      final seatNum = idx + 1;
      final seatItems = <SplitCheckItemModel>[];
      for (var i = 0; i < items.length; i++) {
        if (i % cap == idx) {
          final it = items[i];
          seatItems.add(SplitCheckItemModel(
            itemId: it.id,
            name: it.name,
            quantity: it.quantity,
            unitPrice: it.price,
            totalPrice: it.lineTotal,
          ));
        }
      }
      return _buildCheck(
        'seat-$seatNum',
        seatNum,
        'Seat $seatNum',
        seatItems,
        seatNum.isOdd ? 'upi' : 'card',
      );
    });
  }

  SplitCheckModel _buildCheck(
    String id,
    int num,
    String guestName,
    List<SplitCheckItemModel> items,
    String method,
  ) {
    final sub = items.fold<double>(0, (s, i) => s + i.totalPrice);
    final tax = (sub * 0.05).roundToDouble();
    return SplitCheckModel(
      id: id,
      checkNumber: num,
      guestName: guestName,
      items: items,
      subtotal: sub,
      taxAmount: tax,
      discountAmount: 0,
      totalAmount: sub + tax,
      paymentMethod: method,
    );
  }

  void _addCheck() {
    final nextNum = _itemizedChecks.length + 1;
    final letter = String.fromCharCode(64 + nextNum);
    setState(() {
      _itemizedChecks = [
        ..._itemizedChecks,
        _buildCheck('check-$nextNum', nextNum, 'Check $letter', [], 'upi'),
      ];
    });
  }

  void _moveItem(int fromIdx, int itemIdx) {
    if (_itemizedChecks.length < 2) return;
    final toIdx = (fromIdx + 1) % _itemizedChecks.length;
    final from = _itemizedChecks[fromIdx];
    final to = _itemizedChecks[toIdx];
    final moving = from.items[itemIdx];
    final newFrom = [...from.items]..removeAt(itemIdx);
    final newTo = [...to.items, moving];

    setState(() {
      _itemizedChecks = [
        for (var i = 0; i < _itemizedChecks.length; i++)
          if (i == fromIdx)
            _buildCheck(from.id, from.checkNumber, from.guestName, newFrom,
                from.paymentMethod)
          else if (i == toIdx)
            _buildCheck(
                to.id, to.checkNumber, to.guestName, newTo, to.paymentMethod)
          else
            _itemizedChecks[i],
      ];
    });
  }

  Future<void> _settle() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final now = DateTime.now();
      late final List<SplitCheckModel> checks;
      if (_mode == 'equal') {
        final share = (_grandTotal / _paxCount).roundToDouble();
        checks = [
          for (var i = 0; i < _equalPayments.length; i++)
            SplitCheckModel(
              id: 'equal-${i + 1}',
              checkNumber: i + 1,
              guestName: _equalPayments[i].guestName,
              items: const [],
              subtotal: share,
              taxAmount: 0,
              discountAmount: 0,
              totalAmount: share,
              paymentMethod: _equalPayments[i].method,
              isPaid: true,
              paidAt: now,
            ),
        ];
      } else if (_mode == 'itemized') {
        checks = _itemizedChecks
            .map((c) => c.copyWith(isPaid: true, paidAt: now))
            .toList();
      } else {
        checks = _seatChecks
            .map((c) => c.copyWith(isPaid: true, paidAt: now))
            .toList();
      }

      await widget.onSettle(checks);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Split bill failed: $e'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final perPerson = (_grandTotal / _paxCount).round();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(LucideIcons.scissors,
                        color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Split Bill — ${widget.table.name}',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Total Check: ₹${_grandTotal.toStringAsFixed(0)}',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF059669),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(false),
                    icon: const Icon(LucideIcons.x, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Mode switcher
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'equal', label: Text('Equal')),
                  ButtonSegment(value: 'itemized', label: Text('Itemized')),
                  ButtonSegment(value: 'seats', label: Text('Seats')),
                ],
                selected: {_mode},
                onSelectionChanged: (sel) =>
                    setState(() => _mode = sel.first),
              ),
              const SizedBox(height: 14),

              // Body
              Flexible(
                child: SingleChildScrollView(
                  child: _mode == 'equal'
                      ? _buildEqual(perPerson)
                      : _mode == 'itemized'
                          ? _buildCheckList(_itemizedChecks, isItemized: true)
                          : _buildCheckList(_seatChecks, isItemized: false),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 16,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _submitting ? null : _settle,
                      icon: _submitting
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(LucideIcons.checkCircle2, size: 16),
                      label: Text(
                        'Settle & Close (₹${_grandTotal.toStringAsFixed(0)})',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6D28D9),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEqual(int perPerson) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F3FF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFDDD6FE)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Guests ($_paxCount)',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF5B21B6),
                  ),
                ),
              ),
              for (final n in [2, 3, 4, 5, 6])
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: InkWell(
                    onTap: () => setState(() {
                      _paxCount = n;
                      _rebuildEqual();
                    }),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _paxCount == n
                            ? const Color(0xFF6D28D9)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFDDD6FE)),
                      ),
                      child: Text(
                        '$n',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _paxCount == n
                              ? Colors.white
                              : const Color(0xFF5B21B6),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < _equalPayments.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: context.surfaceMutedColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_equalPayments[i].guestName} • ₹$perPerson',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                ),
                _MethodToggle(
                  selected: _equalPayments[i].method,
                  onChanged: (m) => setState(() {
                    _equalPayments[i] = (
                      guestName: _equalPayments[i].guestName,
                      method: m,
                    );
                  }),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCheckList(List<SplitCheckModel> checks,
      {required bool isItemized}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isItemized)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _addCheck,
              icon: const Icon(LucideIcons.plus, size: 15),
              label: const Text('Add Check'),
            ),
          ),
        for (var cIdx = 0; cIdx < checks.length; cIdx++) ...[
          Builder(builder: (_) {
            final c = checks[cIdx];
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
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
                          c.guestName,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        '₹${c.totalAmount.toStringAsFixed(0)}',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (c.items.isEmpty)
                    Text(
                      'No items assigned',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: context.mutedTextColor,
                      ),
                    )
                  else
                    for (var iIdx = 0; iIdx < c.items.length; iIdx++)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${c.items[iIdx].quantity}x ${c.items[iIdx].name}',
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(fontSize: 12),
                            ),
                          ),
                          Text(
                            '₹${c.items[iIdx].totalPrice.toStringAsFixed(0)}',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (isItemized && checks.length > 1)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _moveItem(cIdx, iIdx),
                              icon: const Icon(LucideIcons.arrowRight, size: 14),
                            ),
                        ],
                      ),
                  const SizedBox(height: 8),
                  _MethodToggle(
                    selected: c.paymentMethod,
                    onChanged: (m) => setState(() {
                      if (isItemized) {
                        _itemizedChecks[cIdx] = c.copyWith(paymentMethod: m);
                      } else {
                        _seatChecks[cIdx] = c.copyWith(paymentMethod: m);
                      }
                    }),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }
}

class _MethodToggle extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onChanged;

  const _MethodToggle({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final m in ['cash', 'upi', 'card'])
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: InkWell(
              onTap: () => onChanged(m),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: selected == m
                      ? const Color(0xFF4F46E5)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: selected == m
                        ? const Color(0xFF4F46E5)
                        : const Color(0xFFCBD5E1),
                  ),
                ),
                child: Text(
                  m.toUpperCase(),
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: selected == m
                        ? Colors.white
                        : const Color(0xFF475569),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
