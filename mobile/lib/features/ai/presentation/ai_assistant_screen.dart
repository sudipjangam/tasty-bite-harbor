import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../../../core/access/access_controller.dart';
import '../../../core/network/supabase_config.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/offline_status_banner.dart';
import '../../../core/offline/offline_sync_manager.dart';
import '../../../core/theme/app_theme.dart';
import '../../quickserve/presentation/daily_summary_sheet.dart';

class AiChatMessage {
  final String role; // 'user' | 'assistant'
  final String content;

  const AiChatMessage({required this.role, required this.content});
}

class AiAssistantScreen extends StatefulWidget {
  final List<AiChatMessage>? initialMessages;

  const AiAssistantScreen({super.key, this.initialMessages});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late List<AiChatMessage> _messages;
  bool _sending = false;

  static const _samplePrompts = [
    'Give me today\'s sales & top items summary',
    'Which inventory items are low on stock?',
    'How can we improve weekend table turnover?',
    'Show cash vs UPI vs card payment split',
  ];

  @override
  void initState() {
    super.initState();
    _messages = widget.initialMessages ??
        [
          const AiChatMessage(
            role: 'assistant',
            content:
                'Hi! Ask me anything about sales, top-selling dishes, inventory stock levels, or staff operations.',
          ),
        ];
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<String> _buildOfflineInsights(String prompt) async {
    final rid = AccessController().restaurantId ?? '';
    if (rid.isEmpty) {
      return 'Offline mode active. Sign in with an outlet first to inspect cached data.';
    }
    final orders = await OfflineSyncManager().mergeWithMirrors(
      'orders',
      rid,
      await OfflineSyncManager().loadSnapshot('orders', rid),
    );
    final inv = await OfflineSyncManager().loadSnapshot('inventory_items', rid);
    final stats = computeDailySummaryStats(orders);
    final lowStock = inv.where((i) {
      final qty = (i['quantity'] as num?)?.toDouble() ?? 0.0;
      final minQty = (i['min_quantity'] as num?)?.toDouble() ?? 5.0;
      return qty <= minQty;
    }).toList();

    final lower = prompt.toLowerCase();
    if (lower.contains('stock') || lower.contains('inventory')) {
      if (lowStock.isEmpty) {
        return 'Cached Inventory (${inv.length} items): All tracked stock levels look healthy above minimum thresholds.';
      }
      final names = lowStock.take(6).map((e) => '${e['name']} (${e['quantity']} ${e['unit'] ?? ''})').join(', ');
      return 'Low Stock Alert (${lowStock.length} item(s) in cached snapshot): $names.';
    }

    final topText = stats.topItems.isEmpty
        ? 'No items cached yet'
        : stats.topItems.take(3).map((e) => '${e['name']} (${e['quantity']}x)').join(', ');
    return 'Offline Snapshot Insights:\n• Orders: ${stats.totalOrders} (${stats.ncOrders} NC)\n• Revenue: ₹${stats.netRevenue.toStringAsFixed(0)} (Cash ₹${stats.cashTotal.toStringAsFixed(0)}, UPI ₹${stats.upiTotal.toStringAsFixed(0)}, Card ₹${stats.cardTotal.toStringAsFixed(0)})\n• Top Dishes: $topText';
  }

  Future<void> _sendMessage([String? overridePrompt]) async {
    final text = (overridePrompt ?? _inputController.text).trim();
    if (text.isEmpty || _sending) return;

    if (overridePrompt == null) _inputController.clear();
    setState(() {
      _messages.add(AiChatMessage(role: 'user', content: text));
      _sending = true;
    });
    _scrollToBottom();

    String replyText;
    final rid = AccessController().restaurantId;

    if (ConnectivityService().isOnline.value && rid != null && rid.isNotEmpty) {
      try {
        final payloadMessages = _messages
            .map((m) => {'role': m.role, 'content': m.content})
            .toList();
        final res = await SupabaseConfig.client.functions.invoke(
          'chat-with-gemini',
          body: {'messages': payloadMessages, 'restaurantId': rid},
        );
        final data = res.data;
        if (data is Map &&
            data['message'] is Map &&
            data['message']['content'] != null) {
          replyText = data['message']['content'].toString();
        } else {
          replyText = await _buildOfflineInsights(text);
        }
        ConnectivityService().reportNetworkSuccess();
      } catch (e) {
        debugPrint('[AiAssistant] edge note -> local fallback: $e');
        ConnectivityService().reportNetworkFailure();
        replyText = await _buildOfflineInsights(text);
      }
    } else {
      replyText = await _buildOfflineInsights(text);
    }

    if (!mounted) return;
    setState(() {
      _messages.add(AiChatMessage(role: 'assistant', content: replyText));
      _sending = false;
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF22D3EE), Color(0xFF3B82F6)],
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(LucideIcons.sparkles, color: Colors.white, size: 16),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'AI Restaurant Assistant',
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Clear chat',
            onPressed: () {
              setState(() {
                _messages = [
                  const AiChatMessage(
                    role: 'assistant',
                    content: 'Chat cleared. What would you like to analyze?',
                  ),
                ];
              });
            },
            icon: const Icon(LucideIcons.trash2, size: 18),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineStatusBanner(),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              itemCount: _samplePrompts.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, idx) => ActionChip(
                label: Text(_samplePrompts[idx]),
                onPressed: () => _sendMessage(_samplePrompts[idx]),
              ),
            ),
          ),
          Divider(height: 1, color: context.borderColor),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(14),
              itemCount: _messages.length + (_sending ? 1 : 0),
              itemBuilder: (_, idx) {
                if (idx == _messages.length) {
                  return const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.all(10),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                final msg = _messages[idx];
                final isUser = msg.role == 'user';
                return Align(
                  alignment:
                      isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 560),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: isUser ? AppColors.primary : context.cardColor,
                      borderRadius: BorderRadius.circular(16),
                      border: isUser ? null : Border.all(color: context.borderColor),
                    ),
                    child: Text(
                      msg.content,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        height: 1.4,
                        color: isUser ? Colors.white : context.textColor,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                color: context.cardColor,
                border: Border(top: BorderSide(color: context.borderColor)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: const InputDecoration(
                        hintText: 'Ask about sales, stock, menu, staff...',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _sending ? null : () => _sendMessage(),
                    child: const Icon(LucideIcons.send, size: 17),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
