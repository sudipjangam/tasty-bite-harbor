import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/theme/app_theme.dart';

class UsersRolesScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialUsers;
  final List<Map<String, dynamic>>? initialRoles;

  const UsersRolesScreen({
    super.key,
    this.initialUsers,
    this.initialRoles,
  });

  @override
  State<UsersRolesScreen> createState() => _UsersRolesScreenState();
}

class _UsersRolesScreenState extends State<UsersRolesScreen>
    with SingleTickerProviderStateMixin {
  static const _uuid = Uuid();
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _roles = [];
  List<Map<String, dynamic>> _components = [];
  String _searchQuery = '';
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    if (widget.initialUsers != null || widget.initialRoles != null) {
      _users = widget.initialUsers ?? [];
      _roles = widget.initialRoles ?? [];
    } else {
      _loadAll();
      _subscribeRealtime();
    }
  }

  Timer? _rtDebounce;

  @override
  void dispose() {
    _rtDebounce?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(SupabaseConfig.client.removeChannel(ch));
    }
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _scheduleRealtimeReload() {
    _rtDebounce?.cancel();
    _rtDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) unawaited(_loadAll(silent: true));
    });
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('users_roles_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'profiles',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'roles',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _scheduleRealtimeReload(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[UsersRolesScreen] Realtime note: $e');
    }
  }

  Future<void> _loadAll({bool silent = false}) async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    if (!silent && mounted) setState(() => _loading = true);

    List<Map<String, dynamic>> userRows = [];
    List<Map<String, dynamic>> roleRows = [];
    List<Map<String, dynamic>> compRows = [];

    var uOk = false;
    var rOk = false;
    var cOk = false;
    Object? firstErr;
    if (ConnectivityService().isOnline.value) {
      await Future.wait<void>([
        () async {
          try {
            final uRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('profiles')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('first_name'),
            );
            userRows = List<Map<String, dynamic>>.from(uRes);
            uOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('profiles', rid, userRows)
                  .catchError((Object e) {
                debugPrint('[UsersRolesScreen] profiles cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[UsersRolesScreen] profiles load error: $e');
          }
        }(),
        () async {
          try {
            final rRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('roles')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('name'),
            );
            roleRows = List<Map<String, dynamic>>.from(rRes);
            rOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('roles', rid, roleRows)
                  .catchError((Object e) {
                debugPrint('[UsersRolesScreen] roles cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[UsersRolesScreen] roles load error: $e');
          }
        }(),
        () async {
          try {
            final cRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('app_components')
                  .select('id, name, description')
                  .order('name'),
            );
            compRows = List<Map<String, dynamic>>.from(cRes);
            cOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('app_components', rid, compRows)
                  .catchError((Object e) {
                debugPrint('[UsersRolesScreen] app_components cache note: $e');
              }),
            );
          } catch (e) {
            firstErr ??= e;
            debugPrint('[UsersRolesScreen] app_components load error: $e');
          }
        }(),
      ]);
      if (uOk || rOk || cOk) {
        ConnectivityService().reportNetworkSuccess();
      } else if (firstErr != null &&
          SupabaseConfig.isTransientNetworkError(firstErr!)) {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (!uOk) {
      userRows = await OfflineSyncManager().loadSnapshot('profiles', rid);
    }
    if (!rOk) {
      roleRows = await OfflineSyncManager().loadSnapshot('roles', rid);
    }
    if (!cOk) {
      compRows = await OfflineSyncManager().loadSnapshot('app_components', rid);
    }

    userRows =
        await OfflineSyncManager().mergeWithMirrors('profiles', rid, userRows);
    roleRows = await OfflineSyncManager().mergeWithMirrors('roles', rid, roleRows);

    if (!mounted) return;
    setState(() {
      _users = userRows;
      _roles = roleRows;
      _components = compRows;
      _loading = false;
    });
  }

  Future<void> _openCreateUserSheet() async {
    final rid = AccessController().restaurantId ?? '';
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final firstCtrl = TextEditingController();
    final lastCtrl = TextEditingController();
    var roleName = 'cashier';

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (mCtx) => StatefulBuilder(
        builder: (mCtx, setModalState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(mCtx).bottom),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: mCtx.cardColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Add User Account',
                    style: GoogleFonts.poppins(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: mCtx.textColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: firstCtrl,
                          decoration: const InputDecoration(labelText: 'First Name *'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: lastCtrl,
                          decoration: const InputDecoration(labelText: 'Last Name'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Initial Password *'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: roleName,
                    decoration: const InputDecoration(labelText: 'Role'),
                    items: const ['owner', 'manager', 'cashier', 'waiter', 'chef']
                        .map((r) => DropdownMenuItem(
                            value: r, child: Text(r.toUpperCase())))
                        .toList(),
                    onChanged: (v) => setModalState(() => roleName = v ?? 'cashier'),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () {
                      if (emailCtrl.text.trim().isEmpty ||
                          passCtrl.text.trim().length < 6) {
                        return;
                      }
                      Navigator.pop(mCtx, true);
                    },
                    child: const Text('Create User'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (ok == true && rid.isNotEmpty) {
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.functions.invoke(
            'user-management',
            body: {
              'action': 'create_user',
              'userData': {
                'email': emailCtrl.text.trim(),
                'password': passCtrl.text.trim(),
                'first_name': firstCtrl.text.trim(),
                'last_name': lastCtrl.text.trim(),
                'role': roleName,
                'restaurant_id': rid,
              },
            },
          );
          await _loadAll();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('User account created'),
                backgroundColor: AppColors.success,
              ),
            );
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('User creation error: $e'),
                backgroundColor: AppColors.destructive,
              ),
            );
          }
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Creating auth users requires internet connection.'),
              backgroundColor: AppColors.warning,
            ),
          );
        }
      }
    }

    emailCtrl.dispose();
    passCtrl.dispose();
    firstCtrl.dispose();
    lastCtrl.dispose();
  }

  Future<void> _openCreateRoleDialog() async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    var fullAccess = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setModalState) => AlertDialog(
          title: const Text('Create Role'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Role Name *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
              SwitchListTile(
                value: fullAccess,
                onChanged: (v) => setModalState(() => fullAccess = v),
                title: const Text('Full Admin Access'),
                contentPadding: EdgeInsets.zero,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.pop(dCtx, true);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && rid.isNotEmpty) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'name': nameCtrl.text.trim(),
        if (descCtrl.text.trim().isNotEmpty) 'description': descCtrl.text.trim(),
        'has_full_access': fullAccess,
        'is_system': false,
        'is_deletable': true,
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('roles').insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager().upsertLocalMirror('roles', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'role',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) setState(() => _roles.insert(0, payload));
    }

    nameCtrl.dispose();
    descCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filteredUsers = _users.where((u) {
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      final full =
          '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.toLowerCase();
      final email = (u['email'] ?? '').toString().toLowerCase();
      final role =
          (u['role_name_text'] ?? u['role'] ?? '').toString().toLowerCase();
      return full.contains(q) || email.contains(q) || role.contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Users & Roles',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'LIVE',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadAll,
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
          PopupMenuButton<String>(
            icon: const Icon(LucideIcons.plus, size: 20),
            onSelected: (v) {
              if (v == 'user') _openCreateUserSheet();
              if (v == 'role') _openCreateRoleDialog();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'user', child: Text('Add User Account')),
              PopupMenuItem(value: 'role', child: Text('Create Role')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.mutedTextColor,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Users (${_users.length})'),
            Tab(text: 'Roles (${_roles.length})'),
            Tab(text: 'Modules (${_components.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildUsersTab(context, filteredUsers),
                      _buildRolesTab(context),
                      _buildModulesTab(context),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildUsersTab(
    BuildContext context,
    List<Map<String, dynamic>> users,
  ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: const InputDecoration(
              hintText: 'Search users by name, email, role...',
              prefixIcon: Icon(LucideIcons.search, size: 17),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: users.isEmpty
              ? Center(
                  child: Text(
                    'No users found.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: context.mutedTextColor,
                    ),
                  ),
                )
              : ResponsiveMasonryList<Map<String, dynamic>>(
                  items: users,
                  minTileWidth: 320,
                  maxColumns: 3,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemBuilder: (ctx, u) {
                    final full =
                        '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
                    final role =
                        (u['role_name_text'] ?? u['role'] ?? 'staff').toString();
                    final hasPin =
                        (u['pos_pin']?.toString().isNotEmpty ?? false);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: ctx.cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: ctx.borderColor),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor:
                                AppColors.primary.withValues(alpha: 0.14),
                            child: Text(
                              full.isNotEmpty ? full[0].toUpperCase() : 'U',
                              style: GoogleFonts.poppins(
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  full.isNotEmpty
                                      ? full
                                      : (u['email']?.toString() ?? 'User'),
                                  style: GoogleFonts.poppins(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: ctx.textColor,
                                  ),
                                ),
                                Text(
                                  '${u['email'] ?? ''}${hasPin ? ' • POS PIN set' : ''}',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: ctx.mutedTextColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              role.toUpperCase(),
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppColors.accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRolesTab(BuildContext context) {
    if (_roles.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openCreateRoleDialog,
          icon: const Icon(LucideIcons.plus, size: 16),
          label: const Text('Create Role'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _roles.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final r = _roles[idx];
        final full = r['has_full_access'] as bool? ?? false;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r['name']?.toString() ?? 'Role',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    if ((r['description']?.toString() ?? '').isNotEmpty)
                      Text(
                        r['description'].toString(),
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: context.mutedTextColor,
                        ),
                      ),
                  ],
                ),
              ),
              Chip(label: Text(full ? 'FULL ACCESS' : 'CUSTOM')),
            ],
          ),
        );
      },
    );
  }

  Widget _buildModulesTab(BuildContext context) {
    if (_components.isEmpty) {
      return Center(
        child: Text(
          'Access components synced from backend policy.',
          style: GoogleFonts.inter(fontSize: 13, color: context.mutedTextColor),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _components.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final c = _components[idx];
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c['name']?.toString() ?? 'Component',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
              ),
              if ((c['description']?.toString() ?? '').isNotEmpty)
                Text(
                  c['description'].toString(),
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: context.mutedTextColor,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
