import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/theme/app_theme.dart';
import '../../financial/data/financial_models.dart';
import '../data/marketing_models.dart';
import '../data/marketing_service.dart';
import 'widgets/marketing_sheets.dart';

class MarketingScreen extends StatefulWidget {
  final MarketingBundle? initialBundle;
  final DateTime? clockNow;

  const MarketingScreen({
    super.key,
    this.initialBundle,
    this.clockNow,
  });

  @override
  State<MarketingScreen> createState() => _MarketingScreenState();
}

class _MarketingScreenState extends State<MarketingScreen> {
  final _service = MarketingService();
  final _offerCtrl = TextEditingController(text: '15% off on ₹499+');
  final _codeCtrl = TextEditingController();

  int _activeTab = 0; // 0: Offers, 1: WhatsApp, 2: Guests, 3: ROI
  int _waSubTab = 0; // 0: Broadcast, 1: Templates, 2: Logs
  String _campFilter = 'all';
  MarketingSegmentKey _selectedSegment = MarketingSegmentKey.all;
  MarketingRange _roiRange = MarketingRange.d30;
  String _selectedTemplateName = 'invoice_with_contact';
  String? _selectedCampaignId;

  bool _loading = false;
  bool _sending = false;
  int _sentDone = 0;
  int _sentTotal = 0;
  String? _loadedRid;
  int _requestSeq = 0;
  MarketingBundle? _bundle;

  @override
  void initState() {
    super.initState();
    AccessController().addListener(_handleAccessChange);
    if (widget.initialBundle != null) {
      _bundle = widget.initialBundle;
      _loadedRid = AccessController().restaurantId;
    } else {
      _loadBundle();
    }
  }

  @override
  void dispose() {
    AccessController().removeListener(_handleAccessChange);
    _offerCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _handleAccessChange() {
    final rid = AccessController().restaurantId;
    if (rid != _loadedRid && widget.initialBundle == null) {
      if (!mounted) return;
      setState(() {
        _bundle = null;
        _loadedRid = rid;
        _selectedCampaignId = null;
        _codeCtrl.clear();
        _offerCtrl.clear();
        _selectedTemplateName = 'invoice_with_contact';
      });
      _loadBundle();
    }
  }

  Future<void> _loadBundle() async {
    final rid = AccessController().restaurantId;
    if (rid == null || rid.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final reqSeq = ++_requestSeq;
    setState(() {
      _loading = true;
      _loadedRid = rid;
    });
    final bundle = await _service.loadBundle(rid);
    if (!mounted || reqSeq != _requestSeq || AccessController().restaurantId != rid) {
      return;
    }
    setState(() {
      _bundle = bundle;
      _loading = false;
    });
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? AppColors.destructive : SwadeshiFinColors.navy,
        content: Text(msg),
      ),
    );
  }

  List<Map<String, dynamic>> _templateChoices(MarketingBundle bundle) {
    final approved = bundle.templates
        .where((t) => (t['status'] ?? '').toString().toLowerCase() == 'approved')
        .toList();
    // Only add built-in default when no DB record exists for invoice_with_contact
    // (never override a pending/rejected DB template record as approved).
    final hasDefaultRecord = bundle.templates.any((t) => t['name'] == 'invoice_with_contact');
    if (hasDefaultRecord) return approved;
    return [
      {
        'name': 'invoice_with_contact',
        'display_name': 'Invoice & Contact',
        'category': 'UTILITY',
        'status': 'approved',
        'body':
            'Hi {{customer_name}}, your order from {{restaurant_name}} is ready! Amount: {{amount}} • Date: {{order_date}} • Call: {{contact_number}}',
      },
      ...approved,
    ];
  }

  void _openCampaignSheet({Map<String, dynamic>? existing}) {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) {
      _toast('Select an active outlet first.', isError: true);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MarketingCampaignSheet(
        restaurantId: rid,
        service: _service,
        existingCampaigns: _bundle?.campaigns ?? const [],
        initialCampaign: existing,
        onSaved: (row, queued, isEdit) {
          if (!mounted || AccessController().restaurantId != rid) return;
          final curr = _bundle;
          if (curr == null) return;
          final list = List<Map<String, dynamic>>.from(curr.campaigns);
          if (isEdit) {
            final idx = list.indexWhere((c) => c['id'] == row['id']);
            if (idx >= 0) {
              list[idx] = row;
            } else {
              list.insert(0, row);
            }
          } else {
            list.insert(0, row);
          }
          // Invalidate any in-flight refresh started before this save
          _requestSeq++;
          setState(() {
            _loading = false;
            _bundle = MarketingBundle(
              campaigns: list,
              waSends: curr.waSends,
              templates: curr.templates,
              customers: curr.customers,
              orders: curr.orders,
              walletBalance: curr.walletBalance,
              walletTxns: curr.walletTxns,
              restaurantPhone: curr.restaurantPhone,
              warning: curr.warning,
            );
          });
          _toast(queued ? 'Saved offline — will sync' : (isEdit ? 'Campaign updated' : 'Campaign created'));
        },
      ),
    );
  }

  void _openWalletHistory(MarketingBundle bundle) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WalletHistorySheet(
        balance: bundle.walletBalance,
        txns: bundle.walletTxns,
      ),
    );
  }

  Future<void> _sendBroadcast(
    MarketingBundle bundle,
    List<Map<String, dynamic>> recipients,
    Map<String, dynamic> template,
  ) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty || recipients.isEmpty || _sending) return;
    final rate = rateForTemplateCategory(template['category']);
    final estCost = recipients.length * rate;
    if (estCost > bundle.walletBalance) {
      _toast('Insufficient WA wallet balance (need ${fmtInr(estCost, exact: true)}).', isError: true);
      return;
    }
    setState(() {
      _sending = true;
      _sentDone = 0;
      _sentTotal = recipients.length;
    });
    try {
      final res = await _service.sendWhatsAppBroadcast(
        restaurantId: rid,
        recipients: recipients,
        templateName: (template['name'] ?? 'invoice_with_contact').toString(),
        templateVariables: template['variables'] is List ? template['variables'] as List : null,
        templateButtons: template['buttons'] is List ? template['buttons'] as List : null,
        campaignId: _selectedCampaignId,
        offerText: _offerCtrl.text.trim(),
        promoCode: _codeCtrl.text.trim(),
        restaurantName: AccessController().restaurantName ?? 'Outlet',
        restaurantPhone: bundle.restaurantPhone,
        onProgress: (done, total) {
          if (mounted) {
            setState(() {
              _sentDone = done;
              _sentTotal = total;
            });
          }
        },
      );
      if (!mounted) return;
      if (res.success > 0) {
        _toast('Sent ${res.success} message(s)${res.failed > 0 ? ", ${res.failed} failed" : ""}');
      } else {
        _toast(res.errors.isNotEmpty ? res.errors.first : 'Broadcast failed', isError: true);
      }
      if (widget.initialBundle == null) await _loadBundle();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _duplicateCampaign(Map<String, dynamic> c) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) return;
    final df = DateFormat('yyyy-MM-dd');
    final now = DateTime.now();
    final res = await _service.saveCampaign(
      restaurantId: rid,
      data: {
        'name': '${c['name']} (Copy)',
        'description': c['description'],
        'discount_percentage': c['discount_percentage'] ?? 0,
        'discount_amount': c['discount_amount'] ?? 0,
        'promotion_code': (c['promotion_code'] ?? '').toString().isNotEmpty
            ? '${c['promotion_code']}_COPY'
            : null,
        'start_date': df.format(now),
        'end_date': df.format(now.add(const Duration(days: 30))),
        'status': 'draft',
        'is_active': false,
      },
    );
    if (!mounted || AccessController().restaurantId != rid) return;
    if (_bundle != null) {
      // Invalidate any in-flight refresh started before this duplication
      _requestSeq++;
      setState(() {
        _loading = false;
        _bundle = MarketingBundle(
          campaigns: [res.row, ..._bundle!.campaigns],
          waSends: _bundle!.waSends,
          templates: _bundle!.templates,
          customers: _bundle!.customers,
          orders: _bundle!.orders,
          walletBalance: _bundle!.walletBalance,
          walletTxns: _bundle!.walletTxns,
          restaurantPhone: _bundle!.restaurantPhone,
          warning: _bundle!.warning,
        );
      });
    }
    _toast('Duplicated as Draft');
  }

  Future<void> _copyCsvSegment(MarketingSegmentSummary seg) async {
    final buf = StringBuffer()..writeln('Name,Phone,Visits,Total Spent');
    for (final c in seg.customers) {
      buf.writeln([
        escapeMarketingCsv(c['name']),
        escapeMarketingCsv(c['phone']),
        asMarketingInt(c['visit_count']),
        asMarketingDouble(c['total_spent']).toStringAsFixed(2),
      ].join(','));
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    _toast('Copied ${seg.customers.length} guests as CSV');
  }

  MarketingBundle? _memoBundleRef;
  MarketingRange? _memoRoiRange;
  DateTime? _memoDayBucket;
  List<MarketingSegmentSummary>? _memoSegments;
  MarketingRoiSnapshot? _memoRoi;

  @override
  Widget build(BuildContext context) {
    final bundle = _bundle ??
        const MarketingBundle(
          campaigns: [],
          waSends: [],
          templates: [],
          customers: [],
          orders: [],
          walletBalance: 0,
          walletTxns: [],
        );
    final effNow = widget.clockNow ?? DateTime.now();
    final dayBucket = DateTime(effNow.year, effNow.month, effNow.day);
    if (!identical(_memoBundleRef, bundle) ||
        _memoRoiRange != _roiRange ||
        _memoDayBucket != dayBucket) {
      final bundleChanged = !identical(_memoBundleRef, bundle);
      final dayChanged = _memoDayBucket != dayBucket;
      _memoBundleRef = bundle;
      _memoRoiRange = _roiRange;
      _memoDayBucket = dayBucket;
      if (bundleChanged || dayChanged || _memoSegments == null) {
        _memoSegments =
            computeMarketingSegments(bundle.customers, now: effNow);
      }
      _memoRoi = computeMarketingRoi(
        campaigns: bundle.campaigns,
        waSends: bundle.waSends,
        templates: bundle.templates,
        customers: bundle.customers,
        orders: bundle.orders,
        range: _roiRange,
        now: effNow,
      );
    }
    final segments = _memoSegments!;
    final roi = _memoRoi!;
    final restName = AccessController().restaurantName ?? 'Outlet';

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      floatingActionButton: _activeTab == 0
          ? FloatingActionButton.extended(
              onPressed: () => _openCampaignSheet(),
              backgroundColor: SwadeshiFinColors.orange,
              foregroundColor: Colors.white,
              icon: const Icon(LucideIcons.plus, size: 18),
              label: Text(
                'New Offer',
                style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 12.5),
              ),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const OfflineStatusBanner(),
            // Swadeshi Navy Top Header
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0F2547),
                    Color(0xFF1E3A8A),
                    Color(0xFF1D4ED8),
                  ],
                ),
              ),
              child: Row(
                children: [
                  if (Navigator.canPop(context))
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(LucideIcons.arrowLeft, color: Colors.white, size: 20),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Marketing',
                              style: GoogleFonts.poppins(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: SwadeshiFinColors.orange,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  restName.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Wallet ${fmtInr(bundle.walletBalance, exact: true)} • ${segments.first.customers.length} reachable',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => _openWalletHistory(bundle),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(LucideIcons.wallet, size: 13, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            'Wallet',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Equal-width 4-Tab Bar (fits 360px cleanly)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: context.cardColor,
                border: Border(bottom: BorderSide(color: context.borderColor)),
              ),
              child: Row(
                children: [
                  _tabBtn(0, 'Offers', LucideIcons.tag),
                  _tabBtn(1, 'WhatsApp', LucideIcons.messageCircle),
                  _tabBtn(2, 'Guests', LucideIcons.users),
                  _tabBtn(3, 'ROI', LucideIcons.barChart3),
                ],
              ),
            ),

            Expanded(
              child: _loading && _bundle == null
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: widget.initialBundle == null ? _loadBundle : () async {},
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                        children: [
                          if (bundle.warning != null)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: SwadeshiFinColors.amber.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: SwadeshiFinColors.amber.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(LucideIcons.alertTriangle, size: 14, color: SwadeshiFinColors.amber),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      bundle.warning!,
                                      style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (_activeTab == 0) _buildOffersTab(context, bundle, roi),
                          if (_activeTab == 1) _buildWhatsAppTab(context, bundle, segments, roi),
                          if (_activeTab == 2) _buildGuestsTab(context, bundle, segments),
                          if (_activeTab == 3) _buildRoiTab(context, roi),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabBtn(int idx, String label, IconData icon) {
    final active = _activeTab == idx;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _activeTab = idx),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          decoration: BoxDecoration(
            gradient: active
                ? const LinearGradient(colors: [Color(0xFF0F2547), Color(0xFF1E3A8A)])
                : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: active ? Colors.white : context.mutedTextColor),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: active ? Colors.white : context.mutedTextColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOffersTab(
    BuildContext context,
    MarketingBundle bundle,
    MarketingRoiSnapshot roi,
  ) {
    final now = widget.clockNow ?? DateTime.now();
    final activeCount =
        bundle.campaigns.where((c) => derivedCampaignStatus(c, now: now) == 'active').length;
    final filtered = bundle.campaigns.where((c) {
      if (_campFilter == 'all') return true;
      return derivedCampaignStatus(c, now: now) == _campFilter;
    }).toList();

    final rowById = <String, Map<String, dynamic>>{};
    for (final r in roi.campaignRows) {
      rowById[r['id'].toString()] = r;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 3-Color Hero KPI Strip
        Row(
          children: [
            Expanded(
              child: _miniHero('$activeCount', 'Active', const [Color(0xFF065F46), Color(0xFF10B981)]),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _miniHero('${roi.totalRedemptions}', 'Used', const [Color(0xFF1E3A8A), Color(0xFF0284C7)]),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _miniHero(fmtInr(roi.promoRevenue), 'Sales', const [Color(0xFFC2410C), Color(0xFFF97316)]),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ('all', 'All (${bundle.campaigns.length})'),
              ('active', 'Active ($activeCount)'),
              ('expired', 'Expired'),
              ('draft', 'Draft'),
            ].map((f) {
              final sel = _campFilter == f.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f.$2),
                  selected: sel,
                  selectedColor: const Color(0xFF0F2547),
                  labelStyle: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : context.textColor,
                  ),
                  onSelected: (_) => setState(() => _campFilter = f.$1),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 10),

        if (filtered.isEmpty)
          _emptyState(context, LucideIcons.tag, 'No campaigns in this filter yet. Tap New Offer!')
        else
          ...filtered.map((c) {
            final st = derivedCampaignStatus(c, now: now);
            final isAct = st == 'active';
            final pct = asMarketingDouble(c['discount_percentage']);
            final amt = asMarketingDouble(c['discount_amount']);
            final badge = pct > 0
                ? '${pct.toStringAsFixed(0)}% OFF'
                : (amt > 0 ? '${fmtInr(amt)} OFF' : 'PROMO');
            final code = (c['promotion_code'] ?? '').toString().toUpperCase();
            final perf = rowById[c['id'].toString()];
            final sentCnt = (perf?['sent'] as int?) ?? 0;
            final redCnt = (perf?['redeemed'] as int?) ?? 0;
            final revVal = (perf?['revenue'] as double?) ?? 0;
            final df = DateFormat('dd MMM');
            final sd = DateTime.tryParse((c['start_date'] ?? '').toString());
            final ed = DateTime.tryParse((c['end_date'] ?? '').toString());

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: context.borderColor),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  // Coupon Colored Ticket Top
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isAct
                            ? const [Color(0xFF065F46), Color(0xFF10B981)]
                            : const [Color(0xFF334155), Color(0xFF475569)],
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (c['name'] ?? '').toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              if (sd != null && ed != null)
                                Text(
                                  '${df.format(sd)} – ${df.format(ed)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    color: Colors.white.withValues(alpha: 0.82),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            badge,
                            style: GoogleFonts.poppins(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Perforated Divider with Code Badge
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: Row(
                      children: [
                        if (code.isNotEmpty)
                          InkWell(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: code));
                              _toast('Copied $code');
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: SwadeshiFinColors.orange.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: SwadeshiFinColors.orange.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(LucideIcons.copy, size: 11, color: SwadeshiFinColors.orange),
                                  const SizedBox(width: 4),
                                  Text(
                                    code,
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: SwadeshiFinColors.orange,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          Text(
                            'No promo code',
                            style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
                          ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (isAct ? SwadeshiFinColors.emerald : context.mutedTextColor)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            st.toUpperCase(),
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: isAct ? SwadeshiFinColors.emerald : context.mutedTextColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 3 Mini Stats + Action Buttons
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _ticketStat(context, '$sentCnt', 'WA Sent')),
                            const SizedBox(width: 6),
                            Expanded(child: _ticketStat(context, '$redCnt', 'Used')),
                            const SizedBox(width: 6),
                            Expanded(
                              child: _ticketStat(
                                context,
                                fmtInr(revVal),
                                'Sales',
                                valColor: SwadeshiFinColors.emerald,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _selectedCampaignId = c['id']?.toString();
                                    _codeCtrl.text = code;
                                    _offerCtrl.text = pct > 0
                                        ? '${pct.toStringAsFixed(0)}% off'
                                        : (amt > 0 ? '${fmtInr(amt)} off' : (c['name'] ?? '').toString());
                                    _activeTab = 1;
                                    _waSubTab = 0;
                                  });
                                },
                                icon: const Icon(LucideIcons.send, size: 14),
                                label: const Text('Send on WA'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: SwadeshiFinColors.emerald,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            _iconAction(context, LucideIcons.pencil, () => _openCampaignSheet(existing: c)),
                            const SizedBox(width: 6),
                            _iconAction(context, LucideIcons.copy, () => _duplicateCampaign(c)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildWhatsAppTab(
    BuildContext context,
    MarketingBundle bundle,
    List<MarketingSegmentSummary> segments,
    MarketingRoiSnapshot roi,
  ) {
    final templates = _templateChoices(bundle);
    final Map<String, dynamic>? selectedTpl = templates.isEmpty
        ? null
        : templates.firstWhere(
            (t) => t['name'] == _selectedTemplateName,
            orElse: () => templates.first,
          );
    final seg = segments.firstWhere(
      (s) => s.key == _selectedSegment,
      orElse: () => segments.first,
    );
    final rate = selectedTpl != null ? rateForTemplateCategory(selectedTpl['category']) : 0.0;
    final estCost = seg.customers.length * rate;
    final previewText = selectedTpl == null
        ? ''
        : renderWaTemplatePreview(
            body: (selectedTpl['body'] ?? '').toString(),
            customerName: seg.customers.isNotEmpty ? seg.customers.first['name']?.toString() : 'Sunita',
            restaurantName: AccessController().restaurantName ?? 'Swadeshi Kitchen',
            offerText: _offerCtrl.text,
            promoCode: _codeCtrl.text,
            contactNumber: bundle.restaurantPhone,
            now: widget.clockNow,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Debit-Card Style Wallet Hero (Navy → Orange)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0F2547), Color(0xFF1E3A8A), Color(0xFFEA580C)],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F2547).withValues(alpha: 0.28),
                blurRadius: 14,
                offset: const Offset(0, 6),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'WHATSAPP CREDITS',
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          fmtInr(bundle.walletBalance, exact: true),
                          style: GoogleFonts.poppins(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () => _openWalletHistory(bundle),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0F2547),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                    ),
                    child: Text(
                      'History',
                      style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(color: Colors.white.withValues(alpha: 0.18), height: 1),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    'Marketing ₹${kWaRateMarketing.toStringAsFixed(2)}/msg',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                  Text(
                    'Utility ₹${kWaRateUtility.toStringAsFixed(2)}/msg',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                  Text(
                    'Accepted: ${roi.accepted + roi.delivered}',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: const Color(0xFFA7F3D0)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Sub-Tab Pill Bar
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: context.surfaceMutedColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              _subTabBtn(0, 'Broadcast'),
              _subTabBtn(1, 'Templates (${bundle.templates.length})'),
              _subTabBtn(2, 'Logs (${bundle.waSends.length})'),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_waSubTab == 0)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('1. Audience', style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    Text(
                      '${seg.customers.length} valid phones',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: SwadeshiFinColors.emerald,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: segments.map((s) {
                      final sel = s.key == _selectedSegment;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('${s.title} · ${s.customers.length}'),
                          selected: sel,
                          selectedColor: const Color(0xFF0F2547),
                          labelStyle: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: sel ? Colors.white : context.textColor,
                          ),
                          onSelected: (_) => setState(() => _selectedSegment = s.key),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 10),
                Text('2. Template', style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                if (selectedTpl == null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.surfaceMutedColor,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Text(
                      'No approved WhatsApp templates available. Check the Templates tab for pending or rejected items.',
                      style: GoogleFonts.inter(fontSize: 11.5, color: context.mutedTextColor),
                    ),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: templates.map((t) {
                      final sel = t['name'] == selectedTpl['name'];
                      final r = rateForTemplateCategory(t['category']);
                      return InkWell(
                      onTap: () => setState(() => _selectedTemplateName = t['name'].toString()),
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: sel
                              ? SwadeshiFinColors.orange.withValues(alpha: 0.1)
                              : context.surfaceMutedColor,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: sel ? SwadeshiFinColors.orange : context.borderColor,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (t['display_name'] ?? t['name']).toString(),
                              style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '${(t['category'] ?? 'UTILITY').toString().toUpperCase()} • ₹${r.toStringAsFixed(2)}',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: SwadeshiFinColors.orange,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _offerCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Offer Text',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Promo Code',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Real WhatsApp Green Chat Bubble Preview
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        color: const Color(0xFF075E54),
                        child: Text(
                          '${AccessController().restaurantName ?? "Outlet"} • Verified Business',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(10),
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF0B141A)
                            : const Color(0xFFEFEAE2),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF005C4B)
                                : const Color(0xFFD9FDD3),
                            borderRadius: const BorderRadius.only(
                              topRight: Radius.circular(12),
                              bottomLeft: Radius.circular(12),
                              bottomRight: Radius.circular(12),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                previewText,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  height: 1.4,
                                  color: Theme.of(context).brightness == Brightness.dark
                                      ? const Color(0xFFE9EDEF)
                                      : const Color(0xFF111B21),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                  'billed by Swadeshi Solutions ✓✓',
                                  style: GoogleFonts.inter(
                                    fontSize: 9.5,
                                    color: Theme.of(context).brightness == Brightness.dark
                                        ? Colors.white60
                                        : Colors.black54,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${seg.customers.length} × ₹${rate.toStringAsFixed(2)}',
                            style: GoogleFonts.inter(fontSize: 11, color: context.mutedTextColor),
                          ),
                          Text(
                            fmtInr(estCost, exact: true),
                            style: GoogleFonts.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: SwadeshiFinColors.orange,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: (_sending || seg.customers.isEmpty || selectedTpl == null)
                          ? null
                          : () => _sendBroadcast(bundle, seg.customers, selectedTpl),
                      icon: const Icon(LucideIcons.send, size: 15),
                      label: Text(_sending ? '$_sentDone/$_sentTotal' : 'Send Now'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SwadeshiFinColors.emerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (_waSubTab == 1)
          templates.isEmpty
              ? _emptyState(context, LucideIcons.fileCode, 'No templates synced yet.')
              : Column(
                  children: templates.map((t) {
                    final r = rateForTemplateCategory(t['category']);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  (t['display_name'] ?? t['name']).toString(),
                                  style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700),
                                ),
                              ),
                              Text(
                                '₹${r.toStringAsFixed(2)}',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: SwadeshiFinColors.orange,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            (t['body'] ?? '').toString(),
                            style: GoogleFonts.inter(fontSize: 11.5, color: context.mutedTextColor),
                          ),
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => setState(() {
                                _selectedTemplateName = t['name'].toString();
                                _waSubTab = 0;
                              }),
                              child: const Text('Use Template →'),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                )
        else
          Column(
            children: [
              Row(
                children: [
                  Expanded(child: _logChip('Accepted', roi.accepted, const Color(0xFF1D4ED8))),
                  const SizedBox(width: 6),
                  Expanded(child: _logChip('Delivered', roi.delivered, SwadeshiFinColors.emerald)),
                  const SizedBox(width: 6),
                  Expanded(child: _logChip('Failed', roi.failed, SwadeshiFinColors.rose)),
                ],
              ),
              const SizedBox(height: 10),
              if (bundle.waSends.isEmpty)
                _emptyState(context, LucideIcons.history, 'No WhatsApp broadcasts sent yet.')
              else
                ...bundle.waSends.take(30).map((s) {
                  final st = (s['status'] ?? 'sent').toString().toLowerCase();
                  final col = st == 'failed'
                      ? SwadeshiFinColors.rose
                      : (st == 'delivered' || st == 'read'
                          ? SwadeshiFinColors.emerald
                          : const Color(0xFF1D4ED8));
                  final name = (s['customer_name'] ?? 'Guest').toString();
                  final init = name.isNotEmpty ? name[0].toUpperCase() : '?';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: col,
                          child: Text(
                            init,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$name • ${s['customer_phone'] ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                (s['failure_reason'] ?? s['template_name'] ?? '').toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(fontSize: 10.5, color: col),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          st == 'sent' ? 'ACCEPTED' : st.toUpperCase(),
                          style: GoogleFonts.inter(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: col,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
      ],
    );
  }

  Widget _buildGuestsTab(
    BuildContext context,
    MarketingBundle bundle,
    List<MarketingSegmentSummary> segments,
  ) {
    final activeSeg = segments.firstWhere(
      (s) => s.key == _selectedSegment,
      orElse: () => segments.first,
    );
    final hidden = bundle.customers.length - segments.first.customers.length;
    const grads = [
      [Color(0xFF0F2547), Color(0xFF1D4ED8)],
      [Color(0xFFC2410C), Color(0xFFF97316)],
      [Color(0xFF065F46), Color(0xFF10B981)],
      [Color(0xFF1E3A8A), Color(0xFF0284C7)],
      [Color(0xFFB45309), Color(0xFFF59E0B)],
      [Color(0xFF991B1B), Color(0xFFDC2626)],
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: SwadeshiFinColors.emerald.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: SwadeshiFinColors.emerald.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.shieldCheck, size: 16, color: SwadeshiFinColors.emerald),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${segments.first.customers.length} verified phones • $hidden ghost/no-phone hidden',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: SwadeshiFinColors.emerald,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.55,
          ),
          itemCount: segments.length,
          itemBuilder: (_, i) {
            final s = segments[i];
            final sel = s.key == _selectedSegment;
            final g = grads[i % grads.length];
            return InkWell(
              onTap: () => setState(() => _selectedSegment = s.key),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: g,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: sel ? Border.all(color: Colors.white, width: 2.5) : null,
                  boxShadow: [
                    BoxShadow(
                      color: (sel ? SwadeshiFinColors.orange : g.first).withValues(alpha: sel ? 0.45 : 0.18),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${s.customers.length}',
                          style: GoogleFonts.poppins(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.0,
                          ),
                        ),
                        const Spacer(),
                        const Icon(LucideIcons.users, size: 15, color: Colors.white70),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          s.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${activeSeg.title} (${activeSeg.customers.length})',
                      style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: activeSeg.customers.isEmpty ? null : () => _copyCsvSegment(activeSeg),
                    child: const Text('CSV'),
                  ),
                  ElevatedButton(
                    onPressed: activeSeg.customers.isEmpty
                        ? null
                        : () => setState(() {
                              _selectedSegment = activeSeg.key;
                              _activeTab = 1;
                              _waSubTab = 0;
                            }),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: SwadeshiFinColors.emerald,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(
                      'Blast ${fmtInr(activeSeg.customers.length * kWaRateMarketing, exact: true)}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (activeSeg.customers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No guests match this segment yet.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor),
                  ),
                )
              else
                ...activeSeg.customers.take(10).map((c) {
                  final name = (c['name'] ?? 'Guest').toString();
                  final spent = asMarketingDouble(c['total_spent']);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 15,
                          backgroundColor: const Color(0xFF1E3A8A),
                          child: Text(
                            name.isNotEmpty ? name[0].toUpperCase() : '?',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700)),
                              Text('${c['phone'] ?? ''} • ${asMarketingInt(c['visit_count'])} visits', style: GoogleFonts.inter(fontSize: 10.5, color: context.mutedTextColor)),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: SwadeshiFinColors.emerald.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            fmtInr(spent),
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: SwadeshiFinColors.emerald,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRoiTab(BuildContext context, MarketingRoiSnapshot roi) {
    final topRows = roi.campaignRows.take(5).toList();
    final maxRev = topRows.fold<double>(
      1,
      (m, r) => (r['revenue'] as double) > m ? (r['revenue'] as double) : m,
    );
    final okPct = roi.totalSent > 0
        ? (((roi.accepted + roi.delivered) / roi.totalSent) * 100).round()
        : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: MarketingRange.values.map((r) {
            final sel = r == _roiRange;
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: ChoiceChip(
                  label: Text(r.label),
                  selected: sel,
                  selectedColor: const Color(0xFF0F2547),
                  labelStyle: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : context.textColor,
                  ),
                  onSelected: (_) => setState(() => _roiRange = r),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(child: _roiKpi('${roi.totalSent}', 'WA Sent', '${roi.accepted + roi.delivered} ok • ${roi.failed} fail', const [Color(0xFF1E3A8A), Color(0xFF0284C7)])),
            const SizedBox(width: 8),
            Expanded(child: _roiKpi('${roi.totalRedemptions}', 'Redeemed', 'Promo codes used', const [Color(0xFFC2410C), Color(0xFFF97316)])),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _roiKpi(fmtInr(roi.promoRevenue), 'Revenue', 'Code-linked orders', const [Color(0xFF065F46), Color(0xFF10B981)])),
            const SizedBox(width: 8),
            Expanded(child: _roiKpi('${roi.deliveryRate.toStringAsFixed(0)}%', 'Acceptance', 'WA send health', const [Color(0xFF0F2547), Color(0xFF1D4ED8)])),
          ],
        ),
        const SizedBox(height: 12),

        // Delivery Health Split Bar
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Delivery Health', style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: [
                    Expanded(
                      flex: roi.totalSent > 0 ? okPct.clamp(1, 99) : 1,
                      child: Container(height: 12, color: const Color(0xFF1D4ED8)),
                    ),
                    Expanded(
                      flex: roi.totalSent > 0 ? (100 - okPct).clamp(1, 99) : 1,
                      child: Container(height: 12, color: SwadeshiFinColors.rose),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Accepted/Deliv $okPct%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w700, color: const Color(0xFF1D4ED8)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Failed ${roi.totalSent > 0 ? 100 - okPct : 0}%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w700, color: SwadeshiFinColors.rose),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Promo Revenue Bar Chart
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Promo Revenue by Offer', style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              SizedBox(
                height: 165,
                child: topRows.isEmpty
                    ? _emptyState(context, LucideIcons.barChart3, 'No promo revenue yet')
                    : BarChart(
                        BarChartData(
                          maxY: maxRev * 1.2,
                          gridData: const FlGridData(show: true, drawVerticalLine: false),
                          borderData: FlBorderData(show: false),
                          titlesData: FlTitlesData(
                            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                getTitlesWidget: (v, _) {
                                  final i = v.toInt();
                                  if (i < 0 || i >= topRows.length) return const SizedBox.shrink();
                                  final label = (topRows[i]['code'] as String).isNotEmpty
                                      ? (topRows[i]['code'] as String)
                                      : (topRows[i]['name'] as String);
                                  return Text(
                                    label.length > 6 ? label.substring(0, 6) : label,
                                    style: GoogleFonts.inter(fontSize: 9.5, color: context.mutedTextColor),
                                  );
                                },
                              ),
                            ),
                          ),
                          barGroups: [
                            for (int i = 0; i < topRows.length; i++)
                              BarChartGroupData(
                                x: i,
                                barRods: [
                                  BarChartRodData(
                                    toY: topRows[i]['revenue'] as double,
                                    width: 22,
                                    color: i == 0
                                        ? SwadeshiFinColors.emerald
                                        : (i == 1 ? const Color(0xFF1E3A8A) : SwadeshiFinColors.orange),
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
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
        const SizedBox(height: 12),

        // Retention Snapshot
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              Expanded(child: _retStat('${roi.repeatRate.toStringAsFixed(0)}%', 'Repeat', SwadeshiFinColors.emerald)),
              Expanded(child: _retStat(fmtInr(roi.avgOrderValue), 'Avg Order', const Color(0xFF1E3A8A))),
              Expanded(child: _retStat(fmtInr(roi.avgLifetimeValue), 'Est. LTV', SwadeshiFinColors.orange)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _miniHero(String val, String lbl, List<Color> grad) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: grad),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                val,
                style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
              ),
            ),
            Text(
              lbl,
              style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85)),
            ),
          ],
        ),
      );

  Widget _ticketStat(BuildContext context, String val, String lbl, {Color? valColor}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: context.surfaceMutedColor,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(val, style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: valColor ?? context.textColor)),
            Text(lbl, style: GoogleFonts.inter(fontSize: 9.5, color: context.mutedTextColor)),
          ],
        ),
      );

  Widget _iconAction(BuildContext context, IconData icon, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: context.surfaceMutedColor,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: context.borderColor),
          ),
          child: Icon(icon, size: 16, color: context.textColor),
        ),
      );

  Widget _subTabBtn(int idx, String label) {
    final sel = _waSubTab == idx;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _waSubTab = idx),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sel ? context.cardColor : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: sel ? const Color(0xFF0F2547) : context.mutedTextColor,
            ),
          ),
        ),
      ),
    );
  }

  Widget _logChip(String label, int count, Color color) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(
          children: [
            Text('$count', style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
            Text(label, style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      );

  Widget _roiKpi(String val, String title, String sub, List<Color> grad) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: grad),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(val, style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
            ),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.inter(fontSize: 10, color: Colors.white.withValues(alpha: 0.8))),
          ],
        ),
      );

  Widget _retStat(String val, String label, Color color) => Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(val, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
          ),
          Text(label, style: GoogleFonts.inter(fontSize: 10.5, color: context.mutedTextColor)),
        ],
      );

  Widget _emptyState(BuildContext context, IconData icon, String msg) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.borderColor),
        ),
        child: Column(
          children: [
            Icon(icon, size: 28, color: context.mutedTextColor),
            const SizedBox(height: 8),
            Text(msg, textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 12, color: context.mutedTextColor)),
          ],
        ),
      );
}
