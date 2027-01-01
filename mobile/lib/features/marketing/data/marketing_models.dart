import 'package:intl/intl.dart';

// Single source of truth matching supabase/functions/send-whatsapp-unified/index.ts
const double kWaRateMarketing = 0.93;
const double kWaRateUtility = 0.20;

enum MarketingRange {
  d7(7, '7D'),
  d30(30, '30D'),
  d90(90, '90D'),
  all(3650, 'ALL');

  final int days;
  final String label;
  const MarketingRange(this.days, this.label);
}

enum MarketingSegmentKey {
  all,
  vip,
  frequent,
  newGuests,
  birthday,
  winBack,
}

class MarketingSegmentSummary {
  final MarketingSegmentKey key;
  final String title;
  final String subtitle;
  final List<Map<String, dynamic>> customers;

  const MarketingSegmentSummary({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.customers,
  });
}

class MarketingRoiSnapshot {
  final int totalSent;
  final int accepted;
  final int delivered;
  final int failed;
  final int totalRedemptions;
  final double promoRevenue;
  final double deliveryRate;
  final double repeatRate;
  final double avgOrderValue;
  final double avgLifetimeValue;
  final List<Map<String, dynamic>> campaignRows;

  const MarketingRoiSnapshot({
    required this.totalSent,
    required this.accepted,
    required this.delivered,
    required this.failed,
    required this.totalRedemptions,
    required this.promoRevenue,
    required this.deliveryRate,
    required this.repeatRate,
    required this.avgOrderValue,
    required this.avgLifetimeValue,
    required this.campaignRows,
  });
}

double asMarketingDouble(dynamic v) {
  if (v is num) {
    final d = v.toDouble();
    return d.isFinite ? d : 0.0;
  }
  final p = double.tryParse(v?.toString() ?? '');
  return (p != null && p.isFinite) ? p : 0.0;
}

int asMarketingInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.toInt() : 0;
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

bool isGhostMarketingCustomer(Map<String, dynamic> c) {
  final name = (c['name'] ?? '').toString().trim();
  if (name.isEmpty) return true;
  if (RegExp(r'^table\s+', caseSensitive: false).hasMatch(name)) return true;
  if (RegExp(r'^t\d+$', caseSensitive: false).hasMatch(name)) return true;
  if (RegExp(
    r'^(pos|takeaway\s*customer|walk[\s-]*in(\s*customer)?|guest|jane\s*doe|test\s*customer)$',
    caseSensitive: false,
  ).hasMatch(name)) {
    return true;
  }
  return false;
}

bool hasValidMarketingPhone(dynamic raw) {
  final digits = (raw ?? '').toString().replaceAll(RegExp(r'\D'), '');
  return digits.length >= 10;
}

String derivedCampaignStatus(Map<String, dynamic> c, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);
  final status = (c['status'] ?? '').toString().toLowerCase();
  final start = DateTime.tryParse((c['start_date'] ?? '').toString())?.toLocal();
  final end = DateTime.tryParse((c['end_date'] ?? '').toString())?.toLocal();
  if (status == 'active' && end != null && DateTime(end.year, end.month, end.day).isBefore(today)) {
    return 'expired';
  }
  if (status == 'active' && start != null && DateTime(start.year, start.month, start.day).isAfter(today)) {
    return 'scheduled';
  }
  if (status.isNotEmpty) return status;
  return (c['is_active'] == true) ? 'active' : 'paused';
}

double rateForTemplateCategory(dynamic category) {
  return (category ?? '').toString().toUpperCase() == 'MARKETING'
      ? kWaRateMarketing
      : kWaRateUtility;
}

String renderWaTemplatePreview({
  required String body,
  String? customerName,
  String? restaurantName,
  String? offerText,
  String? promoCode,
  String? contactNumber,
  DateTime? now,
}) {
  final dt = now ?? DateTime.now();
  final vars = <String, String>{
    'customer_name': (customerName ?? '').trim().isNotEmpty ? customerName!.trim() : 'Sunita',
    'restaurant_name': (restaurantName ?? '').trim().isNotEmpty ? restaurantName!.trim() : 'Swadeshi Kitchen',
    'amount': (offerText ?? '').trim().isNotEmpty ? offerText!.trim() : '15% off',
    'points': '120',
    'discount_code': (promoCode ?? '').trim().isNotEmpty ? promoCode!.trim().toUpperCase() : 'OFFER15',
    'order_date': DateFormat('dd MMM yyyy').format(dt),
    'contact_number': (contactNumber ?? '').trim().isNotEmpty ? contactNumber!.trim() : '9876543210',
  };
  var out = body;
  vars.forEach((k, v) {
    out = out.replaceAll('{{$k}}', v);
  });
  final seq = [
    vars['customer_name']!,
    vars['restaurant_name']!,
    vars['amount']!,
    vars['order_date']!,
    vars['contact_number']!,
    vars['discount_code']!,
  ];
  for (int i = 0; i < seq.length; i++) {
    out = out.replaceAll('{{${i + 1}}}', seq[i]);
  }
  return out;
}

List<MarketingSegmentSummary> computeMarketingSegments(
  List<Map<String, dynamic>> customers, {
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);
  final clean = customers
      .where((c) => !isGhostMarketingCustomer(c) && hasValidMarketingPhone(c['phone']))
      .toList();

  bool hasBdaySoon(Map<String, dynamic> c) {
    final raw = (c['birthday'] ?? '').toString().trim();
    if (raw.isEmpty) return false;
    final b = DateTime.tryParse(raw)?.toLocal();
    if (b == null) return false;
    var next = DateTime(today.year, b.month, b.day);
    if (next.isBefore(today)) {
      next = DateTime(today.year + 1, b.month, b.day);
    }
    final diff = next.difference(today).inDays;
    return diff >= 0 && diff <= 30;
  }

  bool isInactive(Map<String, dynamic> c) {
    final raw = (c['last_visit_date'] ?? '').toString().trim();
    if (raw.isEmpty) return true;
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return true;
    return today.difference(DateTime(dt.year, dt.month, dt.day)).inDays > 30;
  }

  return [
    MarketingSegmentSummary(
      key: MarketingSegmentKey.all,
      title: 'All Reachable',
      subtitle: 'Verified phones',
      customers: clean,
    ),
    MarketingSegmentSummary(
      key: MarketingSegmentKey.vip,
      title: 'High Value',
      subtitle: '₹5,000+ spent',
      customers: clean.where((c) => asMarketingDouble(c['total_spent']) >= 5000).toList(),
    ),
    MarketingSegmentSummary(
      key: MarketingSegmentKey.frequent,
      title: 'Regulars',
      subtitle: '10+ visits',
      customers: clean.where((c) => asMarketingInt(c['visit_count']) >= 10).toList(),
    ),
    MarketingSegmentSummary(
      key: MarketingSegmentKey.newGuests,
      title: 'New Guests',
      subtitle: '≤ 2 visits',
      customers: clean.where((c) => asMarketingInt(c['visit_count']) <= 2).toList(),
    ),
    MarketingSegmentSummary(
      key: MarketingSegmentKey.birthday,
      title: 'Birthday Soon',
      subtitle: 'Next 30 days',
      customers: clean.where(hasBdaySoon).toList(),
    ),
    MarketingSegmentSummary(
      key: MarketingSegmentKey.winBack,
      title: 'Win-Back',
      subtitle: '30+ days inactive',
      customers: clean.where(isInactive).toList(),
    ),
  ];
}

MarketingRoiSnapshot computeMarketingRoi({
  required List<Map<String, dynamic>> campaigns,
  required List<Map<String, dynamic>> waSends,
  required List<Map<String, dynamic>> templates,
  required List<Map<String, dynamic>> customers,
  required List<Map<String, dynamic>> orders,
  required MarketingRange range,
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final cutoff = range == MarketingRange.all
      ? DateTime(2000, 1, 1)
      : DateTime(ref.year, ref.month, ref.day - (range.days - 1));

  final tplCat = <String, String>{};
  for (final t in templates) {
    final name = (t['name'] ?? '').toString();
    if (name.isNotEmpty) {
      tplCat[name] = (t['category'] ?? 'UTILITY').toString().toUpperCase();
    }
  }

  final rangeSends = waSends.where((s) {
    final dt = DateTime.tryParse((s['sent_at'] ?? s['created_at'] ?? '').toString())?.toLocal();
    if (dt == null) return false;
    return !dt.isBefore(cutoff);
  }).toList();

  int accepted = 0, delivered = 0, failed = 0;
  for (final s in rangeSends) {
    final st = (s['status'] ?? '').toString().toLowerCase();
    if (st == 'delivered' || st == 'read') {
      delivered++;
    } else if (st == 'failed') {
      failed++;
    } else {
      accepted++;
    }
  }

  final rangeOrders = orders.where((o) {
    if ((o['status'] ?? '').toString().toLowerCase() == 'cancelled') return false;
    final dt = DateTime.tryParse((o['created_at'] ?? '').toString())?.toLocal();
    if (dt == null) return false;
    return !dt.isBefore(cutoff);
  }).toList();

  final aov = rangeOrders.isNotEmpty
      ? rangeOrders.fold<double>(0, (s, o) => s + asMarketingDouble(o['total'])) /
          rangeOrders.length
      : 0.0;

  final realCusts = customers.where((c) => !isGhostMarketingCustomer(c)).toList();
  final repeatRate = realCusts.isNotEmpty
      ? (realCusts.where((c) => asMarketingInt(c['visit_count']) > 1).length /
              realCusts.length) *
          100
      : 0.0;
  final avgLtv = realCusts.isNotEmpty
      ? realCusts.fold<double>(0, (s, c) => s + asMarketingDouble(c['total_spent'])) /
          realCusts.length
      : 0.0;

  int totalRedemptions = 0;
  double promoRevenue = 0;
  final campaignRows = <Map<String, dynamic>>[];

  for (final c in campaigns) {
    final cid = (c['id'] ?? '').toString();
    final code = (c['promotion_code'] ?? '').toString().trim().toLowerCase();
    final cSends = rangeSends.where((s) => (s['campaign_id'] ?? '').toString() == cid).toList();
    double cCost = 0;
    for (final s in cSends) {
      final st = (s['status'] ?? '').toString().toLowerCase();
      final wasAccepted = (s['sent_at'] ?? '').toString().trim().isNotEmpty;
      // Accepted messages (sent_at set) were already deducted from wallet even if
      // a later delivery webhook marks status as failed.
      if (st != 'failed' || wasAccepted) {
        cCost += rateForTemplateCategory(tplCat[(s['template_name'] ?? '').toString()]);
      }
    }
    int redeemed = 0;
    double rev = 0;
    if (code.isNotEmpty) {
      final escaped = RegExp.escape(code);
      final codeRe = RegExp('(?<![a-z0-9_])$escaped(?![a-z0-9_])', caseSensitive: false);
      for (final o in rangeOrders) {
        final notes = (o['discount_notes'] ?? '').toString();
        if (notes.isNotEmpty && codeRe.hasMatch(notes)) {
          redeemed++;
          rev += asMarketingDouble(o['total']);
        }
      }
    }
    totalRedemptions += redeemed;
    promoRevenue += rev;
    campaignRows.add({
      'id': cid,
      'name': (c['name'] ?? '').toString(),
      'code': (c['promotion_code'] ?? '').toString().toUpperCase(),
      'sent': cSends.length,
      'cost': cCost,
      'redeemed': redeemed,
      'revenue': rev,
    });
  }
  campaignRows.sort(
    (a, b) => (b['revenue'] as double).compareTo(a['revenue'] as double),
  );

  final totalSent = rangeSends.length;
  final deliveryRate = totalSent > 0 ? ((accepted + delivered) / totalSent) * 100 : 0.0;

  return MarketingRoiSnapshot(
    totalSent: totalSent,
    accepted: accepted,
    delivered: delivered,
    failed: failed,
    totalRedemptions: totalRedemptions,
    promoRevenue: promoRevenue,
    deliveryRate: deliveryRate,
    repeatRate: repeatRate,
    avgOrderValue: aov,
    avgLifetimeValue: avgLtv,
    campaignRows: campaignRows,
  );
}

String escapeMarketingCsv(dynamic raw) {
  var s = (raw ?? '').toString();
  if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}
