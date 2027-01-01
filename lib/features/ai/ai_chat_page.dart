import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/api_client.dart';
import '../../core/formatters.dart';
import '../../core/markdown_lite.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/category_rules.dart';
import '../../providers.dart';

const _doneProposalPrefsKey = 'eryue_ai_done_proposals_v1';

class _ChatProposal {
  _ChatProposal({
    required this.id,
    required this.action,
    required this.summary,
    required this.data,
  });

  factory _ChatProposal.fromJson(Map<String, dynamic> raw) {
    final serverStatus = raw['status']?.toString().toUpperCase();
    final p = _ChatProposal(
      id: raw['id']?.toString() ?? '',
      action: raw['action']?.toString() ?? '',
      summary: raw['summary']?.toString() ?? '',
      data: Map<String, dynamic>.from(raw['data'] as Map? ?? const {}),
    );
    if (serverStatus == 'CONFIRMED') p.status = 'done';
    if (serverStatus == 'CANCELLED') p.status = 'cancelled';
    return p;
  }

  final String id;
  final String action;
  final String summary;
  final Map<String, dynamic> data;
  String status = 'pending'; // pending / done / cancelled
  String? error;
}

class _ChatMsg {
  _ChatMsg({
    required this.id,
    required this.role,
    required this.content,
    this.tools = const [],
    this.proposals = const [],
    this.streaming = false,
  });

  String id;
  final String role; // USER / ASSISTANT
  String content;
  List<String> tools;
  List<_ChatProposal> proposals;
  bool streaming;
  bool error = false;
  String? feedback;
}

class AiChatPage extends ConsumerStatefulWidget {
  const AiChatPage({super.key, this.initialPrompt});

  final String? initialPrompt;

  @override
  ConsumerState<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends ConsumerState<AiChatPage> {
  static const _defaultSuggestions = [
    '这个月花了多少钱？',
    '我哪类支出最多？',
    '我的财务健康怎么样？',
    '本月预算还剩多少？',
  ];

  final _messages = <_ChatMsg>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<String> _suggestions = _defaultSuggestions;
  Set<String> _doneProposalIds = {};
  String? _conversationId;
  bool _streaming = false;
  bool _loadingHistory = false;
  StreamSubscription<SseEvent>? _sub;
  Completer<void>? _activeCompleter;

  @override
  void initState() {
    super.initState();
    Future.microtask(_bootstrap);
  }

  Future<void> _bootstrap() async {
    await _loadInitial();
    final prompt = widget.initialPrompt?.trim() ?? '';
    if (prompt.isEmpty || !mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || _streaming) return;
    await _send(prompt);
  }

  Future<void> _loadInitial() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _doneProposalIds = (prefs.getStringList(_doneProposalPrefsKey) ?? const []).toSet();
    } catch (_) {}
    try {
      if (!ref.read(sessionProvider).loggedIn) return;
      final raw = await ref.read(apiClientProvider).get('/ai/suggestions', query: {'month': currentMonth()});
      final items = ((raw as Map)['items'] as List? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (!mounted || items.isEmpty) return;
      setState(() => _suggestions = items);
    } catch (_) {}
  }

  Future<void> _markProposalHandled(String id) async {
    if (id.isEmpty) return;
    _doneProposalIds = {..._doneProposalIds, id};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_doneProposalPrefsKey, _doneProposalIds.toList());
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent + 140,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _newChat() {
    if (_streaming) return;
    setState(() {
      _conversationId = null;
      _messages.clear();
    });
  }

  Future<void> _openHistory() async {
    if (_streaming) return;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _ConversationSheet(api: ref.read(apiClientProvider)),
    );
    if (result == null || !mounted) return;
    if (result == '__new__') {
      _newChat();
      return;
    }
    await _loadConversation(result);
  }

  Future<void> _loadConversation(String id) async {
    setState(() {
      _loadingHistory = true;
      _conversationId = id;
      _messages.clear();
    });
    try {
      final api = ref.read(apiClientProvider);
      final all = <Map<String, dynamic>>[];
      var page = 1;
      var totalPages = 1;
      while (page <= totalPages) {
        final raw = await api.get('/ai/conversations/$id/messages', query: {'page': page, 'pageSize': 100});
        final map = Map<String, dynamic>.from(raw as Map);
        final list = (map['data'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e));
        all.addAll(list);
        totalPages = ((map['pagination'] as Map?)?['totalPages'] as num?)?.toInt() ?? 1;
        page++;
        if (page > 20) break;
      }
      final msgs = <_ChatMsg>[];
      final pendingTools = <String>[];
      final pendingProposals = <_ChatProposal>[];
      for (final m in all) {
        final role = m['role']?.toString();
        if (role == 'TOOL') {
          final raw = m['content']?.toString() ?? '';
          final name = m['toolName']?.toString() ?? (raw.contains(' ') ? raw.split(' ').first : '');
          final label = _toolLabel(name);
          if (raw.contains('failed') || raw.contains('error')) {
            pendingTools.add('$label 未执行');
          } else if (raw.contains('completed')) {
            pendingTools.add('$label ✓');
          } else {
            pendingTools.add(label.isEmpty ? '工具调用' : label);
          }
        } else if (role == 'PROPOSAL') {
          try {
            final map = Map<String, dynamic>.from(jsonDecode(m['content']?.toString() ?? '{}') as Map);
            final p = _ChatProposal.fromJson(map);
            if (p.id.isNotEmpty) {
              if (p.status == 'pending' && _doneProposalIds.contains(p.id)) p.status = 'done';
              pendingProposals.add(p);
            }
          } catch (_) {}
        } else if (role == 'USER') {
          msgs.add(_ChatMsg(id: m['id'].toString(), role: 'USER', content: m['content']?.toString() ?? ''));
        } else if (role == 'ASSISTANT') {
          msgs.add(_ChatMsg(
            id: m['id'].toString(),
            role: 'ASSISTANT',
            content: m['content']?.toString() ?? '',
            tools: List.of(pendingTools),
            proposals: List.of(pendingProposals),
          ));
          pendingTools.clear();
          pendingProposals.clear();
        }
      }
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(msgs);
        _loadingHistory = false;
      });
      _scrollToBottom();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loadingHistory = false);
      showAppSnack(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingHistory = false);
      showAppSnack(context, '对话记录加载失败', error: true);
    }
  }

  void _stopStreaming() {
    if (!_streaming) return;
    _sub?.cancel();
    _sub = null;
    if (_messages.isNotEmpty) {
      final last = _messages.last;
      if (last.role == 'ASSISTANT' && last.streaming) {
        if (last.content.trim().isEmpty) last.content = '已停止生成';
        last.streaming = false;
      }
    }
    setState(() => _streaming = false);
    final c = _activeCompleter;
    if (c != null && !c.isCompleted) c.complete();
  }

  Future<void> _send([String? preset]) async {
    if (_streaming) return;
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty) return;
    _input.clear();
    FocusScope.of(context).unfocus();
    final now = DateTime.now().microsecondsSinceEpoch;
    final userId = 'u_$now';
    final assistantId = 'a_$now';
    setState(() {
      _messages.add(_ChatMsg(id: userId, role: 'USER', content: text));
      _messages.add(_ChatMsg(id: assistantId, role: 'ASSISTANT', content: '', streaming: true));
      _streaming = true;
    });
    _scrollToBottom();
    final assistant = _messages.last;
    final completer = Completer<void>();
    _activeCompleter = completer;
    try {
      final stream = ref.read(apiClientProvider).chatStream(
            conversationId: _conversationId,
            message: text,
            clientTime: isoWithLocalOffset(DateTime.now()),
            timezone: 'Asia/Shanghai',
          );
      _sub = stream.listen(
        (event) {
          switch (event.event) {
            case 'meta':
              final cid = event.data['conversationId']?.toString();
              final mid = event.data['messageId']?.toString();
              if ((cid != null && _conversationId != cid) || (mid != null && mid.isNotEmpty)) {
                setState(() {
                  if (cid != null) _conversationId = cid;
                  if (mid != null && mid.isNotEmpty) assistant.id = mid;
                });
              }
            case 'tool':
              final name = event.data['name']?.toString() ?? '';
              final status = event.data['status']?.toString() ?? '';
              final label = _toolLabel(name);
              final list = List<String>.from(assistant.tools);
              list.removeWhere((e) => e == label || e == '$label ✓' || e == '$label 未执行');
              if (status == 'started') {
                list.add(label);
              } else if (status == 'completed') {
                list.add('$label ✓');
              } else {
                list.add('$label 未执行');
              }
              setState(() => assistant.tools = list);
              _scrollToBottom();
            case 'proposal':
              try {
                final p = _ChatProposal.fromJson(Map<String, dynamic>.from(event.data));
                if (p.id.isNotEmpty) {
                  setState(() => assistant.proposals = [...assistant.proposals, p]);
                  _scrollToBottom();
                }
              } catch (_) {}
            case 'delta':
              final delta = event.data['text']?.toString() ?? '';
              if (delta.isNotEmpty) {
                setState(() => assistant.content += delta);
                _scrollToBottom();
              }
            case 'done':
              final mid = event.data['messageId']?.toString();
              setState(() {
                if (mid != null && mid.isNotEmpty) assistant.id = mid;
                assistant.streaming = false;
                _streaming = false;
              });
              ref.invalidate(aiConversationsProvider);
              if (!completer.isCompleted) completer.complete();
            case 'error':
              final message = event.data['message']?.toString() ?? 'AI 服务暂时不可用';
              setState(() {
                assistant.content = assistant.content.isEmpty ? message : '${assistant.content}\n\n$message';
                assistant.streaming = false;
                assistant.error = true;
                _streaming = false;
              });
              if (!completer.isCompleted) completer.complete();
          }
        },
        onError: (Object e) {
          final message = e is ApiException ? e.message : '连接中断，请稍后重试';
          setState(() {
            assistant.content = assistant.content.isEmpty ? message : '${assistant.content}\n\n$message';
            assistant.streaming = false;
            assistant.error = true;
            _streaming = false;
          });
          if (!completer.isCompleted) completer.complete();
        },
        onDone: () {
          if (assistant.streaming) {
            setState(() {
              assistant.streaming = false;
              _streaming = false;
            });
          }
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );
      // 等待流结束（带兜底超时，避免 UI 永久锁住）。
      await completer.future.timeout(const Duration(minutes: 4), onTimeout: () {
        _sub?.cancel();
        if (mounted) {
          setState(() {
            assistant.streaming = false;
            _streaming = false;
          });
        }
      });
    } on ApiException catch (e) {
      setState(() {
        assistant.content = e.message;
        assistant.streaming = false;
        assistant.error = true;
        _streaming = false;
      });
    } catch (_) {
      setState(() {
        assistant.content = '发送失败，请检查网络后重试';
        assistant.streaming = false;
        assistant.error = true;
        _streaming = false;
      });
    } finally {
      if (identical(_activeCompleter, completer)) _activeCompleter = null;
    }
  }

  Future<void> _sendFeedback(_ChatMsg msg, String vote) async {
    if (msg.streaming || msg.error || msg.content.trim().isEmpty) return;
    if (msg.id.startsWith('a_')) return;
    final previous = msg.feedback;
    if (previous == vote) return;
    setState(() => msg.feedback = vote);
    try {
      await ref.read(apiClientProvider).post('/ai/messages/${msg.id}/feedback', data: {'vote': vote});
    } catch (e) {
      if (!mounted) return;
      setState(() => msg.feedback = previous);
      showAppSnack(context, e is ApiException ? e.message : '反馈提交失败', error: true);
    }
  }

  Future<void> _applyLocalProposal(Map<String, dynamic> apply) async {
    final kind = apply['kind']?.toString() ?? '';
    final data = Map<String, dynamic>.from(apply['data'] as Map? ?? const {});
    final rules = await CategoryRulesStore.load();
    if (kind == 'CATEGORY_RULE') {
      final keyword = data['keyword']?.toString().trim() ?? '';
      final categoryId = data['categoryId']?.toString() ?? '';
      if (keyword.isEmpty || categoryId.isEmpty) throw const FormatException('规则数据不完整');
      final exists = rules.any((r) => r.keyword.toLowerCase() == keyword.toLowerCase() && r.categoryId == categoryId);
      if (!exists) {
        rules.add(CategoryRule(
          id: const Uuid().v4(),
          keyword: keyword,
          categoryId: categoryId,
          type: data['type']?.toString() ?? 'EXPENSE',
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ));
        await CategoryRulesStore.save(rules);
      }
    } else if (kind == 'DELETE_CATEGORY_RULE') {
      final ruleId = data['ruleId']?.toString() ?? '';
      final keyword = data['keyword']?.toString().trim().toLowerCase() ?? '';
      final categoryId = data['categoryId']?.toString() ?? '';
      rules.removeWhere((r) {
        if (ruleId.isNotEmpty && r.id == ruleId) return true;
        if (keyword.isEmpty || r.keyword.toLowerCase() != keyword) return false;
        return categoryId.isEmpty || r.categoryId == categoryId;
      });
      await CategoryRulesStore.save(rules);
    }
  }

  Future<void> _confirmProposal(_ChatMsg msg, _ChatProposal proposal) async {
    if (proposal.status != 'pending' || proposal.id.isEmpty) return;
    try {
      final raw = await ref.read(apiClientProvider).post('/ai/proposals/${proposal.id}/confirm', data: const {});
      final map = Map<String, dynamic>.from(raw as Map);
      final result = Map<String, dynamic>.from(map['result'] as Map? ?? const {});
      final apply = result['applyLocally'] is Map ? Map<String, dynamic>.from(result['applyLocally'] as Map) : null;
      var localRuleApplied = false;
      if (apply != null) {
        await _applyLocalProposal(apply);
        localRuleApplied = true;
      }
      await _markProposalHandled(proposal.id);
      if (!mounted) return;
      setState(() {
        proposal.status = 'done';
        proposal.error = null;
      });
      ref.invalidate(ledgerDataProvider);
      ref.invalidate(followupsProvider);
      if (!localRuleApplied) {
        await ref.read(syncProvider.notifier).syncNow(silent: true);
      }
      if (!mounted) return;
      showAppSnack(context, localRuleApplied ? '规则已保存，可到「自动分类规则」一键回溯历史账单（可撤销）' : '已执行，账本已同步');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => proposal.error = e.message);
      showAppSnack(context, '执行失败：${e.message}', error: true);
    } catch (e) {
      if (!mounted) return;
      final message = e is FormatException ? e.message : e.toString();
      setState(() => proposal.error = message);
      showAppSnack(context, '执行失败：$message', error: true);
    }
  }

  Future<void> _cancelProposal(_ChatProposal proposal) async {
    if (proposal.status != 'pending' || proposal.id.isEmpty) return;
    try {
      await ref.read(apiClientProvider).post('/ai/proposals/${proposal.id}/cancel');
      await _markProposalHandled(proposal.id);
      if (!mounted) return;
      setState(() => proposal.status = 'cancelled');
    } on ApiException catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
    }
  }

  String _toolLabel(String name) {
    const map = {
      'get_month_summary': '查询月度汇总',
      'get_monthly_stats': '查询月度统计',
      'get_financial_health': '查询财务健康',
      'get_budget_progress': '查询预算执行',
      'search_transactions': '搜索账单明细',
      'list_accounts_categories': '查询账户与分类',
      'propose_create_transaction': '生成新增账单卡片',
      'propose_update_transaction': '生成修改账单卡片',
      'propose_delete_transaction': '生成删除账单卡片',
      'propose_set_budget': '生成预算卡片',
      'propose_delete_budget': '生成删除预算卡片',
      'propose_create_savings_plan': '生成新建攒钱计划卡片',
      'propose_contribute_savings_plan': '生成攒钱计划存取卡片',
      'propose_delete_savings_plan': '生成删除攒钱计划卡片',
      'propose_create_category_rule': '生成新增分类规则卡片',
      'propose_delete_category_rule': '生成删除分类规则卡片',
      'list_savings_plans': '查询攒钱计划',
      'save_memory': '保存长期记忆',
    };
    return map[name] ?? name;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('AI 助手'),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: AppColors.lemon, borderRadius: BorderRadius.circular(999)),
              child: const Text('DeepSeek', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: AppColors.ink)),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '新对话',
            onPressed: _messages.isEmpty || _streaming ? null : _newChat,
            icon: const Icon(Icons.add_comment_outlined),
          ),
          IconButton(
            tooltip: '历史对话',
            onPressed: _streaming ? null : _openHistory,
            icon: const Icon(Icons.history_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loadingHistory
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? _buildWelcome(theme, scheme)
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                        itemCount: _messages.length,
                        itemBuilder: (ctx, i) {
                          final msg = _messages[i];
                          return _MessageBubble(
                            msg: msg,
                            toolLabel: _toolLabel,
                            onConfirmProposal: (p) => _confirmProposal(msg, p),
                            onCancelProposal: _cancelProposal,
                            onFeedback: (vote) => _sendFeedback(msg, vote),
                          );
                        },
                      ),
          ),
          Container(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF20335F).withValues(alpha: theme.brightness == Brightness.light ? 0.08 : 0.2),
                  blurRadius: 18,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: _streaming ? '正在回答中，可点停止…' : '问账本，或说“帮我记一笔午饭 25”…',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 46,
                      height: 46,
                      child: FilledButton(
                        onPressed: _streaming ? _stopStreaming : () => _send(),
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: _streaming
                            ? const Icon(Icons.stop_rounded, size: 22)
                            : const Icon(Icons.arrow_upward_rounded, size: 21),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWelcome(ThemeData theme, ColorScheme scheme) {
    final light = theme.brightness == Brightness.light;
    final colors = [AppColors.blueSoft, AppColors.lemonSoft, AppColors.orangeSoft, AppColors.mint];
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      children: [
        const Center(child: MascotImage(size: 120)),
        const SizedBox(height: 6),
        Text(
          '账本助手',
          style: AppTheme.cjkTitleStyle(fontSize: 30, color: theme.colorScheme.onSurface, letterSpacing: 1.4),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 22),
        Text('可以这样问', style: theme.textTheme.titleMedium),
        const SizedBox(height: 10),
        ..._suggestions.asMap().entries.map((entry) {
          final i = entry.key;
          final s = entry.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SoftCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              radius: 20,
              shadow: false,
              onTap: _streaming ? null : () => _send(s),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: light ? colors[i % colors.length] : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(Icons.chat_bubble_rounded, size: 18, color: scheme.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800))),
                  Icon(Icons.north_east_rounded, size: 16, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 4),
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          radius: 18,
          shadow: false,
          color: theme.brightness == Brightness.light ? AppColors.lemonSoft : scheme.surfaceContainerHighest,
          child: Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '新增、修改、删除账单或设置预算时，助手会先生成待确认卡片，点确认才写入。',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.msg,
    required this.toolLabel,
    required this.onConfirmProposal,
    required this.onCancelProposal,
    required this.onFeedback,
  });

  final _ChatMsg msg;
  final String Function(String) toolLabel;
  final void Function(_ChatProposal) onConfirmProposal;
  final void Function(_ChatProposal) onCancelProposal;
  final void Function(String) onFeedback;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isUser = msg.role == 'USER';
    if (isUser) {
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6, left: 44),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(5),
              ),
            ),
            child: Text(msg.content, style: TextStyle(color: scheme.onPrimary, fontSize: 14.5, height: 1.45)),
          ),
        ),
      );
    }
    final canFeedback = !msg.streaming && !msg.error && msg.content.trim().isNotEmpty && !msg.id.startsWith('a_');
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8, right: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MascotImage(size: 34),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (msg.tools.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: msg.tools.map((t) {
                        final done = t.endsWith('✓');
                        final failed = t.contains('未执行');
                        return TagPill(
                          label: t,
                          color: failed ? scheme.error : (done ? AppColors.success : AppColors.gold),
                          icon: failed
                              ? Icons.error_outline_rounded
                              : (done ? Icons.check_circle_outline_rounded : Icons.autorenew_rounded),
                          dense: true,
                        );
                      }).toList(),
                    ),
                  ),
                if (msg.content.isNotEmpty || (msg.content.isEmpty && msg.streaming))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: msg.error ? scheme.errorContainer.withValues(alpha: 0.35) : scheme.surface,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(5),
                        topRight: Radius.circular(18),
                        bottomLeft: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                      ),
                      border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
                    ),
                    child: msg.content.isEmpty && msg.streaming
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                              const SizedBox(width: 8),
                              Text(
                                msg.tools.isEmpty ? '正在思考…' : '正在查询账本…',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (msg.content.isNotEmpty) MarkdownLite(msg.content),
                              if (msg.streaming)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(width: 6, height: 6, decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle)),
                                      const SizedBox(width: 5),
                                      Text('回答中…', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                if (msg.proposals.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: msg.content.isNotEmpty ? 8 : 0),
                    child: Column(
                      children: [
                        for (final p in msg.proposals)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _ProposalCard(
                              proposal: p,
                              onConfirm: () => onConfirmProposal(p),
                              onCancel: () => onCancelProposal(p),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (msg.streaming && msg.content.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 6, height: 6, decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                        Text('回答中…', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
                      ],
                    ),
                  ),
                if (canFeedback)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _FeedbackButton(
                          icon: Icons.thumb_up_alt_rounded,
                          selected: msg.feedback == 'UP',
                          tooltip: '有帮助',
                          onTap: () => onFeedback('UP'),
                        ),
                        const SizedBox(width: 2),
                        _FeedbackButton(
                          icon: Icons.thumb_down_alt_rounded,
                          selected: msg.feedback == 'DOWN',
                          tooltip: '不太准',
                          onTap: () => onFeedback('DOWN'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackButton extends StatelessWidget {
  const _FeedbackButton({
    required this.icon,
    required this.selected,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            icon,
            size: 15,
            color: selected ? scheme.primary : scheme.onSurfaceVariant.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}

class _ProposalCard extends StatelessWidget {
  const _ProposalCard({required this.proposal, required this.onConfirm, required this.onCancel});

  final _ChatProposal proposal;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  String _title() {
    switch (proposal.action) {
      case 'CREATE_TRANSACTION':
        return '新增账单';
      case 'UPDATE_TRANSACTION':
        return '修改账单';
      case 'DELETE_TRANSACTION':
        return '删除账单';
      case 'SET_BUDGET':
        return '设置预算';
      case 'DELETE_BUDGET':
        return '删除预算';
      case 'CREATE_SAVINGS_PLAN':
        return '新建攒钱计划';
      case 'CONTRIBUTE_SAVINGS_PLAN':
        return '攒钱计划存取';
      case 'DELETE_SAVINGS_PLAN':
        return '删除攒钱计划';
      case 'CREATE_CATEGORY_RULE':
        return '新增自动分类规则';
      case 'DELETE_CATEGORY_RULE':
        return '删除自动分类规则';
      default:
        return '待确认操作';
    }
  }

  IconData _icon() {
    switch (proposal.action) {
      case 'CREATE_TRANSACTION':
        return Icons.add_circle_outline_rounded;
      case 'UPDATE_TRANSACTION':
        return Icons.edit_outlined;
      case 'DELETE_TRANSACTION':
        return Icons.delete_outline_rounded;
      case 'SET_BUDGET':
        return Icons.savings_outlined;
      case 'DELETE_BUDGET':
        return Icons.money_off_csred_outlined;
      case 'CREATE_SAVINGS_PLAN':
        return Icons.flag_outlined;
      case 'CONTRIBUTE_SAVINGS_PLAN':
        return Icons.savings_rounded;
      case 'DELETE_SAVINGS_PLAN':
        return Icons.flag_circle_outlined;
      case 'CREATE_CATEGORY_RULE':
        return Icons.auto_awesome_outlined;
      case 'DELETE_CATEGORY_RULE':
        return Icons.label_off_outlined;
      default:
        return Icons.fact_check_outlined;
    }
  }

  Color _accent(BuildContext context) {
    if (proposal.action.startsWith('DELETE_')) return Theme.of(context).colorScheme.error;
    if (proposal.action.contains('BUDGET')) return AppColors.tangerine;
    if (proposal.action.contains('SAVINGS')) return AppColors.green;
    if (proposal.action.contains('CATEGORY_RULE')) return AppColors.gold;
    return AppColors.blue;
  }

  List<Widget> _detailRows(BuildContext context, ThemeData theme) {
    final d = proposal.data;
    final muted = theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, height: 1.45);
    final bold = const TextStyle(fontSize: 13, fontWeight: FontWeight.w700);
    switch (proposal.action) {
      case 'CREATE_TRANSACTION':
        final type = d['type']?.toString();
        final typeLabel = type == 'INCOME' ? '收入' : (type == 'TRANSFER' ? '转账' : '支出');
        final amount = formatYuan((d['amountCents'] as num?)?.toInt() ?? 0);
        final where = type == 'TRANSFER'
            ? '${d['accountName'] ?? ''} → ${d['toAccountName'] ?? ''}'
            : '${d['categoryName'] ?? '未分类'} · ${d['accountName'] ?? ''}';
        final when = (d['occurredAt']?.toString() ?? '').replaceAll('T', ' ');
        final extra = [d['merchant'], d['note']].map((e) => e?.toString().trim() ?? '').where((e) => e.isNotEmpty).join(' · ');
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('$typeLabel ', style: theme.textTheme.bodySmall),
              Text('¥$amount', style: AppTheme.numberStyle(fontSize: 26, fontWeight: FontWeight.w700, color: _accent(context))),
            ],
          ),
          const SizedBox(height: 4),
          Text(where, style: bold),
          if (when.isNotEmpty) Text(when, style: muted),
          if (extra.isNotEmpty) Text(extra, style: muted),
        ];
      case 'UPDATE_TRANSACTION':
        final before = Map<String, dynamic>.from(d['before'] as Map? ?? const {});
        final after = Map<String, dynamic>.from(d['after'] as Map? ?? const {});
        final changed = (d['changedFields'] as List? ?? const []).map((e) => e.toString()).toList();
        final labels = {
          'amountCents': '金额',
          'accountId': '账户',
          'toAccountId': '转入账户',
          'categoryId': '分类',
          'occurredAt': '时间',
          'note': '备注',
          'merchant': '商家',
          'tagIds': '标签',
        };
        String show(String key, Map<String, dynamic> m) {
          switch (key) {
            case 'amountCents':
              return '¥${formatYuan((m[key] as num?)?.toInt() ?? 0)}';
            case 'accountId':
              return m['accountName']?.toString() ?? '';
            case 'toAccountId':
              return m['toAccountName']?.toString() ?? '';
            case 'categoryId':
              return m['categoryName']?.toString() ?? '未分类';
            case 'occurredAt':
              return (m[key]?.toString() ?? '').replaceAll('T', ' ');
            case 'tagIds':
              return '${((m[key] as List?) ?? const []).length} 个';
            default:
              final v = m[key]?.toString().trim() ?? '';
              return v.isEmpty ? '（空）' : v;
          }
        }

        final rows = changed.where(labels.containsKey).map((k) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text('${labels[k]}：${show(k, before)}  →  ${show(k, after)}', style: muted),
          );
        }).toList();
        return [
          if (d['summary'] != null) Text(d['summary'].toString(), style: bold),
          if (rows.isEmpty) Text(proposal.summary, style: muted),
          ...rows,
        ];
      case 'DELETE_TRANSACTION':
        final before = Map<String, dynamic>.from(d['before'] as Map? ?? const {});
        final type = before['type']?.toString();
        final typeLabel = type == 'INCOME' ? '收入' : (type == 'TRANSFER' ? '转账' : '支出');
        final when = (before['occurredAt']?.toString() ?? '').replaceAll('T', ' ');
        return [
          Text('$typeLabel ¥${formatYuan((before['amountCents'] as num?)?.toInt() ?? 0)}', style: bold),
          const SizedBox(height: 2),
          Text(
            type == 'TRANSFER'
                ? '${before['accountName'] ?? ''} → ${before['toAccountName'] ?? ''}'
                : '${before['categoryName'] ?? '未分类'} · ${before['accountName'] ?? ''} · $when',
            style: muted,
          ),
          if (before['note'] != null && before['note'].toString().trim().isNotEmpty)
            Text(before['note'].toString(), style: muted),
        ];
      case 'SET_BUDGET':
        final before = proposal.data['before'] == null ? null : Map<String, dynamic>.from(proposal.data['before'] as Map);
        final after = Map<String, dynamic>.from(d['after'] as Map? ?? const {});
        final scope = after['scope']?.toString();
        final label = scope == 'TOTAL' ? '${after['month'] ?? ''} 总预算' : '${after['month'] ?? ''} ${after['categoryName'] ?? ''}预算';
        final old = before == null ? null : '¥${formatYuan((before['amountCents'] as num?)?.toInt() ?? 0)}';
        final next = '¥${formatYuan((after['amountCents'] as num?)?.toInt() ?? 0)}';
        return [
          Text(label, style: bold),
          const SizedBox(height: 2),
          Text(old == null ? '新设置  $next' : '$old  →  $next', style: AppTheme.numberStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _accent(context))),
        ];
      case 'DELETE_BUDGET':
        final before = Map<String, dynamic>.from(d['before'] as Map? ?? const {});
        final scope = before['scope']?.toString();
        final label = scope == 'TOTAL' ? '${before['month'] ?? ''} 总预算' : '${before['month'] ?? ''} ${before['categoryName'] ?? ''}预算';
        return [
          Text(label, style: bold),
          const SizedBox(height: 2),
          Text('将删除 ¥${formatYuan((before['amountCents'] as num?)?.toInt() ?? 0)}', style: muted),
        ];
      case 'CREATE_SAVINGS_PLAN':
        final deadline = d['deadline']?.toString() ?? '';
        final cadence = d['cadence']?.toString() ?? 'NONE';
        final period = (d['periodAmountCents'] as num?)?.toInt();
        final duration = (d['durationPeriods'] as num?)?.toInt();
        String schedule = '';
        if (cadence == 'WEEKLY') {
          final wd = (d['remindWeekday'] as num?)?.toInt() ?? 1;
          schedule = '每${const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][(wd - 1).clamp(0, 6)]}'
              '${period == null ? '' : ' ¥${formatYuan(period)}'}'
              '${duration == null ? '' : ' × $duration 期'}';
        } else if (cadence == 'MONTHLY') {
          final day = (d['remindDay'] as num?)?.toInt() ?? 1;
          schedule = '每月 $day 号${period == null ? '' : ' ¥${formatYuan(period)}'}'
              '${duration == null ? '' : ' × $duration 期'}';
        }
        if (schedule.isNotEmpty && d['remindTime'] != null) schedule += ' · ${d['remindTime']} 提醒';
        return [
          Text(d['name']?.toString() ?? '攒钱计划', style: bold),
          const SizedBox(height: 2),
          Text('目标 ¥${formatYuan((d['targetCents'] as num?)?.toInt() ?? 0)}${deadline.isEmpty ? '' : ' · $deadline 前'}', style: AppTheme.numberStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _accent(context))),
          if (((d['initialSavedCents'] as num?)?.toInt() ?? 0) > 0)
            Text('初始已存 ¥${formatYuan((d['initialSavedCents'] as num?)?.toInt() ?? 0)}', style: muted),
          if (schedule.isNotEmpty) Text('定期攒钱：$schedule', style: muted),
        ];
      case 'CONTRIBUTE_SAVINGS_PLAN':
        final withdraw = d['direction']?.toString() == 'WITHDRAW';
        final before = (d['beforeSavedCents'] as num?)?.toInt() ?? 0;
        final after = (d['afterSavedCents'] as num?)?.toInt() ?? 0;
        return [
          Text('${d['planName'] ?? '攒钱计划'} · ${withdraw ? '取回' : '存入'} ¥${formatYuan((d['amountCents'] as num?)?.toInt() ?? 0)}', style: bold),
          const SizedBox(height: 2),
          Text('已存 ¥${formatYuan(before)}  →  ¥${formatYuan(after)}', style: AppTheme.numberStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _accent(context))),
        ];
      case 'DELETE_SAVINGS_PLAN':
        return [
          Text(d['planName']?.toString() ?? '攒钱计划', style: bold),
          const SizedBox(height: 2),
          Text('将删除该计划（当前已存 ¥${formatYuan((d['savedCents'] as num?)?.toInt() ?? 0)}，历史账本不受影响）', style: muted),
        ];
      case 'CREATE_CATEGORY_RULE':
        final count = (d['previewCount'] as num?)?.toInt() ?? 0;
        final samples = ((d['preview'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        return [
          Text('包含「${d['keyword'] ?? ''}」 → ${d['categoryName'] ?? ''}', style: bold),
          const SizedBox(height: 2),
          Text(
            count > 0
                ? '近 90 天有 $count 笔账单会被改分类；确认规则后可在「自动分类规则」一键回溯（可撤销）。'
                : '近 90 天没有需要改分类的账单；之后的账单会自动匹配。',
            style: muted,
          ),
          if (samples.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final s in samples.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '${(s['date']?.toString() ?? '').length >= 10 ? s['date'].toString().substring(5) : s['date']} · ${(s['merchant']?.toString().trim().isNotEmpty ?? false) ? s['merchant'] : ((s['note']?.toString().trim().isNotEmpty ?? false) ? s['note'] : '未填写商户')} ¥${formatYuan((s['amountCents'] as num?)?.toInt() ?? 0)} · ${s['currentCategoryName'] ?? '未分类'} → ${d['categoryName'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted?.copyWith(fontSize: 11.5),
                ),
              ),
            if (count > 3) Text('还有 ${count - 3} 笔…', style: muted?.copyWith(fontSize: 11.5)),
          ],
        ];
      case 'DELETE_CATEGORY_RULE':
        return [
          Text('删除关键字「${d['keyword'] ?? ''}」的自动分类规则', style: bold),
          if ((d['categoryName']?.toString() ?? '').isNotEmpty) Text('原分类：${d['categoryName']}', style: muted),
        ];
      default:
        return [Text(proposal.summary, style: muted)];
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pending = proposal.status == 'pending';
    final accent = _accent(context);
    final light = theme.brightness == Brightness.light;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: light ? scheme.surface : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.45), width: 1.3),
        boxShadow: [
          if (light)
            BoxShadow(
              color: const Color(0xFF20335F).withValues(alpha: 0.08),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                child: Icon(_icon(), size: 17, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _title(),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900, fontSize: 14.5),
                ),
              ),
              if (pending)
                TagPill(label: '待确认', color: AppColors.gold, dense: true)
              else
                TagPill(
                  label: proposal.status == 'done'
                      ? (proposal.action.contains('RULE') ? '已完成' : '已执行')
                      : '已取消',
                  color: proposal.status == 'done' ? AppColors.success : scheme.onSurfaceVariant,
                  icon: proposal.status == 'done' ? Icons.check_circle_rounded : Icons.close_rounded,
                  dense: true,
                ),
            ],
          ),
          const SizedBox(height: 8),
          ..._detailRows(context, theme),
          if (proposal.error != null) ...[
            const SizedBox(height: 6),
            Text(proposal.error!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.error, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          if (pending)
            Row(
              children: [
                OutlinedButton(
                  onPressed: onCancel,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 16)),
                  child: const Text('取消'),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: onConfirm,
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: Text(proposal.action.startsWith('DELETE_') ? '确认删除' : '确认执行'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ConversationSheet extends StatefulWidget {
  const _ConversationSheet({required this.api});
  final ApiClient api;

  @override
  State<_ConversationSheet> createState() => _ConversationSheetState();
}

class _ConversationSheetState extends State<_ConversationSheet> {
  List<AiConversation>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final data = await widget.api.get('/ai/conversations', query: {'limit': 50});
      final list = ((data as Map)['data'] as List? ?? const []);
      if (!mounted) return;
      setState(() {
        _items = list.whereType<Map>().map((raw) {
          final m = Map<String, dynamic>.from(raw);
          return AiConversation(
            id: m['id'].toString(),
            title: m['title']?.toString() ?? '新对话',
            lastMessageAt: m['lastMessageAt']?.toString(),
            createdAt: m['createdAt']?.toString(),
          );
        }).toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException ? e.message : '加载失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('历史对话', style: theme.textTheme.titleLarge),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => Navigator.pop(context, '__new__'),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('新对话'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Column(
                    children: [
                      Text(_error!, style: TextStyle(color: scheme.error)),
                      TextButton(onPressed: _load, child: const Text('重试')),
                    ],
                  ),
                ),
              )
            else if (_items == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_items!.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(child: Text('还没有历史对话', style: theme.textTheme.bodySmall)),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _items!.length,
                  separatorBuilder: (_, _) => Divider(color: scheme.outlineVariant.withValues(alpha: 0.6)),
                  itemBuilder: (ctx, i) {
                    final c = _items![i];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      leading: IconAvatar(icon: Icons.chat_bubble_outline_rounded, size: 36, color: scheme.primary),
                      title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      subtitle: Text(
                        c.lastMessageAt == null ? '' : formatDateTimeLabel(c.lastMessageAt!),
                        style: theme.textTheme.bodySmall,
                      ),
                      onTap: () => Navigator.pop(ctx, c.id),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
