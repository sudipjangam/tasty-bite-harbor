import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_theme.dart';
import '../data/menu_management_service.dart';
import '../models/menu_item_model.dart';
import 'widgets/add_edit_menu_item_sheet.dart';
import 'widgets/ai_menu_import_dialog.dart';
import 'widgets/category_picker_sheet.dart';
import 'widgets/menu_helpers.dart';

/// 1:1 mirror of web `src/components/Menu/MenuGrid.tsx` + `MobileMenuView.tsx`
/// matching screenshots 1 (List), 2–3 (Add/Edit), 4 (Grid), and 5 (AI Import).
class MenuManagementScreen extends StatefulWidget {
  final String restaurantId;
  final String restaurantName;
  final List<MenuItem>? initialItems;
  final List<String>? initialCategories;
  final MenuManagementService? service;

  const MenuManagementScreen({
    super.key,
    this.restaurantId = '',
    this.restaurantName = '',
    this.initialItems,
    this.initialCategories,
    this.service,
  });

  @override
  State<MenuManagementScreen> createState() => _MenuManagementScreenState();
}

class _MenuManagementScreenState extends State<MenuManagementScreen> {
  final _searchCtrl = TextEditingController();
  late final MenuManagementService _service =
      widget.service ?? MenuManagementService();

  List<MenuItem> _items = [];
  List<CategoryMetaModel> _categoryMetas = [];
  List<String> _extraCategories = [];
  bool _isLoading = false;
  String _activeCategory = 'all'; // 'all' | 'veg' | 'non-veg' | 'special' | <cat>
  bool _isGridView = false;

  RealtimeChannel? _channel;
  Timer? _debounce;

  String get _rid {
    final fromCtrl = AccessController().restaurantId?.trim() ?? '';
    if (fromCtrl.isNotEmpty) return fromCtrl;
    return widget.restaurantId.trim();
  }

  String get _restaurantName {
    final fromCtrl = AccessController().restaurantName?.trim() ?? '';
    if (fromCtrl.isNotEmpty) return fromCtrl;
    return widget.restaurantName.trim().isNotEmpty
        ? widget.restaurantName.trim()
        : 'SwadeshiPOS';
  }

  @override
  void initState() {
    super.initState();
    ConnectivityService().wakeRevision.addListener(_onWake);
    if (widget.initialItems != null) {
      _items = [...widget.initialItems!];
      _extraCategories = [...?widget.initialCategories];
    } else {
      _loadAll();
      _subscribeRealtime();
    }
  }

  @override
  void dispose() {
    ConnectivityService().wakeRevision.removeListener(_onWake);
    _debounce?.cancel();
    _unsubscribeRealtime();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onWake() {
    if (!mounted || widget.initialItems != null) return;
    _subscribeRealtime();
    unawaited(_loadAll());
  }

  void _unsubscribeRealtime() {
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(SupabaseConfig.client.removeChannel(ch));
    }
  }

  void _subscribeRealtime() {
    final rid = _rid;
    if (rid.isEmpty) return;
    _unsubscribeRealtime();

    final ch = SupabaseConfig.client.channel('menu-mgmt-$rid');
    _channel = ch;
    ch
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'menu_items',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'restaurant_id',
            value: rid,
          ),
          callback: (_) {
            if (!identical(_channel, ch)) return;
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 450), () {
              if (mounted) unawaited(_loadAll(silent: true));
            });
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'menu_item_variants',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'restaurant_id',
            value: rid,
          ),
          callback: (_) {
            if (!identical(_channel, ch)) return;
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 450), () {
              if (mounted) unawaited(_loadAll(silent: true));
            });
          },
        )
        .subscribe();
  }

  Future<void> _loadAll({bool silent = false}) async {
    final rid = _rid;
    if (rid.isEmpty) return;
    if (!silent && mounted) setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _service.fetchMenuItems(rid),
        _service.fetchCategories(rid),
      ]);
      if (!mounted) return;
      final fetchedItems = results[0] as List<MenuItem>;
      final fetchedCats = results[1] as List<CategoryMetaModel>;
      setState(() {
        _items = fetchedItems;
        _categoryMetas = fetchedCats;
        _extraCategories = fetchedCats.map((c) => c.name).toList();
      });
    } finally {
      if (!silent && mounted) setState(() => _isLoading = false);
    }
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? AppColors.destructive : const Color(0xFF047857),
      ),
    );
  }

  List<String> _allCategories(Map<String, List<MenuItem>> grouped) {
    final set = <String>{...grouped.keys, ..._extraCategories};
    return set.toList();
  }

  Future<void> _toggleAvailability(MenuItem item) async {
    final newStatus = !item.isAvailable;
    setState(() {
      _items = _items
          .map((e) => e.id == item.id ? e.copyWith(isAvailable: newStatus) : e)
          .toList();
    });
    if (widget.initialItems != null) return;
    try {
      await _service.toggleAvailability(itemId: item.id, newStatus: newStatus);
      _toast(
        'Availability updated to ${newStatus ? "In Stock" : "Out of Stock"}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _items = _items
            .map((e) =>
                e.id == item.id ? e.copyWith(isAvailable: !newStatus) : e)
            .toList();
      });
      _toast('Failed to update availability: $e', isError: true);
    }
  }

  Future<void> _confirmDelete(MenuItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Menu Item'),
        content: Text('Delete "${item.name}" from your menu?'),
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
    if (ok != true) return;
    try {
      if (widget.initialItems == null) {
        await _service.deleteMenuItem(item.id);
      }
      if (!mounted) return;
      setState(() => _items.removeWhere((e) => e.id == item.id));
      _toast('Menu item deleted successfully');
    } catch (e) {
      _toast('Failed to delete item: $e', isError: true);
    }
  }

  Future<void> _handleCleanupDuplicates(List<List<MenuItem>> groups) async {
    final copies = countDuplicateCopies(groups);
    if (copies == 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clean Up Duplicates'),
        content: Text(
          'Found $copies duplicate copy/copies across ${groups.length} dishes. Delete duplicate copies and keep originals?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
            ),
            child: const Text('Clean Up'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final removed = await _service.cleanupDuplicates(groups);
      _toast('Removed $removed duplicate menu item(s).');
      await _loadAll(silent: true);
    } catch (e) {
      _toast('Cleanup failed: $e', isError: true);
    }
  }

  void _openAddEdit(BuildContext ctx, List<String> categories, {MenuItem? item}) {
    AddEditMenuItemSheet.show(
      ctx,
      restaurantId: _rid,
      editingItem: item,
      categories: categories,
      categoryMetas: _categoryMetas,
      service: _service,
      onSaved: (saved) {
        setState(() {
          final idx = _items.indexWhere((e) => e.id == saved.id);
          if (idx >= 0) {
            _items[idx] = saved;
          } else {
            _items.insert(0, saved);
          }
          if (!_extraCategories.contains(saved.category)) {
            _extraCategories.add(saved.category);
          }
        });
        _toast(item == null
            ? 'Menu item added successfully'
            : 'Menu item updated successfully');
      },
    );
  }

  void _openAiImport(BuildContext ctx, List<String> categories) {
    AiMenuImportDialog.show(
      ctx,
      restaurantId: _rid,
      existingCategories: categories,
      existingNamesLower:
          _items.map((e) => e.name.trim().toLowerCase()).toSet(),
      service: _service,
      onImported: () => unawaited(_loadAll(silent: true)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final grouped = groupMenuItemsByCategory(_items);
    final categories = _allCategories(grouped);
    final filtered = filterMenuItems(
      items: _items,
      activeCategory: _activeCategory,
      searchQuery: _searchCtrl.text,
    );
    final vegCount = _items.where((i) => i.isVeg == true).length;
    final nonVegCount = _items.where((i) => i.isVeg == false).length;
    final specialCount = _items.where((i) => i.isSpecial).length;
    final dupGroups = detectDuplicateGroups(_items);
    final dupCount = countDuplicateCopies(dupGroups);
    final width = MediaQuery.sizeOf(context).width;
    final gridCols = width >= 1100 ? 4 : width >= 720 ? 3 : 2;
    final isDietFilter =
        const {'all', 'veg', 'non-veg', 'special'}.contains(_activeCategory);

    return Scaffold(
      backgroundColor: context.bgColor,
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadAll,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    sliver: SliverList.list(
                      children: [
                        if (dupCount > 0) ...[
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFFBEB),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFFCD34D),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  LucideIcons.alertCircle,
                                  size: 16,
                                  color: Color(0xFFD97706),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '$dupCount duplicate item(s) found',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF92400E),
                                    ),
                                  ),
                                ),
                                OutlinedButton(
                                  onPressed: () =>
                                      _handleCleanupDuplicates(dupGroups),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    foregroundColor: const Color(0xFF92400E),
                                    backgroundColor: const Color(0xFFFEF3C7),
                                    side: const BorderSide(
                                      color: Color(0xFFF59E0B),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text(
                                    'Clean Up',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        // Search + AI + [List | Grid]
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _searchCtrl,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  prefixIcon: const Icon(
                                    LucideIcons.search,
                                    size: 16,
                                  ),
                                  suffixIcon: _searchCtrl.text.isNotEmpty
                                      ? IconButton(
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(LucideIcons.x,
                                              size: 14),
                                          onPressed: () {
                                            _searchCtrl.clear();
                                            setState(() {});
                                          },
                                        )
                                      : null,
                                  hintText: 'Search ${_items.length} items...',
                                  isDense: true,
                                  filled: true,
                                  fillColor: context.cardColor,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide:
                                        BorderSide(color: context.borderColor),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide:
                                        BorderSide(color: context.borderColor),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => _openAiImport(context, categories),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                height: 40,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 11),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFF6EE7B7),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      LucideIcons.sparkles,
                                      size: 14,
                                      color: Color(0xFF059669),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'AI',
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFF047857),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              height: 40,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: context.surfaceMutedColor,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: context.borderColor),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _viewModeBtn(
                                    icon: LucideIcons.list,
                                    active: !_isGridView,
                                    onTap: () =>
                                        setState(() => _isGridView = false),
                                  ),
                                  _viewModeBtn(
                                    icon: LucideIcons.layoutGrid,
                                    active: _isGridView,
                                    onTap: () =>
                                        setState(() => _isGridView = true),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Diet / Highlight filter pills
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _dietChip(
                                id: 'all',
                                label: 'All',
                                emoji: '✨',
                                count: _items.length,
                                activeBg: const Color(0xFF0F172A),
                                idleBg: context.cardColor,
                                idleFg: context.textColor,
                                idleBorder: context.borderColor,
                              ),
                              const SizedBox(width: 6),
                              _dietChip(
                                id: 'veg',
                                label: 'Veg',
                                dotColor: const Color(0xFF10B981),
                                count: vegCount,
                                activeBg: const Color(0xFF059669),
                                idleBg: const Color(0xFFECFDF5),
                                idleFg: const Color(0xFF047857),
                                idleBorder: const Color(0xFFA7F3D0),
                              ),
                              const SizedBox(width: 6),
                              _dietChip(
                                id: 'non-veg',
                                label: 'Non-Veg',
                                dotColor: const Color(0xFFE11D48),
                                count: nonVegCount,
                                activeBg: const Color(0xFFE11D48),
                                idleBg: const Color(0xFFFFF1F2),
                                idleFg: const Color(0xFFBE123C),
                                idleBorder: const Color(0xFFFECDD3),
                              ),
                              const SizedBox(width: 6),
                              _dietChip(
                                id: 'special',
                                label: 'Specials',
                                emoji: '⭐',
                                count: specialCount,
                                activeBg: const Color(0xFF9333EA),
                                idleBg: const Color(0xFFFAF5FF),
                                idleFg: const Color(0xFF7E22CE),
                                idleBorder: const Color(0xFFE9D5FF),
                              ),
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: () => CategoryPickerSheet.show(
                                  context,
                                  categories: categories,
                                  groupedItems: grouped,
                                  activeCategory: _activeCategory,
                                  totalItemsCount: _items.length,
                                  onSelect: (cat) =>
                                      setState(() => _activeCategory = cat),
                                ),
                                borderRadius: BorderRadius.circular(999),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: !isDietFilter
                                        ? const Color(0xFF059669)
                                        : context.cardColor,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: !isDietFilter
                                          ? const Color(0xFF059669)
                                          : const Color(0xFFA7F3D0),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.layers,
                                        size: 13,
                                        color: !isDietFilter
                                            ? Colors.white
                                            : const Color(0xFF047857),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Categories (${categories.length}) ▾',
                                        style: GoogleFonts.inter(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: !isDietFilter
                                              ? Colors.white
                                              : const Color(0xFF047857),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Horizontal category scroll strip
                        if (grouped.isNotEmpty)
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: grouped.entries.map((entry) {
                                final cat = entry.key;
                                final cnt = entry.value.length;
                                final active = _activeCategory == cat;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: InkWell(
                                    onTap: () =>
                                        setState(() => _activeCategory = cat),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 6.5,
                                      ),
                                      decoration: BoxDecoration(
                                        gradient: active
                                            ? const LinearGradient(
                                                colors: [
                                                  Color(0xFF059669),
                                                  Color(0xFF0D9488),
                                                ],
                                              )
                                            : null,
                                        color: active ? null : context.cardColor,
                                        borderRadius: BorderRadius.circular(12),
                                        border: active
                                            ? null
                                            : Border.all(
                                                color: context.borderColor,
                                              ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(getCategoryEmoji(cat),
                                              style: const TextStyle(
                                                  fontSize: 12.5)),
                                          const SizedBox(width: 5),
                                          Text(
                                            cat,
                                            style: GoogleFonts.inter(
                                              fontSize: 12,
                                              fontWeight: active
                                                  ? FontWeight.w700
                                                  : FontWeight.w600,
                                              color: active
                                                  ? Colors.white
                                                  : context.textColor,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: active
                                                  ? Colors.white
                                                      .withValues(alpha: 0.22)
                                                  : context.surfaceMutedColor,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '$cnt',
                                              style: GoogleFonts.inter(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: active
                                                    ? Colors.white
                                                    : context.mutedTextColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        const SizedBox(height: 10),

                        // Showing count summary
                        Text.rich(
                          TextSpan(
                            text: 'Showing ',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: context.mutedTextColor,
                            ),
                            children: [
                              TextSpan(
                                text: '${filtered.length}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: context.textColor,
                                ),
                              ),
                              const TextSpan(text: ' items'),
                              if (_activeCategory != 'all')
                                TextSpan(
                                  text: ' • $_activeCategory',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF059669),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (_isLoading)
                    const SliverFillRemaining(
                      child: Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFF059669),
                        ),
                      ),
                    )
                  else if (filtered.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.alertCircle,
                                size: 36,
                                color: context.mutedTextColor,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No items found',
                                style: GoogleFonts.poppins(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Try adjusting your search or category filter.',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: context.mutedTextColor,
                                ),
                              ),
                              if (_searchCtrl.text.isNotEmpty ||
                                  _activeCategory != 'all') ...[
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _activeCategory = 'all');
                                  },
                                  child: const Text('Reset Filters'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (!_isGridView)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 92),
                      sliver: SliverList.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) => _buildListCard(
                          context,
                          filtered[idx],
                          categories,
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 92),
                      sliver: SliverGrid.builder(
                        gridDelegate:
                            SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: gridCols,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          mainAxisExtent: 212,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (_, idx) => _buildGridCard(
                          context,
                          filtered[idx],
                          categories,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openAddEdit(context, categories),
        backgroundColor: const Color(0xFF059669),
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
        child: const Icon(LucideIcons.plus, size: 26),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF065F46), Color(0xFF059669), Color(0xFF10B981)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  LucideIcons.chefHat,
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
                      _restaurantName.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                    Text(
                      'Menu Management ✨',
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.15,
                      ),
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

  Widget _viewModeBtn({
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: active ? context.cardColor : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                  ),
                ]
              : null,
        ),
        child: Icon(
          icon,
          size: 16,
          color: active ? const Color(0xFF059669) : context.mutedTextColor,
        ),
      ),
    );
  }

  Widget _dietChip({
    required String id,
    required String label,
    String? emoji,
    Color? dotColor,
    required int count,
    required Color activeBg,
    required Color idleBg,
    required Color idleFg,
    required Color idleBorder,
  }) {
    final active = _activeCategory == id;
    return InkWell(
      onTap: () => setState(() => _activeCategory = id),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
        decoration: BoxDecoration(
          color: active ? activeBg : idleBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? activeBg : idleBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (emoji != null)
              Text(emoji, style: const TextStyle(fontSize: 12))
            else if (dotColor != null)
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: active ? Colors.white : dotColor,
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white : idleFg,
              ),
            ),
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: active
                    ? Colors.white.withValues(alpha: 0.22)
                    : Colors.white.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: active ? Colors.white : idleFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListCard(
    BuildContext context,
    MenuItem item,
    List<String> categories,
  ) {
    final avail = item.isAvailable;
    return Opacity(
      opacity: avail ? 1 : 0.72,
      child: InkWell(
        onTap: () => _openAddEdit(context, categories, item: item),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: avail ? context.borderColor : const Color(0xFFFECDD3),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              MenuFoodThumbnail(item: item),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        decoration:
                            avail ? null : TextDecoration.lineThrough,
                        color: avail
                            ? context.textColor
                            : context.mutedTextColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.category,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF047857),
                            ),
                          ),
                        ),
                        if (!avail)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF1F2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Out of Stock',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFE11D48),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '₹${item.price.toStringAsFixed(item.price % 1 == 0 ? 0 : 2)}',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF4F46E5),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    avail ? 'IN STOCK' : 'OFF',
                    style: GoogleFonts.inter(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: avail
                          ? const Color(0xFF059669)
                          : context.mutedTextColor,
                    ),
                  ),
                  Transform.scale(
                    scale: 0.78,
                    child: Switch(
                      value: avail,
                      activeTrackColor: const Color(0xFF10B981),
                      onChanged: (_) => _toggleAvailability(item),
                    ),
                  ),
                ],
              ),
              PopupMenuButton<String>(
                icon: Icon(
                  LucideIcons.moreVertical,
                  size: 18,
                  color: context.mutedTextColor,
                ),
                onSelected: (val) {
                  if (val == 'edit') {
                    _openAddEdit(context, categories, item: item);
                  } else if (val == 'delete') {
                    _confirmDelete(item);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(LucideIcons.edit2,
                            size: 14, color: Color(0xFF4F46E5)),
                        SizedBox(width: 8),
                        Text('Edit Item'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(LucideIcons.trash2,
                            size: 14, color: Color(0xFFE11D48)),
                        SizedBox(width: 8),
                        Text('Delete'),
                      ],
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

  Widget _buildGridCard(
    BuildContext context,
    MenuItem item,
    List<String> categories,
  ) {
    final avail = item.isAvailable;
    return Opacity(
      opacity: avail ? 1 : 0.72,
      child: InkWell(
        onTap: () => _openAddEdit(context, categories, item: item),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: avail ? context.borderColor : const Color(0xFFFECDD3),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  MenuFoodThumbnail(item: item, isGrid: true),
                  Positioned(
                    bottom: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '₹${item.price.toStringAsFixed(item.price % 1 == 0 ? 0 : 2)}',
                        style: GoogleFonts.poppins(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(9, 8, 9, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          decoration:
                              avail ? null : TextDecoration.lineThrough,
                        ),
                      ),
                      Text(
                        item.category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF059669),
                        ),
                      ),
                      const Spacer(),
                      const Divider(height: 1),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Transform.scale(
                            scale: 0.68,
                            alignment: Alignment.centerLeft,
                            child: Switch(
                              value: avail,
                              activeTrackColor: const Color(0xFF10B981),
                              onChanged: (_) => _toggleAvailability(item),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              avail ? 'Stock' : 'Off',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: context.mutedTextColor,
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () =>
                                _openAddEdit(context, categories, item: item),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(
                                LucideIcons.edit2,
                                size: 13.5,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () => _confirmDelete(item),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(
                                LucideIcons.trash2,
                                size: 13.5,
                                color: Color(0xFFE11D48),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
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
