import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/network/supabase_config.dart';
import '../../../../core/offline/connectivity_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../pos/data/qsr_order_checkout_service.dart';

class QsLastOrderInfo {
  final String id;
  final List<({int quantity, String name, double price})> items;
  final double total;
  final DateTime createdAt;

  const QsLastOrderInfo({
    required this.id,
    required this.items,
    required this.total,
    required this.createdAt,
  });
}

/// Matches web `src/components/QuickServe/QSCustomerInput.tsx` & Images 13–15.
class QsCustomerInput extends StatefulWidget {
  final String restaurantId;
  final TextEditingController nameController;
  final TextEditingController phoneController;
  final String currencySymbol;
  final QsrOrderCheckoutService checkoutService;
  final ValueChanged<CustomerLoyaltyLookupResult?> onCustomerResolved;
  final ValueChanged<List<({int quantity, String name, double price})>>?
      onRepeatLastOrder;

  const QsCustomerInput({
    super.key,
    required this.restaurantId,
    required this.nameController,
    required this.phoneController,
    this.currencySymbol = '₹',
    required this.checkoutService,
    required this.onCustomerResolved,
    this.onRepeatLastOrder,
  });

  @override
  State<QsCustomerInput> createState() => _QsCustomerInputState();
}

class _QsCustomerInputState extends State<QsCustomerInput> {
  static final Map<
      String,
      ({
        CustomerLoyaltyLookupResult result,
        QsLastOrderInfo? lastOrder,
        DateTime ts,
      })> _cache = {};

  Timer? _debounce;
  bool _searching = false;
  bool _lookupDone = false;
  bool _expandedLastOrder = false;
  CustomerLoyaltyProfile? _customer;
  QsLastOrderInfo? _lastOrder;
  String? _lastPhoneChecked;

  @override
  void initState() {
    super.initState();
    widget.phoneController.addListener(_onPhoneChanged);
    widget.nameController.addListener(_onNameChanged);
    final initial = QsrOrderCheckoutService.normalizePhone(
      widget.phoneController.text,
    );
    if (initial.length == 10) {
      _scheduleLookup(initial);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.phoneController.removeListener(_onPhoneChanged);
    widget.nameController.removeListener(_onNameChanged);
    super.dispose();
  }

  void _onNameChanged() {
    if (mounted) setState(() {});
  }

  void _onPhoneChanged() {
    final cleaned = QsrOrderCheckoutService.normalizePhone(
      widget.phoneController.text,
    );
    if (cleaned == _lastPhoneChecked) return;
    _lastPhoneChecked = cleaned;

    _debounce?.cancel();
    if (cleaned.length < 10) {
      if (mounted) {
        setState(() {
          _searching = false;
          _lookupDone = false;
          _customer = null;
          _lastOrder = null;
          _expandedLastOrder = false;
        });
      }
      widget.onCustomerResolved(null);
      return;
    }

    _scheduleLookup(cleaned);
  }

  void _scheduleLookup(String phone10) {
    final cacheKey = '${widget.restaurantId}:$phone10';
    final hit = _cache[cacheKey];
    if (hit != null && DateTime.now().difference(hit.ts).inMinutes < 5) {
      _applyResult(hit.result, hit.lastOrder);
      return;
    }
    if (!ConnectivityService().isOnline.value) {
      if (mounted) {
        setState(() {
          _searching = false;
          _lookupDone = true;
          _customer = null;
          _lastOrder = null;
        });
      }
      widget.onCustomerResolved(null);
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted || widget.restaurantId.isEmpty) return;
      setState(() {
        _searching = true;
        _lookupDone = false;
      });
      try {
        final result = await widget.checkoutService.lookupCustomerLoyalty(
          widget.restaurantId,
          phone10,
        );
        QsLastOrderInfo? lastOrder;
        if (result.customer != null) {
          lastOrder = await _fetchLastOrder(phone10);
        }
        _cache[cacheKey] = (
          result: result,
          lastOrder: lastOrder,
          ts: DateTime.now(),
        );
        if (!mounted) return;
        final current = QsrOrderCheckoutService.normalizePhone(
          widget.phoneController.text,
        );
        if (current != phone10) return;
        _applyResult(result, lastOrder);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _searching = false;
          _lookupDone = true;
        });
      }
    });
  }

  void _applyResult(
    CustomerLoyaltyLookupResult result,
    QsLastOrderInfo? lastOrder,
  ) {
    final cust = result.customer;
    setState(() {
      _searching = false;
      _lookupDone = true;
      _customer = cust;
      _lastOrder = lastOrder;
    });
    if (cust != null &&
        cust.name.trim().isNotEmpty &&
        widget.nameController.text.trim().isEmpty) {
      widget.nameController.text = cust.name.trim();
    }
    widget.onCustomerResolved(result);
  }

  Future<QsLastOrderInfo?> _fetchLastOrder(String phone10) async {
    try {
      final row = await SupabaseConfig.runRead(
        () => SupabaseConfig.client
            .from('orders')
            .select('id, items, total, created_at')
            .eq('restaurant_id', widget.restaurantId)
            .eq('customer_phone', phone10)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle(),
      );
      if (row == null) return null;
      final rawItems = row['items'] is List ? row['items'] as List : const [];
      final parsed = <({int quantity, String name, double price})>[];
      final re = RegExp(r'^(\d+)x\s+(.+?)(?:\s+@₹?(\d+(?:\.\d+)?))?$');
      for (final e in rawItems) {
        if (e is String) {
          final clean = e.replaceAll(RegExp(r'\s*\(\[\]\)\s*$'), '').trim();
          final m = re.firstMatch(clean);
          if (m != null) {
            parsed.add((
              quantity: int.tryParse(m.group(1)!) ?? 1,
              name: m.group(2)!.trim(),
              price: m.group(3) != null ? (double.tryParse(m.group(3)!) ?? 0) : 0,
            ));
          } else if (clean.isNotEmpty) {
            parsed.add((quantity: 1, name: clean, price: 0));
          }
        } else if (e is Map) {
          parsed.add((
            quantity: (e['quantity'] as num?)?.toInt() ?? 1,
            name: e['name']?.toString() ?? 'Item',
            price: (e['price'] as num?)?.toDouble() ?? 0,
          ));
        }
      }
      return QsLastOrderInfo(
        id: row['id']?.toString() ?? '',
        items: parsed,
        total: (row['total'] as num?)?.toDouble() ?? 0,
        createdAt: DateTime.tryParse(row['created_at']?.toString() ?? '') ??
            DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  String _relativeAge(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return 'about ${diff.inMinutes}m ago';
    if (diff.inHours < 24) {
      return 'about ${diff.inHours} hour${diff.inHours == 1 ? "" : "s"} ago';
    }
    return DateFormat('dd MMM').format(dt.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final phoneLen =
        QsrOrderCheckoutService.normalizePhone(widget.phoneController.text)
            .length;
    final crmName = (_customer?.name ?? '').trim();
    final curName = widget.nameController.text.trim();
    final nameLocked = _customer != null &&
        crmName.isNotEmpty &&
        curName.toLowerCase() == crmName.toLowerCase();
    final hasConflict = _customer != null &&
        crmName.isNotEmpty &&
        curName.isNotEmpty &&
        curName.toLowerCase() != crmName.toLowerCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'CUSTOMER (OPTIONAL)',
          style: GoogleFonts.inter(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
            color: context.mutedTextColor,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: widget.nameController,
                readOnly: nameLocked,
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: InputDecoration(
                  prefixIcon: Icon(
                    nameLocked ? LucideIcons.lock : LucideIcons.user,
                    size: 15,
                    color: nameLocked
                        ? context.mutedTextColor
                        : const Color(0xFFF97316),
                  ),
                  hintText: _searching ? 'Looking up...' : 'Name',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  filled: true,
                  fillColor: nameLocked
                      ? (isDark
                          ? AppColors.surfaceMutedDark
                          : const Color(0xFFF1F5F9))
                      : context.cardColor,
                  suffixIcon: hasConflict
                      ? TextButton(
                          onPressed: () {
                            widget.nameController.text = crmName;
                          },
                          child: const Text(
                            'Use CRM',
                            style: TextStyle(fontSize: 10),
                          ),
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: nameLocked
                          ? const Color(0xFF86EFAC)
                          : hasConflict
                              ? const Color(0xFFFBBF24)
                              : context.borderColor,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: nameLocked
                          ? const Color(0xFF86EFAC)
                          : hasConflict
                              ? const Color(0xFFFBBF24)
                              : context.borderColor,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: widget.phoneController,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: InputDecoration(
                  prefixIcon: const Icon(
                    LucideIcons.phone,
                    size: 15,
                    color: Color(0xFFF97316),
                  ),
                  suffixIcon: _searching
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                  hintText: 'Phone',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  filled: true,
                  fillColor: context.cardColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: _lookupDone && _customer != null
                          ? const Color(0xFF4ADE80)
                          : _lookupDone && phoneLen == 10 && _customer == null
                              ? const Color(0xFFFBBF24)
                              : context.borderColor,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: _lookupDone && _customer != null
                          ? const Color(0xFF4ADE80)
                          : _lookupDone && phoneLen == 10 && _customer == null
                              ? const Color(0xFFFBBF24)
                              : context.borderColor,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),

        // Existing customer with loyalty points
        if (_customer != null && _customer!.loyaltyPoints > 0) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFF5F3FF), Color(0xFFEEF2FF)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFDDD6FE)),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF6366F1), Color(0xFF1E1B4B)],
                    ),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(LucideIcons.gift,
                      size: 15, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_customer!.loyaltyPoints} pts',
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF312E81),
                        ),
                      ),
                      Text(
                        '${_customer!.visitCount} visits • ${widget.currencySymbol}${_customer!.totalSpent.toStringAsFixed(0)} spent',
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          color: const Color(0xFF6D28D9),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(LucideIcons.star,
                    size: 17, color: Color(0xFFEAB308)),
              ],
            ),
          ),
        ] else if (_customer != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.userCheck,
                    size: 16, color: Color(0xFF059669)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Welcome back, ${_customer!.name.isNotEmpty ? _customer!.name : "Customer"}! (${_customer!.visitCount} visits)',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF065F46),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else if (_lookupDone && phoneLen == 10 && !_searching) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.userPlus,
                    size: 15, color: Color(0xFFD97706)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'New Customer — will be enrolled in loyalty on order',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Last order repeat banner
        if (_customer != null && _lastOrder != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFFF7ED), Color(0xFFFFF1F2)],
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: const Color(0xFFFED7AA)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    InkWell(
                      onTap: () => setState(
                          () => _expandedLastOrder = !_expandedLastOrder),
                      child: Row(
                        children: [
                          Icon(
                            _expandedLastOrder
                                ? LucideIcons.chevronDown
                                : LucideIcons.chevronRight,
                            size: 15,
                            color: const Color(0xFFC2410C),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Last Order • ${widget.currencySymbol}${_lastOrder!.total.toStringAsFixed(0)}',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF9A3412),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _relativeAge(_lastOrder!.createdAt),
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    if (widget.onRepeatLastOrder != null) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () =>
                            widget.onRepeatLastOrder!(_lastOrder!.items),
                        child: Text(
                          'Repeat',
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFFEA580C),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (_expandedLastOrder) ...[
                  const SizedBox(height: 6),
                  const Divider(height: 1),
                  const SizedBox(height: 6),
                  ..._lastOrder!.items.map(
                    (it) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${it.quantity}x ${it.name}',
                              style: GoogleFonts.inter(fontSize: 11),
                            ),
                          ),
                          Text(
                            '${widget.currencySymbol}${(it.price * it.quantity).toStringAsFixed(0)}',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: context.mutedTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
