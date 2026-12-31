import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/whatsapp_service.dart';
import '../../../core/theme/app_theme.dart';

class MarketingScreen extends StatefulWidget {
  final List<Map<String, dynamic>>? initialCampaigns;
  final List<Map<String, dynamic>>? initialSentPromos;

  const MarketingScreen({
    super.key,
    this.initialCampaigns,
    this.initialSentPromos,
  });

  @override
  State<MarketingScreen> createState() => _MarketingScreenState();
}

class _MarketingScreenState extends State<MarketingScreen>
    with SingleTickerProviderStateMixin {
  static const _uuid = Uuid();
  late final TabController _tabController;

  List<Map<String, dynamic>> _campaigns = [];
  List<Map<String, dynamic>> _sentPromos = [];
  bool _loading = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialCampaigns != null || widget.initialSentPromos != null) {
      _campaigns = widget.initialCampaigns ?? [];
      _sentPromos = widget.initialSentPromos ?? [];
    } else {
      _loadAll();
      _subscribeRealtime();
    }
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    _tabController.dispose();
    super.dispose();
  }

  void _subscribeRealtime() {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    try {
      _channel = SupabaseConfig.client
          .channel('marketing_rt:$rid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'promotion_campaigns',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _loadAll(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'sent_promotions',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: rid,
            ),
            callback: (_) => _loadAll(),
          )
          .subscribe();
    } catch (e) {
      debugPrint('[MarketingScreen] Realtime note: $e');
    }
  }

  Future<void> _loadAll() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) return;
    setState(() => _loading = true);

    List<Map<String, dynamic>> campRows = [];
    List<Map<String, dynamic>> sentRows = [];

    if (ConnectivityService().isOnline.value) {
      var cOk = false;
      var sOk = false;
      await Future.wait<void>([
        () async {
          try {
            final cRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('promotion_campaigns')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('created_at', ascending: false),
            );
            campRows = List<Map<String, dynamic>>.from(cRes);
            cOk = true;
            unawaited(
              OfflineSyncManager()
                  .saveSnapshot('promotion_campaigns', rid, campRows),
            );
          } catch (_) {}
        }(),
        () async {
          try {
            final sRes = await SupabaseConfig.runRead(
              () => SupabaseConfig.client
                  .from('sent_promotions')
                  .select()
                  .eq('restaurant_id', rid)
                  .order('sent_date', ascending: false)
                  .limit(80),
            );
            sentRows = List<Map<String, dynamic>>.from(sRes);
            sOk = true;
            unawaited(
              OfflineSyncManager().saveSnapshot('sent_promotions', rid, sentRows),
            );
          } catch (_) {}
        }(),
      ]);
      if (cOk || sOk) {
        ConnectivityService().reportNetworkSuccess();
      } else {
        ConnectivityService().reportNetworkFailure();
      }
    }

    if (campRows.isEmpty) {
      campRows =
          await OfflineSyncManager().loadSnapshot('promotion_campaigns', rid);
    }
    if (sentRows.isEmpty) {
      sentRows = await OfflineSyncManager().loadSnapshot('sent_promotions', rid);
    }

    campRows = await OfflineSyncManager()
        .mergeWithMirrors('promotion_campaigns', rid, campRows);
    sentRows = await OfflineSyncManager()
        .mergeWithMirrors('sent_promotions', rid, sentRows);

    if (!mounted) return;
    setState(() {
      _campaigns = campRows;
      _sentPromos = sentRows;
      _loading = false;
    });
  }

  Future<void> _toggleCampaign(Map<String, dynamic> camp) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final id = camp['id'].toString();
    final nextActive = !(camp['is_active'] as bool? ?? false);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'id': id,
      'restaurant_id': rid,
      'is_active': nextActive,
      'status': nextActive ? 'active' : 'paused',
      'updated_at': nowIso,
    };

    var queued = false;
    if (ConnectivityService().isOnline.value) {
      try {
        await SupabaseConfig.client
            .from('promotion_campaigns')
            .update({
              'is_active': nextActive,
              'status': nextActive ? 'active' : 'paused',
              'updated_at': nowIso,
            })
            .eq('id', id);
        ConnectivityService().reportNetworkSuccess();
      } catch (_) {
        ConnectivityService().reportNetworkFailure();
        queued = true;
      }
    } else {
      queued = true;
    }

    await OfflineSyncManager()
        .upsertLocalMirror('promotion_campaigns', rid, {...camp, ...payload});
    if (queued) {
      await OfflineSyncManager().enqueueWrite(
        type: 'promotion_campaign',
        operation: 'update',
        payload: payload,
      );
    }
    if (mounted) {
      setState(() {
        camp['is_active'] = nextActive;
        camp['status'] = nextActive ? 'active' : 'paused';
      });
    }
  }

  Future<void> _openCreateCampaignSheet() async {
    final rid = AccessController().restaurantId ?? '';
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final pctCtrl = TextEditingController(text: '10');
    final descCtrl = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (mCtx) => Padding(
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
                  'Create Promo Campaign',
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: mCtx.textColor,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Campaign Name *'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Promo Code',
                          hintText: 'WELCOME10',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: pctCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Discount %'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Offer Details'),
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: () {
                    if (nameCtrl.text.trim().isEmpty) return;
                    Navigator.pop(mCtx, true);
                  },
                  child: const Text('Launch Campaign'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (ok == true && rid.isNotEmpty) {
      final now = DateTime.now();
      final end = now.add(const Duration(days: 30));
      final nowIso = now.toUtc().toIso8601String();
      final payload = <String, dynamic>{
        'id': _uuid.v4(),
        'restaurant_id': rid,
        'name': nameCtrl.text.trim(),
        if (codeCtrl.text.trim().isNotEmpty)
          'promotion_code': codeCtrl.text.trim().toUpperCase(),
        'discount_percentage': double.tryParse(pctCtrl.text.trim()) ?? 10.0,
        if (descCtrl.text.trim().isNotEmpty) 'description': descCtrl.text.trim(),
        'start_date': DateFormat('yyyy-MM-dd').format(now),
        'end_date': DateFormat('yyyy-MM-dd').format(end),
        'is_active': true,
        'status': 'active',
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client
              .from('promotion_campaigns')
              .insert(payload);
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager()
          .upsertLocalMirror('promotion_campaigns', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'promotion_campaign',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) setState(() => _campaigns.insert(0, payload));
    }

    nameCtrl.dispose();
    codeCtrl.dispose();
    pctCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _openSendPromoDialog(Map<String, dynamic> camp) async {
    final rid = AccessController().restaurantId ?? '';
    final guestCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    var method = 'whatsapp';

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setModalState) => AlertDialog(
          title: Text('Send ${camp['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: guestCtrl,
                decoration: const InputDecoration(labelText: 'Customer Name *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone Number *'),
              ),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'whatsapp', label: Text('WhatsApp')),
                  ButtonSegment(value: 'sms', label: Text('SMS')),
                ],
                selected: {method},
                onSelectionChanged: (s) => setModalState(() => method = s.first),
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
                if (guestCtrl.text.trim().isEmpty ||
                    phoneCtrl.text.trim().isEmpty) {
                  return;
                }
                Navigator.pop(dCtx, true);
              },
              child: const Text('Send & Log'),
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
        'promotion_id': camp['id']?.toString(),
        'customer_name': guestCtrl.text.trim(),
        'customer_phone': phoneCtrl.text.trim(),
        'sent_method': method,
        'sent_status': 'sent',
        'sent_date': nowIso,
      };
      var queued = false;
      if (ConnectivityService().isOnline.value) {
        try {
          await SupabaseConfig.client.from('sent_promotions').insert(payload);
          if (method == 'whatsapp') {
            final discountPct = camp['discount_percentage']?.toString() ?? '';
            final promoCode = camp['promotion_code']?.toString() ?? '';
            final msg =
                'Hi ${guestCtrl.text.trim()}, enjoy ${camp['name']}${discountPct.isNotEmpty ? ' ($discountPct% OFF)' : ''}${promoCode.isNotEmpty ? ' using code $promoCode' : ''} at ${AccessController().restaurantName ?? 'our restaurant'}!';
            await SupabaseConfig.client.functions.invoke(
              'send-whatsapp',
              body: {
                'phone': WhatsAppBillService.normalizePhone(phoneCtrl.text.trim()),
                'message': msg,
                'restaurantId': rid,
              },
            );
          }
          ConnectivityService().reportNetworkSuccess();
        } catch (_) {
          ConnectivityService().reportNetworkFailure();
          queued = true;
        }
      } else {
        queued = true;
      }
      await OfflineSyncManager().upsertLocalMirror('sent_promotions', rid, payload);
      if (queued) {
        await OfflineSyncManager().enqueueWrite(
          type: 'sent_promotion',
          operation: 'upsert',
          payload: payload,
        );
      }
      if (mounted) setState(() => _sentPromos.insert(0, payload));
    }

    guestCtrl.dispose();
    phoneCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                'Marketing & Campaigns',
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
          IconButton(
            tooltip: 'New Campaign',
            onPressed: _openCreateCampaignSheet,
            icon: const Icon(LucideIcons.plus, size: 20),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.mutedTextColor,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: 'Campaigns (${_campaigns.length})'),
            Tab(text: 'Sent Log (${_sentPromos.length})'),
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
                      _buildCampaignsTab(context),
                      _buildSentLogTab(context),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCampaignsTab(BuildContext context) {
    if (_campaigns.isEmpty) {
      return Center(
        child: ElevatedButton.icon(
          onPressed: _openCreateCampaignSheet,
          icon: const Icon(LucideIcons.target, size: 16),
          label: const Text('Create First Campaign'),
        ),
      );
    }

    return ResponsiveMasonryList<Map<String, dynamic>>(
      items: _campaigns,
      minTileWidth: 320,
      maxColumns: 3,
      padding: const EdgeInsets.all(12),
      itemBuilder: (ctx, c) {
        final active = c['is_active'] as bool? ?? false;
        final pct = c['discount_percentage'];
        final amt = c['discount_amount'];
        final offerLabel = pct != null
            ? '$pct% OFF'
            : (amt != null ? '₹$amt OFF' : 'Special Offer');
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: ctx.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active ? AppColors.primary.withValues(alpha: 0.4) : ctx.borderColor,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      c['name']?.toString() ?? 'Campaign',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ctx.textColor,
                      ),
                    ),
                  ),
                  Switch.adaptive(
                    value: active,
                    onChanged: (_) => _toggleCampaign(c),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Chip(label: Text(offerLabel)),
                  if (c['promotion_code'] != null)
                    Chip(label: Text('Code: ${c['promotion_code']}')),
                ],
              ),
              if ((c['description']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  c['description'].toString(),
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: ctx.mutedTextColor,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _openSendPromoDialog(c),
                icon: const Icon(LucideIcons.send, size: 14),
                label: const Text('Send Offer'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSentLogTab(BuildContext context) {
    if (_sentPromos.isEmpty) {
      return Center(
        child: Text(
          'No offers sent yet.',
          style: GoogleFonts.inter(fontSize: 13, color: context.mutedTextColor),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _sentPromos.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final s = _sentPromos[idx];
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.messageCircle, size: 18, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${s['customer_name'] ?? 'Guest'} • ${s['customer_phone'] ?? ''}',
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${(s['sent_method'] ?? 'whatsapp').toString().toUpperCase()} • ${(s['sent_status'] ?? 'sent').toString().toUpperCase()}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: context.mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
