import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../financial/data/financial_models.dart';
import '../../data/rooms_models.dart';
import '../../data/rooms_service.dart';

// ── 1. Add / Edit Room Sheet ─────────────────────────────────────────────────
class RoomFormSheet extends StatefulWidget {
  final String restaurantId;
  final RoomsService service;
  final Map<String, dynamic>? initialRoom;
  final VoidCallback onSaved;

  const RoomFormSheet({
    super.key,
    required this.restaurantId,
    required this.service,
    this.initialRoom,
    required this.onSaved,
  });

  @override
  State<RoomFormSheet> createState() => _RoomFormSheetState();
}

class _RoomFormSheetState extends State<RoomFormSheet> {
  final _nameCtrl = TextEditingController();
  final _capCtrl = TextEditingController(text: '2');
  final _priceCtrl = TextEditingController(text: '2000');
  String _status = 'available';
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.initialRoom != null;

  @override
  void initState() {
    super.initState();
    final r = widget.initialRoom;
    if (r != null) {
      _nameCtrl.text = (r['name'] ?? '').toString();
      _capCtrl.text = asRoomInt(r['capacity'] ?? 2).toString();
      final p = asRoomDouble(r['price']);
      _priceCtrl.text = p % 1 == 0 ? p.toInt().toString() : p.toString();
      final st = (r['status'] ?? 'available').toString().toLowerCase();
      _status = ['available', 'occupied', 'cleaning', 'maintenance'].contains(st)
          ? st
          : 'available';
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _capCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final cap = int.tryParse(_capCtrl.text.trim()) ?? 0;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? -1;
    if (name.isEmpty) {
      setState(() => _error = 'Room name is required.');
      return;
    }
    if (cap < 1) {
      setState(() => _error = 'Capacity must be at least 1 guest.');
      return;
    }
    if (!price.isFinite || price < 0) {
      setState(() => _error = 'Enter a valid nightly rate.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.saveRoom(
        restaurantId: widget.restaurantId,
        existingId: widget.initialRoom?['id']?.toString(),
        name: name,
        capacity: cap,
        price: price,
        status: _status,
      );
      if (!mounted) return;
      widget.onSaved();
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save room: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sheetHandle(context),
              const SizedBox(height: 12),
              Text(
                _isEdit ? 'Edit Room' : 'Add New Room',
                style: GoogleFonts.poppins(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Room Name / Number *',
                  prefixIcon: Icon(LucideIcons.bedDouble, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _capCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Capacity',
                        prefixIcon: Icon(LucideIcons.users, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Rate / Night (₹)',
                        prefixIcon: Icon(LucideIcons.indianRupee, size: 18),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(
                  labelText: 'Status',
                  prefixIcon: Icon(LucideIcons.tag, size: 18),
                ),
                items: const [
                  DropdownMenuItem(value: 'available', child: Text('Available')),
                  DropdownMenuItem(value: 'occupied', child: Text('Occupied')),
                  DropdownMenuItem(value: 'cleaning', child: Text('Cleaning')),
                  DropdownMenuItem(value: 'maintenance', child: Text('Maintenance')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _status = v);
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: GoogleFonts.inter(fontSize: 12, color: SwadeshiFinColors.rose),
                ),
              ],
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: SwadeshiFinColors.navy,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  _saving ? 'Saving...' : (_isEdit ? 'Save Changes' : 'Add Room'),
                  style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 2. Check-In / Reserve Sheet ──────────────────────────────────────────────
class RoomCheckInSheet extends StatefulWidget {
  final String restaurantId;
  final RoomsService service;
  final Map<String, dynamic> room;
  final bool defaultCheckInNow;
  final VoidCallback onSaved;

  const RoomCheckInSheet({
    super.key,
    required this.restaurantId,
    required this.service,
    required this.room,
    required this.defaultCheckInNow,
    required this.onSaved,
  });

  @override
  State<RoomCheckInSheet> createState() => _RoomCheckInSheetState();
}

class _RoomCheckInSheetState extends State<RoomCheckInSheet> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  late bool _checkInNow;
  late DateTime _startDate;
  late DateTime _endDate;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final isMaint = (widget.room['status'] ?? '').toString().toLowerCase() == 'maintenance';
    _checkInNow = isMaint ? false : widget.defaultCheckInNow;
    final today = DateTime.now();
    _startDate = _checkInNow
        ? DateTime(today.year, today.month, today.day)
        : DateTime(today.year, today.month, today.day).add(const Duration(days: 1));
    _endDate = _startDate.add(const Duration(days: 1));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool isStart) async {
    final initial = isStart ? _startDate : _endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
        if (!_endDate.isAfter(_startDate)) {
          _endDate = _startDate.add(const Duration(days: 1));
        }
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Guest name is required.');
      return;
    }
    final startDay = DateTime(_startDate.year, _startDate.month, _startDate.day);
    final endDay = DateTime(_endDate.year, _endDate.month, _endDate.day);
    if (!endDay.isAfter(startDay)) {
      setState(() => _error = 'Check-out date must be after check-in date.');
      return;
    }
    final isMaint = (widget.room['status'] ?? '').toString().toLowerCase() == 'maintenance';
    if (_checkInNow && isMaint) {
      setState(() => _error = 'Cannot check in while room is under maintenance.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.checkInOrReserve(
        restaurantId: widget.restaurantId,
        room: widget.room,
        customerName: _nameCtrl.text.trim(),
        customerPhone: _phoneCtrl.text.trim(),
        customerEmail: _emailCtrl.text.trim(),
        startDate: _startDate,
        endDate: _endDate,
        notes: _notesCtrl.text.trim(),
        checkInNow: _checkInNow,
      );
      if (!mounted) return;
      widget.onSaved();
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save booking: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final nights = calcStayNights(_startDate, _endDate);
    final rate = asRoomDouble(widget.room['price']);
    final estRoomTotal = nights * rate;
    final df = DateFormat('dd MMM');

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sheetHandle(context),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.room['name']?.toString() ?? 'Room',
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  Text(
                    '${fmtRoomInr(rate)}/N',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: SwadeshiFinColors.emerald,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Segmented Check-In vs Reserve switch
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: context.surfaceMutedColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _segOption(
                        context,
                        label: 'Check In Now',
                        active: _checkInNow,
                        color: SwadeshiFinColors.emerald,
                        onTap: () {
                          final isMaint =
                              (widget.room['status'] ?? '').toString().toLowerCase() == 'maintenance';
                          if (isMaint) {
                            setState(() => _error = 'Check-in disabled while room is in maintenance.');
                            return;
                          }
                          setState(() {
                            _checkInNow = true;
                            final now = DateTime.now();
                            final today = DateTime(now.year, now.month, now.day);
                            if (_startDate.isAfter(today)) {
                              _startDate = today;
                              if (!_endDate.isAfter(_startDate)) {
                                _endDate = _startDate.add(const Duration(days: 1));
                              }
                            }
                            _error = null;
                          });
                        },
                      ),
                    ),
                    Expanded(
                      child: _segOption(
                        context,
                        label: 'Reserve Later',
                        active: !_checkInNow,
                        color: SwadeshiFinColors.navy,
                        onTap: () => setState(() => _checkInNow = false),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Guest Name *',
                  prefixIcon: Icon(LucideIcons.user, size: 18),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Mobile Number',
                  prefixIcon: Icon(LucideIcons.phone, size: 18),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDate(true),
                      icon: const Icon(LucideIcons.calendar, size: 15),
                      label: Text('In: ${df.format(_startDate)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDate(false),
                      icon: const Icon(LucideIcons.calendarCheck, size: 15),
                      label: Text('Out: ${df.format(_endDate)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes / Special Requests',
                  prefixIcon: Icon(LucideIcons.stickyNote, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: SwadeshiFinColors.navy.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$nights night${nights == 1 ? "" : "s"} estimate',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      fmtRoomInr(estRoomTotal),
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: SwadeshiFinColors.navy,
                      ),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: GoogleFonts.inter(fontSize: 12, color: SwadeshiFinColors.rose),
                ),
              ],
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _saving ? null : _submit,
                icon: Icon(
                  _checkInNow ? LucideIcons.logIn : LucideIcons.calendarPlus,
                  size: 16,
                ),
                label: Text(
                  _saving
                      ? 'Saving...'
                      : (_checkInNow ? 'Confirm Check-In' : 'Confirm Reservation'),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      _checkInNow ? SwadeshiFinColors.emerald : SwadeshiFinColors.navy,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 3. Room Food Order Sheet (REAL menu_items using `is_veg`) ────────────────
class RoomFoodOrderSheet extends StatefulWidget {
  final String restaurantId;
  final RoomsService service;
  final Map<String, dynamic> room;
  final Map<String, dynamic>? reservation;
  final List<Map<String, dynamic>> menuItems;
  final VoidCallback onOrderPlaced;

  const RoomFoodOrderSheet({
    super.key,
    required this.restaurantId,
    required this.service,
    required this.room,
    required this.reservation,
    required this.menuItems,
    required this.onOrderPlaced,
  });

  @override
  State<RoomFoodOrderSheet> createState() => _RoomFoodOrderSheetState();
}

class _RoomFoodOrderSheetState extends State<RoomFoodOrderSheet> {
  final _searchCtrl = TextEditingController();
  final Map<String, int> _qty = {};
  String _category = 'All';
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> get _categories {
    final set = <String>{'All'};
    for (final m in widget.menuItems) {
      final c = (m['category'] ?? '').toString().trim();
      if (c.isNotEmpty) set.add(c);
    }
    return set.toList();
  }

  List<Map<String, dynamic>> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    return widget.menuItems.where((m) {
      if (_category != 'All' && (m['category'] ?? '').toString() != _category) {
        return false;
      }
      if (q.isEmpty) return true;
      return (m['name'] ?? '').toString().toLowerCase().contains(q) ||
          (m['description'] ?? '').toString().toLowerCase().contains(q);
    }).toList();
  }

  int get _cartCount => _qty.values.fold(0, (a, b) => a + b);

  double get _cartTotal {
    var sum = 0.0;
    for (final m in widget.menuItems) {
      final id = m['id'].toString();
      final q = _qty[id] ?? 0;
      if (q > 0) sum += asRoomDouble(m['price']) * q;
    }
    return sum;
  }

  Future<void> _submitOrder() async {
    final cart = <Map<String, dynamic>>[];
    for (final m in widget.menuItems) {
      final id = m['id'].toString();
      final q = _qty[id] ?? 0;
      if (q > 0) {
        cart.add({
          'menuItemId': id,
          'name': m['name'].toString(),
          'price': asRoomDouble(m['price']),
          'quantity': q,
        });
      }
    }
    if (cart.isEmpty) return;

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.service.placeRoomFoodOrder(
        restaurantId: widget.restaurantId,
        room: widget.room,
        reservation: widget.reservation,
        cartItems: cart,
      );
      if (!mounted) return;
      widget.onOrderPlaced();
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Order failed: $e';
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    final guestName = (widget.reservation?['customer_name'] ?? 'Room Guest').toString();

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sheetHandle(context),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: SwadeshiFinColors.orange.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          LucideIcons.utensilsCrossed,
                          size: 18,
                          color: SwadeshiFinColors.orange,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Room Service • ${widget.room['name']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: context.textColor,
                              ),
                            ),
                            Text(
                              'Guest: $guestName • Charges post to room folio',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(LucideIcons.x, size: 19),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search dishes...',
                      prefixIcon: const Icon(LucideIcons.search, size: 17),
                      isDense: true,
                      filled: true,
                      fillColor: context.surfaceMutedColor,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 34,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final cat = _categories[i];
                        final active = cat == _category;
                        return ChoiceChip(
                          label: Text(cat),
                          selected: active,
                          selectedColor: SwadeshiFinColors.navy,
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : context.textColor,
                          ),
                          onSelected: (_) => setState(() => _category = cat),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: context.borderColor),
            Expanded(
              child: widget.menuItems.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No available menu items loaded. Check your connection or Menu Management.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(color: context.mutedTextColor, fontSize: 13),
                        ),
                      ),
                    )
                  : items.isEmpty
                      ? Center(
                          child: Text(
                            'No dishes match your filter.',
                            style: GoogleFonts.inter(color: context.mutedTextColor, fontSize: 13),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final item = items[idx];
                            final id = item['id'].toString();
                            final q = _qty[id] ?? 0;
                            final isVeg = item['is_veg'];
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: q > 0
                                    ? SwadeshiFinColors.orange.withValues(alpha: 0.06)
                                    : context.surfaceMutedColor.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: q > 0
                                      ? SwadeshiFinColors.orange.withValues(alpha: 0.5)
                                      : context.borderColor,
                                ),
                              ),
                              child: Row(
                                children: [
                                  if (isVeg is bool)
                                    Container(
                                      width: 14,
                                      height: 14,
                                      margin: const EdgeInsets.only(right: 8),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: isVeg
                                              ? SwadeshiFinColors.emerald
                                              : SwadeshiFinColors.rose,
                                          width: 1.5,
                                        ),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                      child: Center(
                                        child: Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: isVeg
                                                ? SwadeshiFinColors.emerald
                                                : SwadeshiFinColors.rose,
                                          ),
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item['name']?.toString() ?? 'Item',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.inter(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: context.textColor,
                                          ),
                                        ),
                                        Text(
                                          '${fmtRoomInr(asRoomDouble(item['price']))} • ${item['category'] ?? ''}',
                                          style: GoogleFonts.inter(
                                            fontSize: 11.5,
                                            color: context.mutedTextColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (q == 0)
                                    OutlinedButton(
                                      onPressed: () => setState(() => _qty[id] = 1),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: SwadeshiFinColors.orange,
                                        side: const BorderSide(color: SwadeshiFinColors.orange),
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                        minimumSize: const Size(0, 32),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: const Text('ADD', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                                    )
                                  else
                                    Container(
                                      decoration: BoxDecoration(
                                        color: SwadeshiFinColors.orange,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                            padding: EdgeInsets.zero,
                                            onPressed: () => setState(() {
                                              if (q <= 1) {
                                                _qty.remove(id);
                                              } else {
                                                _qty[id] = q - 1;
                                              }
                                            }),
                                            icon: const Icon(LucideIcons.minus, size: 14, color: Colors.white),
                                          ),
                                          Text(
                                            '$q',
                                            style: GoogleFonts.inter(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                          IconButton(
                                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                            padding: EdgeInsets.zero,
                                            onPressed: () => setState(() => _qty[id] = q + 1),
                                            icon: const Icon(LucideIcons.plus, size: 14, color: Colors.white),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text(
                  _error!,
                  style: GoogleFonts.inter(fontSize: 12, color: SwadeshiFinColors.rose),
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: ElevatedButton(
                  onPressed: (_cartCount == 0 || _submitting) ? null : _submitOrder,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SwadeshiFinColors.emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        _cartCount == 0 ? 'Add items to order' : '$_cartCount item${_cartCount == 1 ? "" : "s"} • ${fmtRoomInr(_cartTotal)}',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 13.5),
                      ),
                      const Spacer(),
                      Text(
                        _submitting ? 'Sending...' : 'Send to Kitchen',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                      const SizedBox(width: 6),
                      const Icon(LucideIcons.chefHat, size: 16),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── 4. Room Checkout & Billing Sheet (Full 1:1 Parity: Food + Extra Activities + Promo + Discount + Service Charge) ──
const List<({String name, double amount})> kQuickRoomActivities = [
  (name: 'Jungle Safari', amount: 2500),
  (name: 'Spa & Massage', amount: 1500),
  (name: 'Campfire / Bonfire', amount: 800),
  (name: 'Laundry', amount: 300),
  (name: 'Extra Mattress', amount: 600),
  (name: 'Airport Pickup', amount: 1200),
  (name: 'Late Checkout', amount: 500),
  (name: 'Minibar', amount: 400),
];

class RoomCheckoutSheet extends StatefulWidget {
  final String restaurantId;
  final RoomsService service;
  final Map<String, dynamic> room;
  final Map<String, dynamic> reservation;
  final List<Map<String, dynamic>> roomFoodOrders;
  final List<Map<String, dynamic>> posOrders;
  final List<Map<String, dynamic>> activePromotions;
  final VoidCallback onCheckedOut;

  const RoomCheckoutSheet({
    super.key,
    required this.restaurantId,
    required this.service,
    required this.room,
    required this.reservation,
    required this.roomFoodOrders,
    required this.posOrders,
    this.activePromotions = const [],
    required this.onCheckedOut,
  });

  @override
  State<RoomCheckoutSheet> createState() => _RoomCheckoutSheetState();
}

class _RoomCheckoutSheetState extends State<RoomCheckoutSheet> {
  final _discountCtrl = TextEditingController(text: '0');
  final _activityNameCtrl = TextEditingController();
  final _activityAmtCtrl = TextEditingController();
  final _promoCtrl = TextEditingController();
  final _svcPctCtrl = TextEditingController(text: '5');

  final List<Map<String, dynamic>> _additionalCharges = [];
  late int _nights;
  late int _bookedNights;
  late int _actualNights;
  String _discountType = 'none'; // none | fixed | percent
  bool _serviceChargeEnabled = false;
  String _method = 'cash';
  Map<String, dynamic>? _appliedPromo;
  bool _validatingPromo = false;
  String? _promoError;
  String? _pendingBillingId;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final start = DateTime.tryParse((widget.reservation['start_time'] ?? '').toString()) ??
        DateTime.now();
    final end = DateTime.tryParse((widget.reservation['end_time'] ?? '').toString()) ??
        start.add(const Duration(days: 1));
    _bookedNights = calcStayNights(start, end);
    _actualNights = calcStayNights(start, DateTime.now());
    _nights = _bookedNights;
  }

  @override
  void dispose() {
    _discountCtrl.dispose();
    _activityNameCtrl.dispose();
    _activityAmtCtrl.dispose();
    _promoCtrl.dispose();
    _svcPctCtrl.dispose();
    super.dispose();
  }

  void _addAdditionalCharge() {
    final name = _activityNameCtrl.text.trim();
    final amt = double.tryParse(_activityAmtCtrl.text.trim()) ?? 0;
    if (name.isEmpty || !amt.isFinite || amt <= 0) {
      setState(() => _error = 'Enter activity name and positive amount.');
      return;
    }
    setState(() {
      _additionalCharges.add({'name': name, 'amount': amt});
      _activityNameCtrl.clear();
      _activityAmtCtrl.clear();
      _error = null;
    });
  }

  Future<void> _applyPromo(double subtotal, {String? codeOverride}) async {
    final code = (codeOverride ?? _promoCtrl.text).trim().toUpperCase();
    if (code.isEmpty) {
      setState(() => _promoError = 'Enter a promo code.');
      return;
    }
    setState(() {
      _validatingPromo = true;
      _promoError = null;
      _promoCtrl.text = code;
    });
    final res = await widget.service.validatePromoCode(
      restaurantId: widget.restaurantId,
      code: code,
      orderSubtotal: subtotal,
    );
    if (!mounted) return;
    setState(() {
      _validatingPromo = false;
      if (res.valid && res.promotion != null) {
        _appliedPromo = res.promotion;
        _promoError = null;
      } else {
        _promoError = res.error ?? 'Invalid promo code.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final roomId = widget.room['id'].toString();
    final resId = widget.reservation['id'].toString();
    final rate = asRoomDouble(widget.room['price']);
    final roomCharges = rate * _nights;

    final roomFoods = widget.roomFoodOrders.where((f) {
      final st = (f['status'] ?? '').toString().toLowerCase();
      return f['room_id'].toString() == roomId && st != 'cancelled' && st != 'completed';
    }).toList();
    final linkedOrderIds = roomFoods
        .map((f) => (f['order_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();
    final unlinkedPos = widget.posOrders.where((o) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      return st != 'cancelled' &&
          (o['reservation_id'] ?? '').toString() == resId &&
          (o['payment_status'] ?? '').toString() == 'Pending - Room Charge' &&
          !linkedOrderIds.contains((o['id'] ?? '').toString());
    }).toList();

    final roomFoodSum = roomFoods.fold<double>(0, (s, f) => s + asRoomDouble(f['total']));
    final posFoodSum = unlinkedPos.fold<double>(0, (s, o) => s + asRoomDouble(o['total']));
    final foodTotal = roomFoodSum + posFoodSum;
    final extrasTotal = _additionalCharges.fold<double>(
      0,
      (s, c) => s + asRoomDouble(c['amount']),
    );
    final subtotal = roomCharges + foodTotal + extrasTotal;

    final rawDiscountVal = (double.tryParse(_discountCtrl.text.trim()) ?? 0).clamp(0, double.infinity).toDouble();
    final manualDiscount = _discountType == 'percent'
        ? (subtotal * rawDiscountVal.clamp(0, 100) / 100)
        : _discountType == 'fixed'
            ? rawDiscountVal.clamp(0, subtotal).toDouble()
            : 0.0;

    final promoPct = asRoomDouble(_appliedPromo?['discount_percentage']);
    final promoAmt = asRoomDouble(_appliedPromo?['discount_amount']);
    final promoDiscount = _appliedPromo == null
        ? 0.0
        : (promoPct > 0 ? subtotal * promoPct / 100 : promoAmt).clamp(0, subtotal).toDouble();

    final totalDiscount = (manualDiscount + promoDiscount).clamp(0, subtotal).toDouble();
    final svcPct = (double.tryParse(_svcPctCtrl.text.trim()) ?? 0).clamp(0, 50).toDouble();
    final serviceCharge = _serviceChargeEnabled
        ? ((subtotal - totalDiscount) * svcPct / 100)
        : 0.0;
    final grandTotal = (subtotal - totalDiscount + serviceCharge).clamp(0, double.infinity).toDouble();
    final foodIds = roomFoods.map((f) => f['id'].toString()).toList();
    final billedPosIds = <String>{
      ...linkedOrderIds,
      ...unlinkedPos.map((o) => o['id'].toString()),
    }.toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.6,
      maxChildSize: 0.96,
      expand: false,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Column(
                  children: [
                    _sheetHandle(context),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Checkout • ${widget.room['name']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.textColor,
                                ),
                              ),
                              Text(
                                (widget.reservation['customer_name'] ?? 'Guest').toString(),
                                style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(LucideIcons.x, size: 19),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: context.borderColor),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    // 1. Nights stepper + elapsed helper
                    _sectionCard(
                      context,
                      icon: LucideIcons.bedDouble,
                      title: 'Room Stay',
                      accent: const Color(0xFF1D4ED8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Nights Stayed',
                                style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                              const Spacer(),
                              IconButton(
                                onPressed: _nights > 1 ? () => setState(() => _nights--) : null,
                                icon: const Icon(LucideIcons.minusCircle, size: 20),
                              ),
                              Text('$_nights', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w800)),
                              IconButton(
                                onPressed: () => setState(() => _nights++),
                                icon: const Icon(LucideIcons.plusCircle, size: 20),
                              ),
                            ],
                          ),
                          Text(
                            '$_nights × ${fmtRoomInr(rate)} = ${fmtRoomInr(roomCharges, exact: true)}',
                            style: GoogleFonts.inter(fontSize: 11.5, color: context.mutedTextColor),
                          ),
                          if (_actualNights > _bookedNights)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                onPressed: () => setState(
                                  () => _nights = _nights == _actualNights ? _bookedNights : _actualNights,
                                ),
                                child: Text(
                                  _nights == _actualNights
                                      ? 'Switch back to booked ($_bookedNights N)'
                                      : 'Elapsed $_actualNights N since check-in — tap to use',
                                  style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: SwadeshiFinColors.orange),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 2. Food & Room Service (Itemized)
                    _sectionCard(
                      context,
                      icon: LucideIcons.utensilsCrossed,
                      title: 'Food & Room Service',
                      accent: SwadeshiFinColors.orange,
                      trailing: fmtRoomInr(foodTotal, exact: true),
                      child: (roomFoods.isEmpty && unlinkedPos.isEmpty)
                          ? Text(
                              'No pending food orders on this room.',
                              style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ...roomFoods.map((fo) {
                                  final items = fo['items'] is List ? fo['items'] as List : const [];
                                  final summary = items.isNotEmpty
                                      ? items
                                          .map((i) => i is Map ? '${i['name']} ×${i['quantity'] ?? 1}' : i.toString())
                                          .join(', ')
                                      : 'Room Service Order';
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 3),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            summary,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(fontSize: 12),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          fmtRoomInr(asRoomDouble(fo['total']), exact: true),
                                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                                ...unlinkedPos.map((po) => Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 3),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              'POS Bill #${po['id'].toString().substring(0, po['id'].toString().length < 6 ? po['id'].toString().length : 6)}',
                                              style: GoogleFonts.inter(fontSize: 12),
                                            ),
                                          ),
                                          Text(
                                            fmtRoomInr(asRoomDouble(po['total']), exact: true),
                                            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700),
                                          ),
                                        ],
                                      ),
                                    )),
                              ],
                            ),
                    ),
                    const SizedBox(height: 10),

                    // 3. Extra Activities & Additional Charges (Jungle Safari, Spa, etc.)
                    _sectionCard(
                      context,
                      icon: LucideIcons.sparkles,
                      title: 'Extra Activities & Charges',
                      accent: const Color(0xFF7C3AED),
                      trailing: extrasTotal > 0 ? '+${fmtRoomInr(extrasTotal, exact: true)}' : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Quick presets (tap to fill):',
                            style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: kQuickRoomActivities.map((p) {
                              return ActionChip(
                                label: Text(
                                  '+ ${p.name} (${fmtRoomInr(p.amount)})',
                                  style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600),
                                ),
                                onPressed: () {
                                  setState(() {
                                    _activityNameCtrl.text = p.name;
                                    _activityAmtCtrl.text = p.amount.toStringAsFixed(0);
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: _activityNameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Activity / Service',
                                    hintText: 'e.g. Jungle Safari',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _activityAmtCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: '₹ Amt',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filled(
                                onPressed: _addAdditionalCharge,
                                style: IconButton.styleFrom(
                                  backgroundColor: const Color(0xFF7C3AED),
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(LucideIcons.plus, size: 18),
                              ),
                            ],
                          ),
                          if (_additionalCharges.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            ..._additionalCharges.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final c = entry.value;
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        c['name'].toString(),
                                        style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    Text(
                                      fmtRoomInr(asRoomDouble(c['amount']), exact: true),
                                      style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700),
                                    ),
                                    IconButton(
                                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                      padding: EdgeInsets.zero,
                                      onPressed: () => setState(() => _additionalCharges.removeAt(idx)),
                                      icon: const Icon(LucideIcons.trash2, size: 15, color: SwadeshiFinColors.rose),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 4. Promo Code
                    _sectionCard(
                      context,
                      icon: LucideIcons.tag,
                      title: 'Promo Code',
                      accent: SwadeshiFinColors.emerald,
                      child: _appliedPromo != null
                          ? Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${_appliedPromo!['code'] ?? _promoCtrl.text} applied (-${fmtRoomInr(promoDiscount, exact: true)})',
                                    style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: SwadeshiFinColors.emerald),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => setState(() {
                                    _appliedPromo = null;
                                    _promoCtrl.clear();
                                  }),
                                  icon: const Icon(LucideIcons.x, size: 16),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (widget.activePromotions.isNotEmpty) ...[
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: widget.activePromotions.map((p) {
                                      final code = (p['promotion_code'] ?? '').toString();
                                      return ActionChip(
                                        label: Text(code, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700)),
                                        onPressed: _validatingPromo ? null : () => _applyPromo(subtotal, codeOverride: code),
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _promoCtrl,
                                        textCapitalization: TextCapitalization.characters,
                                        decoration: const InputDecoration(
                                          labelText: 'Enter Promo Code',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    ElevatedButton(
                                      onPressed: _validatingPromo ? null : () => _applyPromo(subtotal),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: SwadeshiFinColors.navy,
                                        foregroundColor: Colors.white,
                                      ),
                                      child: Text(_validatingPromo ? '...' : 'Apply'),
                                    ),
                                  ],
                                ),
                                if (_promoError != null) ...[
                                  const SizedBox(height: 4),
                                  Text(_promoError!, style: GoogleFonts.inter(fontSize: 11, color: SwadeshiFinColors.rose)),
                                ],
                              ],
                            ),
                    ),
                    const SizedBox(height: 10),

                    // 5. Discount & Service Charge
                    _sectionCard(
                      context,
                      icon: LucideIcons.percent,
                      title: 'Discount & Service Charge',
                      accent: const Color(0xFFD97706),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 6,
                            children: [
                              ('none', 'No Discount'),
                              ('fixed', 'Flat ₹'),
                              ('percent', 'Percent %'),
                            ].map((pair) {
                              final sel = _discountType == pair.$1;
                              return ChoiceChip(
                                label: Text(pair.$2),
                                selected: sel,
                                selectedColor: SwadeshiFinColors.navy,
                                labelStyle: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: sel ? Colors.white : context.textColor,
                                ),
                                onSelected: (_) => setState(() {
                                  _discountType = pair.$1;
                                  if (pair.$1 == 'none') _discountCtrl.text = '0';
                                }),
                              );
                            }).toList(),
                          ),
                          if (_discountType != 'none') ...[
                            const SizedBox(height: 8),
                            TextField(
                              controller: _discountCtrl,
                              onChanged: (_) => setState(() {}),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: _discountType == 'percent' ? 'Discount (%)' : 'Discount (₹)',
                                isDense: true,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Switch(
                                value: _serviceChargeEnabled,
                                activeThumbColor: SwadeshiFinColors.orange,
                                onChanged: (v) => setState(() => _serviceChargeEnabled = v),
                              ),
                              Expanded(
                                child: Text(
                                  'Service Charge',
                                  style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (_serviceChargeEnabled)
                                SizedBox(
                                  width: 72,
                                  child: TextField(
                                    controller: _svcPctCtrl,
                                    onChanged: (_) => setState(() {}),
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: const InputDecoration(
                                      labelText: '%',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 6. Payment Method
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: ['cash', 'upi', 'card', 'online'].map((m) {
                        final active = _method == m;
                        return ChoiceChip(
                          label: Text(m.toUpperCase()),
                          selected: active,
                          selectedColor: SwadeshiFinColors.navy,
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : context.textColor,
                          ),
                          onSelected: (_) => setState(() => _method = m),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),

                    // 7. High-contrast Swadeshi Navy Bill Summary
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F2547), Color(0xFF1E3A8A), Color(0xFF1D4ED8)],
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          _billLine('Room (${_nights}N × ${fmtRoomInr(rate)})', fmtRoomInr(roomCharges, exact: true)),
                          if (roomFoodSum > 0)
                            _billLine('Room Service Food', fmtRoomInr(roomFoodSum, exact: true)),
                          if (posFoodSum > 0)
                            _billLine('POS Food & Bev', fmtRoomInr(posFoodSum, exact: true)),
                          ..._additionalCharges.map(
                            (c) => _billLine(c['name'].toString(), fmtRoomInr(asRoomDouble(c['amount']), exact: true)),
                          ),
                          if (totalDiscount > 0)
                            _billLine('Discount${promoDiscount > 0 ? " (incl. Promo)" : ""}', '-${fmtRoomInr(totalDiscount, exact: true)}'),
                          if (serviceCharge > 0)
                            _billLine('Service Charge (${svcPct.toStringAsFixed(svcPct % 1 == 0 ? 0 : 1)}%)', fmtRoomInr(serviceCharge, exact: true)),
                          const Divider(color: Colors.white24, height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Total Payable',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white70,
                                ),
                              ),
                              Text(
                                fmtRoomInr(grandTotal, exact: true),
                                style: GoogleFonts.poppins(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: GoogleFonts.inter(fontSize: 12, color: SwadeshiFinColors.rose),
                      ),
                    ],
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: ElevatedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () async {
                            final nav = Navigator.of(context);
                            setState(() {
                              _submitting = true;
                              _error = null;
                            });
                            try {
                              await widget.service.checkoutRoom(
                                restaurantId: widget.restaurantId,
                                room: widget.room,
                                reservation: widget.reservation,
                                daysStayed: _nights,
                                roomCharges: roomCharges,
                                foodOrdersTotal: foodTotal,
                                foodOrderIds: foodIds,
                                billedPosOrderIds: billedPosIds,
                                additionalCharges: _additionalCharges,
                                discountAmount: totalDiscount,
                                serviceCharge: serviceCharge,
                                grandTotal: grandTotal,
                                paymentMethod: _method,
                                appliedPromotionId: _appliedPromo?['id']?.toString(),
                                promoDiscountAmount: promoDiscount,
                                resumeBillingId: _pendingBillingId,
                                onBillingSaved: (savedId) {
                                  _pendingBillingId = savedId;
                                },
                              );
                              if (!mounted) return;
                              widget.onCheckedOut();
                              nav.pop();
                            } catch (e) {
                              if (mounted) {
                                setState(() {
                                  _error = 'Checkout failed: $e';
                                  _submitting = false;
                                });
                              }
                            }
                          },
                    icon: const Icon(LucideIcons.checkCircle2, size: 17),
                    label: Text(
                      _submitting
                          ? 'Completing...'
                          : 'Complete • ${fmtRoomInr(grandTotal, exact: true)}',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: SwadeshiFinColors.emerald,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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

  Widget _billLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(fontSize: 12.5, color: Colors.white70),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
            ),
          ],
        ),
      );
}

// ── 5. Bill Detail Sheet (tap any past bill in Bills tab) ────────────────────
class BillDetailSheet extends StatelessWidget {
  final Map<String, dynamic> billing;

  const BillDetailSheet({super.key, required this.billing});

  @override
  Widget build(BuildContext context) {
    final extras = billing['additional_charges'] is List
        ? billing['additional_charges'] as List
        : const [];
    final foodAmt = asRoomDouble(billing['food_orders_total']);
    final discAmt = asRoomDouble(billing['discount_amount']);
    final svcAmt = asRoomDouble(billing['service_charge']);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      child: Container(
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetHandle(context),
            const SizedBox(height: 12),
            Text(
              (billing['customer_name'] ?? 'Guest').toString(),
              style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Text(
              '${asRoomInt(billing['days_stayed'])} night(s) • ${(billing['payment_method'] ?? 'cash').toString().toUpperCase()}',
              style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _detailRow(context, 'Room Charges', fmtRoomInr(asRoomDouble(billing['room_charges']), exact: true)),
                    if (foodAmt > 0)
                      _detailRow(context, 'Food & Room Service', fmtRoomInr(foodAmt, exact: true)),
                    ...extras.whereType<Map>().map(
                          (e) => _detailRow(
                            context,
                            (e['name'] ?? 'Activity').toString(),
                            fmtRoomInr(asRoomDouble(e['amount']), exact: true),
                          ),
                        ),
                    if (discAmt > 0)
                      _detailRow(context, 'Discount', '-${fmtRoomInr(discAmt, exact: true)}'),
                    if (svcAmt > 0)
                      _detailRow(context, 'Service Charge', fmtRoomInr(svcAmt, exact: true)),
                  ],
                ),
              ),
            ),
            Divider(height: 20, color: context.borderColor),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Total Paid', style: GoogleFonts.poppins(fontSize: 14.5, fontWeight: FontWeight.w700)),
                Text(
                  fmtRoomInr(asRoomDouble(billing['total_amount']), exact: true),
                  style: GoogleFonts.poppins(fontSize: 19, fontWeight: FontWeight.w800, color: SwadeshiFinColors.emerald),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: GoogleFonts.inter(fontSize: 13, color: context.mutedTextColor)),
            ),
            Text(value, style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: context.textColor)),
          ],
        ),
      );
}

Widget _sectionCard(
  BuildContext context, {
  required IconData icon,
  required String title,
  required Color accent,
  String? trailing,
  required Widget child,
}) {
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: context.surfaceMutedColor.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: context.borderColor),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w800, color: accent),
              ),
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

Widget _sheetHandle(BuildContext context) => Center(
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: context.borderColor,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );

Widget _segOption(
  BuildContext context, {
  required String label,
  required bool active,
  required Color color,
  required VoidCallback onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active ? color : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : context.mutedTextColor,
        ),
      ),
    ),
  );
}
