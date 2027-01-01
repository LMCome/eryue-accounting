import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/formatters.dart';
import '../../core/native_bridge.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../providers.dart';
import '../transactions/record_page.dart';

class AiParsePage extends ConsumerStatefulWidget {
  const AiParsePage({super.key});

  @override
  ConsumerState<AiParsePage> createState() => _AiParsePageState();
}

class _AiParsePageState extends ConsumerState<AiParsePage> {
  final _text = TextEditingController();
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _proposals = [];
  String? _clarification;
  String? _model;
  int? _tokens;
  final Set<int> _saved = {};
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    NativeBridge.init();
    NativeBridge.onVoiceResult = _onVoiceResult;
  }

  void _onVoiceResult(String? text, String? error) {
    if (!mounted) return;
    setState(() => _listening = false);
    if (error != null && error.isNotEmpty) {
      showAppSnack(context, error, error: true);
      return;
    }
    final value = text?.trim() ?? '';
    if (value.isEmpty) {
      showAppSnack(context, '没有听清，再说一次试试', error: true);
      return;
    }
    _text.text = value;
    _text.selection = TextSelection.collapsed(offset: value.length);
    showAppSnack(context, '已识别，点「解析这句话」');
  }

  Future<void> _startVoice() async {
    if (_listening) return;
    setState(() => _listening = true);
    await NativeBridge.startVoiceInput();
  }

  static const examples = [
    '午饭吃了25元',
    '打车去学校花了32.5',
    '昨天发工资5000',
    '从支付宝转500到储蓄卡',
    '超市买了牛奶和面包，一共68.8',
  ];

  @override
  void dispose() {
    if (NativeBridge.onVoiceResult == _onVoiceResult) {
      NativeBridge.onVoiceResult = null;
    }
    _text.dispose();
    super.dispose();
  }

  Future<void> _parse() async {
    final text = _text.text.trim();
    if (text.isEmpty) {
      showAppSnack(context, '先说说你花了什么钱，例如「午饭吃了25」', error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _proposals = [];
      _clarification = null;
      _saved.clear();
    });
    try {
      final raw = await ref.read(apiClientProvider).post('/ai/parse-transaction', data: {
        'text': text,
        'now': isoWithLocalOffset(DateTime.now()),
        'timezone': 'Asia/Shanghai',
      });
      final map = Map<String, dynamic>.from(raw as Map);
      final props = (map['proposals'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _proposals = props;
        _clarification = map['clarification']?.toString();
        _model = map['model']?.toString();
        final usage = map['usage'];
        _tokens = usage is Map ? (usage['totalTokens'] as num?)?.toInt() : null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '解析失败，请检查网络后重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _isComplete(Map<String, dynamic> p) {
    final type = p['type']?.toString() ?? 'EXPENSE';
    final missing = (p['missingFields'] as List? ?? const []).map((e) => e.toString()).toList();
    final hasAmount = ((p['amountCents'] as num?)?.toInt() ?? 0) > 0;
    if (!hasAmount) return false;
    if (missing.contains('accountId')) return false;
    if (type == 'TRANSFER') {
      if (missing.contains('toAccountId') || p['toAccountId'] == null) return false;
    } else {
      if (missing.contains('categoryId') || p['categoryId'] == null) return false;
    }
    return true;
  }

  Future<void> _confirm(Map<String, dynamic> p, int index) async {
    if (!_isComplete(p)) {
      showAppSnack(context, '这条建议还有缺失字段，请先点「补全/编辑」确认', error: true);
      _editProposal(p, index);
      return;
    }
    final type = p['type'].toString();
    final occurredRaw = p['occurredAt']?.toString() ?? isoWithLocalOffset(DateTime.now());
    final occurredLocal = (DateTime.tryParse(occurredRaw) ?? DateTime.now()).toLocal();
    final tagIds = (p['tagIds'] as List? ?? const []).map((e) => e.toString()).toList();
    try {
      await ref.read(repositoryProvider).saveTransaction(
            type: type,
            amountCents: (p['amountCents'] as num).toInt(),
            accountId: p['accountId'].toString(),
            toAccountId: type == 'TRANSFER' ? p['toAccountId']?.toString() : null,
            categoryId: type == 'TRANSFER' ? null : p['categoryId']?.toString(),
            tagIds: tagIds,
            occurredLocal: occurredLocal,
            note: p['note']?.toString() ?? '',
            merchant: p['merchant']?.toString() ?? '',
            source: 'AI_PARSE',
          );
      if (!mounted) return;
      setState(() => _saved.add(index));
      showAppSnack(context, '已入账，可继续确认其他建议');
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, '入账失败：$e', error: true);
    }
  }

  Future<void> _editProposal(Map<String, dynamic> p, int index) async {
    final type = p['type']?.toString() ?? 'EXPENSE';
    final occurred = (DateTime.tryParse(p['occurredAt']?.toString() ?? '') ?? DateTime.now()).toLocal();
    final draft = RecordDraft(
      type: type,
      amountCents: (p['amountCents'] as num?)?.toInt() ?? 0,
      categoryId: p['categoryId']?.toString(),
      accountId: p['accountId']?.toString(),
      toAccountId: p['toAccountId']?.toString(),
      occurredLocal: occurred,
      note: p['note']?.toString() ?? '',
      merchant: p['merchant']?.toString() ?? '',
      source: 'AI_PARSE',
      tagIds: (p['tagIds'] as List? ?? const []).map((e) => e.toString()).toList(),
    );
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => RecordPage(draft: draft)),
    );
    if (!mounted) return;
    if (result == 'saved') {
      setState(() => _saved.add(index));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final data = ref.watch(ledgerDataProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('AI 记一笔')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 36),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: theme.brightness == Brightness.light
                    ? [AppColors.lemon, const Color(0xFFFFE9A8)]
                    : [const Color(0xFF42381F), const Color(0xFF2C2618)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '一句话记账',
                        style: AppTheme.cjkTitleStyle(
                          fontSize: 23,
                          color: theme.brightness == Brightness.light ? AppColors.ink : Colors.white,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const MascotImage(size: 74),
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: _listening ? null : _startVoice,
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.brightness == Brightness.light ? Colors.white : const Color(0xFF232631),
                      foregroundColor: theme.brightness == Brightness.light ? AppColors.ink : Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: Icon(_listening ? Icons.graphic_eq_rounded : Icons.mic_rounded, size: 18),
                    label: Text(_listening ? '正在听…' : '语音说一句'),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _text,
                  maxLength: 500,
                  maxLines: 3,
                  minLines: 2,
                  decoration: InputDecoration(
                    hintText: '午饭25，咖啡18',
                    counterText: '',
                    filled: true,
                    fillColor: theme.brightness == Brightness.light ? Colors.white : const Color(0xFF232631),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide(color: scheme.primary, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: examples.map((e) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(e, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          backgroundColor: Colors.white.withValues(alpha: theme.brightness == Brightness.light ? 0.82 : 0.12),
                          side: BorderSide.none,
                          onPressed: _loading
                              ? null
                              : () {
                                  _text.text = e;
                                  _text.selection = TextSelection.collapsed(offset: e.length);
                                },
                          visualDensity: VisualDensity.compact,
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _loading ? null : _parse,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: AppColors.ink,
                      foregroundColor: Colors.white,
                    ),
                    icon: _loading
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.auto_awesome_rounded, size: 19, color: AppColors.lemon),
                    label: Text(_loading ? '解析中…' : '解析这句话'),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            SoftCard(
              color: scheme.errorContainer.withValues(alpha: 0.35),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, color: scheme.error),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!, style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600))),
                  TextButton(onPressed: _loading ? null : _parse, child: const Text('重试')),
                ],
              ),
            ),
          ],
          if (_loading) ...[
            const SizedBox(height: 28),
            const Center(
              child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5)),
            ),
          ],
          if (!_loading && _proposals.isNotEmpty) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Text('解析结果', style: theme.textTheme.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(width: 8),
                if (_model != null) TagPill(label: _model!, color: scheme.onSurfaceVariant, dense: true),
                const Spacer(),
                Text('${_proposals.length} 条待确认', style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 10),
            ..._proposals.asMap().entries.map((entry) {
              final i = entry.key;
              final p = entry.value;
              final done = _saved.contains(i);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ProposalCard(
                  proposal: p,
                  data: data,
                  saved: done,
                  onConfirm: done ? null : () => _confirm(p, i),
                  onEdit: done ? null : () => _editProposal(p, i),
                ),
              );
            }),
            if (_tokens != null)
              Center(
                child: Text('$_tokens tokens', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
              ),
          ],
          if (!_loading && _proposals.isEmpty && _clarification != null) ...[
            const SizedBox(height: 16),
            SoftCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const IconAvatar(icon: Icons.help_outline_rounded, color: AppColors.gold, size: 44),
                  const SizedBox(height: 10),
                  Text('再补充一点信息', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(_clarification!, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    children: [
                      OutlinedButton(
                        onPressed: () => _text.clear(),
                        child: const Text('重新说一句'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const RecordPage()),
                        ),
                        child: const Text('手动记一笔'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ProposalCard extends StatelessWidget {
  const _ProposalCard({
    required this.proposal,
    required this.data,
    required this.saved,
    required this.onConfirm,
    required this.onEdit,
  });

  final Map<String, dynamic> proposal;
  final LedgerData? data;
  final bool saved;
  final VoidCallback? onConfirm;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final type = proposal['type']?.toString() ?? 'EXPENSE';
    final typeLabel = type == 'EXPENSE' ? '支出' : type == 'INCOME' ? '收入' : '转账';
    final typeColor = type == 'EXPENSE' ? scheme.primary : type == 'INCOME' ? AppColors.success : AppColors.gold;
    final amountCents = (proposal['amountCents'] as num?)?.toInt() ?? 0;
    final confidence = (proposal['confidence'] as num?)?.toDouble() ?? 0;
    final missing = (proposal['missingFields'] as List? ?? const []).map((e) => e.toString()).toList();
    final catName = proposal['categoryName']?.toString();
    final accountName = proposal['accountName']?.toString();
    final toAccountName = proposal['toAccountName']?.toString();
    final occurredRaw = proposal['occurredAt']?.toString() ?? '';
    final occurred = DateTime.tryParse(occurredRaw)?.toLocal();
    final occurredText = occurred == null
        ? occurredRaw
        : '${occurred.month}月${occurred.day}日 ${occurred.hour.toString().padLeft(2, '0')}:${occurred.minute.toString().padLeft(2, '0')}';
    final note = proposal['note']?.toString() ?? '';
    final merchant = proposal['merchant']?.toString() ?? '';
    final reason = proposal['reason']?.toString() ?? '';
    final tagIds = (proposal['tagIds'] as List? ?? const []).map((e) => e.toString()).toList();
    final tagNames = tagIds.map((id) => data?.tagById(id)?.name ?? '标签').toList();
    final missingLabels = missing.map((m) {
      switch (m) {
        case 'categoryId':
          return '分类';
        case 'accountId':
          return '账户';
        case 'toAccountId':
          return '转入账户';
        case 'occurredAt':
          return '时间';
        default:
          return m;
      }
    }).toList();

    return Opacity(
      opacity: saved ? 0.62 : 1,
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        border: saved ? Border.all(color: AppColors.success.withValues(alpha: 0.5)) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TagPill(label: typeLabel, color: typeColor, dense: true),
                const SizedBox(width: 6),
                if (confidence > 0)
                  TagPill(label: '置信度 ${(confidence * 100).round()}%', color: confidence >= 0.8 ? AppColors.success : AppColors.gold, dense: true),
                const Spacer(),
                if (saved)
                  const TagPill(label: '已入账', color: AppColors.success, icon: Icons.check_rounded, dense: true),
                AmountText(
                  amountCents,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                  color: type == 'INCOME' ? AppColors.success : scheme.onSurface,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _InfoRow(icon: Icons.category_outlined, label: '分类', value: type == 'TRANSFER' ? '内部转账' : (catName ?? '未识别'), missing: missing.contains('categoryId')),
            _InfoRow(
              icon: Icons.account_balance_wallet_outlined,
              label: '账户',
              value: type == 'TRANSFER'
                  ? '${accountName ?? '未识别'} → ${toAccountName ?? '未识别'}'
                  : (accountName ?? '未识别'),
              missing: missing.contains('accountId') || missing.contains('toAccountId'),
            ),
            _InfoRow(icon: Icons.event_outlined, label: '时间', value: occurredText, missing: missing.contains('occurredAt')),
            if (merchant.isNotEmpty || note.isNotEmpty)
              _InfoRow(icon: Icons.edit_note_rounded, label: '备注', value: [merchant, note].where((e) => e.isNotEmpty).join(' · ')),
            if (tagNames.isNotEmpty)
              _InfoRow(icon: Icons.sell_outlined, label: '标签', value: tagNames.join('、')),
            if (reason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('解析说明：$reason', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
              ),
            if (missingLabels.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    TagPill(label: '待补全', color: scheme.error, dense: true),
                    ...missingLabels.map((m) => TagPill(label: m, color: scheme.error, dense: true)),
                  ],
                ),
              ),
            if (!saved) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onEdit,
                      child: Text(missingLabels.isEmpty ? '编辑' : '补全 / 编辑'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: onConfirm,
                      child: Text(missingLabels.isEmpty ? '确认入账' : '补全后入账'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value, this.missing = false});
  final IconData icon;
  final String label;
  final String value;
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: missing ? scheme.error : scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          SizedBox(
            width: 42,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: missing ? scheme.error : scheme.onSurface,
              ),
            ),
          ),
          if (missing) Icon(Icons.error_outline_rounded, size: 15, color: scheme.error),
        ],
      ),
    );
  }
}
