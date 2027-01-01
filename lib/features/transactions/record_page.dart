import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/category_rules.dart';
import '../../domain/merchant_suggestions.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';
import 'reimbursement_section.dart';

class RecordDraft {
  const RecordDraft({
    required this.type,
    required this.amountCents,
    this.categoryId,
    this.accountId,
    this.toAccountId,
    this.occurredLocal,
    this.note = '',
    this.merchant = '',
    this.source = 'AI_PARSE',
    this.tagIds = const [],
  });

  final String type;
  final int amountCents;
  final String? categoryId;
  final String? accountId;
  final String? toAccountId;
  final DateTime? occurredLocal;
  final String note;
  final String merchant;
  final String source;
  final List<String> tagIds;
}

class RecordPage extends ConsumerStatefulWidget {
  const RecordPage({super.key, this.initialTx, this.draft});
  final TxRecord? initialTx;
  final RecordDraft? draft;

  @override
  ConsumerState<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends ConsumerState<RecordPage> {
  late String _type;
  late String _amountText;
  String? _categoryId;
  String? _accountId;
  String? _toAccountId;
  late DateTime _occurredAt;
  late final TextEditingController _note;
  late final TextEditingController _merchant;
  final Set<String> _tagIds = {};
  bool _showKeypad = true;
  bool _saveMore = false;
  bool _saving = false;
  bool _initializedDefaults = false;
  late final FocusNode _noteFocus;
  late final FocusNode _merchantFocus;
  List<CategoryRule> _rules = const [];
  bool _rulesStarted = false;
  bool _categoryLocked = false;
  String? _autoPickedCategoryId;

  bool get _isEditing => widget.initialTx != null;

  @override
  void initState() {
    super.initState();
    final tx = widget.initialTx;
    final draft = widget.draft;
    if (tx != null) {
      _type = tx.type;
      _amountText = formatYuan(tx.amountCents, symbol: false);
      _categoryId = tx.categoryId;
      _accountId = tx.accountId;
      _toAccountId = tx.toAccountId;
      _occurredAt = localTimeOfOccurred(tx.occurredAt);
      _note = TextEditingController(text: tx.note);
      _merchant = TextEditingController(text: tx.merchant);
      _tagIds.addAll(decodeTagIds(tx.tagIdsJson));
    } else if (draft != null) {
      _type = draft.type;
      _amountText = formatYuan(draft.amountCents, symbol: false);
      _categoryId = draft.categoryId;
      _accountId = draft.accountId;
      _toAccountId = draft.toAccountId;
      _occurredAt = draft.occurredLocal ?? DateTime.now();
      _note = TextEditingController(text: draft.note);
      _merchant = TextEditingController(text: draft.merchant);
      _tagIds.addAll(draft.tagIds);
    } else {
      _type = 'EXPENSE';
      _amountText = '0';
      _occurredAt = DateTime.now();
      _note = TextEditingController();
      _merchant = TextEditingController();
    }
    _noteFocus = FocusNode()..addListener(_onTextFocus);
    _merchantFocus = FocusNode()..addListener(_onTextFocus);
    _categoryLocked = _categoryId != null;
    _merchant.addListener(_applyAutoCategory);
    _merchant.addListener(_onMerchantTyped);
    _note.addListener(_applyAutoCategory);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _showKeypad = true);
    });
  }

  void _onTextFocus() {
    if (!mounted) return;
    setState(() {
      if ((_noteFocus.hasFocus || _merchantFocus.hasFocus) && _showKeypad) {
        _showKeypad = false;
      }
    });
  }

  void _onMerchantTyped() {
    if (mounted && _merchantFocus.hasFocus) setState(() {});
  }

  void _pickMerchantSuggestion(String name) {
    _merchant.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );
    _applyAutoCategory();
    if (mounted) setState(() {});
  }

  void _loadRulesIfNeeded() {
    if (_rulesStarted) return;
    final data = ref.read(ledgerDataProvider).valueOrNull;
    if (data == null || data.categories.isEmpty) return;
    _rulesStarted = true;
    Future.microtask(() async {
      final rules = await CategoryRulesStore.loadOrSeed(data.categories);
      if (!mounted) return;
      _rules = rules;
      _applyAutoCategory();
    });
  }

  void _applyAutoCategory() {
    if (_categoryLocked || _type == 'TRANSFER') return;
    final data = ref.read(ledgerDataProvider).valueOrNull;
    if (data == null) return;
    final rule = CategoryRuleEngine.match(
      rules: _rules,
      categories: data.categories,
      txType: _type,
      merchant: _merchant.text,
      note: _note.text,
    );
    if (rule != null) {
      if (_categoryId != rule.categoryId) {
        setState(() {
          _categoryId = rule.categoryId;
          _autoPickedCategoryId = rule.categoryId;
        });
      }
      return;
    }
    if (_autoPickedCategoryId != null && _categoryId == _autoPickedCategoryId) {
      setState(() {
        _categoryId = null;
        _autoPickedCategoryId = null;
      });
    }
  }

  void _pickCategory(String? id) {
    setState(() {
      _categoryId = id;
      _categoryLocked = id != null;
      _autoPickedCategoryId = null;
    });
  }

  @override
  void dispose() {
    _note.dispose();
    _merchant.dispose();
    _noteFocus.dispose();
    _merchantFocus.dispose();
    super.dispose();
  }

  int? get _amountCents => parseYuanToCents(_amountText);

  void _pressKey(String key) {
    setState(() {
      if (key == '⌫') {
        if (_amountText.length <= 1) {
          _amountText = '0';
        } else {
          _amountText = _amountText.substring(0, _amountText.length - 1);
        }
        return;
      }
      if (key == 'C') {
        _amountText = '0';
        return;
      }
      if (key == '.') {
        if (_amountText.contains('.')) return;
        _amountText = '${_amountText.isEmpty ? '0' : _amountText}.';
        return;
      }
      if (key == '00') {
        if (_amountText == '0') return;
        if (_amountText.contains('.') && _amountText.split('.')[1].length >= 2) return;
        final digitsOnly = _amountText.replaceAll('.', '');
        if (digitsOnly.length >= 8) return;
        _amountText += '00';
        return;
      }
      if (_amountText == '0') {
        _amountText = key;
        return;
      }
      if (_amountText.contains('.')) {
        final dec = _amountText.split('.')[1];
        if (dec.length >= 2) return;
      }
      final digitsOnly = _amountText.replaceAll('.', '');
      if (digitsOnly.length >= 9) return;
      _amountText += key;
    });
  }

  String get _displayAmount {
    final parts = _amountText.split('.');
    final whole = parts[0];
    final grouped = whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
    if (parts.length > 1) return '$grouped.${parts[1]}';
    if (_amountText.endsWith('.')) return '$grouped.';
    return grouped;
  }

  void _switchType(String type) {
    if (_type == type) return;
    setState(() {
      _type = type;
      if (type == 'TRANSFER') {
        _categoryId = null;
        _categoryLocked = true;
        _autoPickedCategoryId = null;
      } else {
        final data = ref.read(ledgerDataProvider).valueOrNull;
        final cat = data?.categoryById(_categoryId);
        if (cat == null || cat.type != type) _categoryId = null;
        _toAccountId = null;
        _categoryLocked = false;
        _autoPickedCategoryId = null;
      }
    });
    if (type != 'TRANSFER') _applyAutoCategory();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      locale: const Locale('zh', 'CN'),
      helpText: '选择日期',
    );
    if (picked == null) return;
    setState(() {
      _occurredAt = DateTime(picked.year, picked.month, picked.day, _occurredAt.hour, _occurredAt.minute);
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
      helpText: '选择时间',
    );
    if (picked == null) return;
    setState(() {
      _occurredAt = DateTime(_occurredAt.year, _occurredAt.month, _occurredAt.day, picked.hour, picked.minute);
    });
  }

  void _setQuickDate(int daysAgo) {
    final now = DateTime.now();
    final target = now.subtract(Duration(days: daysAgo));
    setState(() {
      _occurredAt = DateTime(
        target.year,
        target.month,
        target.day,
        daysAgo == 0 ? now.hour : _occurredAt.hour,
        daysAgo == 0 ? now.minute : _occurredAt.minute,
      );
    });
  }

  Future<void> _pickAccount({required bool isTo}) async {
    final data = ref.read(ledgerDataProvider).valueOrNull;
    if (data == null) return;
    final accounts = data.accounts.where((a) => !a.isArchived).toList();
    if (accounts.isEmpty) {
      showAppSnack(context, '还没有可用账户，请先在「我的 → 账户管理」添加', error: true);
      return;
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Row(
                children: [
                  Text(isTo ? '选择转入账户' : (_type == 'TRANSFER' ? '选择转出账户' : '选择账户'), style: Theme.of(ctx).textTheme.titleLarge),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: accounts.map((a) {
                  final selected = isTo ? _toAccountId == a.id : _accountId == a.id;
                  return ListTile(
                    leading: IconAvatar(icon: accountIconData(a.type), color: hexColor(a.color), size: 40),
                    title: Text(a.name),
                    subtitle: Text(accountTypeLabel(a.type)),
                    trailing: selected ? Icon(Icons.check_circle_rounded, color: Theme.of(ctx).colorScheme.primary) : null,
                    onTap: () => Navigator.pop(ctx, a.id),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      if (isTo) {
        _toAccountId = picked;
      } else {
        _accountId = picked;
      }
    });
  }

  Future<void> _pickTags() async {
    final data = ref.read(ledgerDataProvider).valueOrNull;
    if (data == null) return;
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final local = Set<String>.from(_tagIds);
        return StatefulBuilder(
          builder: (ctx, setSheetState) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('选择标签', style: Theme.of(ctx).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  if (data.tags.isEmpty)
                    Text('还没有标签，可以在「我的 → 分类与标签」里新建', style: Theme.of(ctx).textTheme.bodySmall)
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: data.tags.map((t) {
                        final selected = local.contains(t.id);
                        return FilterChip(
                          label: Text(t.name),
                          selected: selected,
                          onSelected: (v) => setSheetState(() {
                            if (v) {
                              local.add(t.id);
                            } else {
                              local.remove(t.id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(onPressed: () => Navigator.pop(ctx, local), child: const Text('完成')),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (result != null) {
      setState(() {
        _tagIds
          ..clear()
          ..addAll(result);
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final cents = _amountCents;
    if (cents == null) {
      showAppSnack(context, '请输入大于 0 的金额（最多 2 位小数）', error: true);
      return;
    }
    final data = ref.read(ledgerDataProvider).valueOrNull;
    if (data == null) return;
    final accounts = data.accounts.where((a) => !a.isArchived).toList();
    if (accounts.isEmpty) {
      showAppSnack(context, '还没有可用账户，请先添加账户', error: true);
      return;
    }
    final accountId = _accountId ?? accounts.first.id;
    String? toAccountId;
    if (_type == 'TRANSFER') {
      toAccountId = _toAccountId ?? (accounts.length > 1 ? accounts[1].id : null);
      if (toAccountId == null) {
        showAppSnack(context, '转账需要至少两个账户，请先添加另一个账户', error: true);
        return;
      }
      if (toAccountId == accountId) {
        showAppSnack(context, '转出和转入账户不能相同', error: true);
        return;
      }
    } else if (_categoryId == null) {
      showAppSnack(context, '请选择一个分类', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final repo = ref.read(repositoryProvider);
      await repo.saveTransaction(
        id: widget.initialTx?.id,
        type: _type,
        amountCents: cents,
        accountId: accountId,
        toAccountId: toAccountId,
        categoryId: _type == 'TRANSFER' ? null : _categoryId,
        tagIds: _tagIds.toList(),
        occurredLocal: _occurredAt,
        note: _note.text.trim(),
        merchant: _merchant.text.trim(),
        source: widget.initialTx?.source ?? widget.draft?.source ?? 'MANUAL',
        createdAt: widget.initialTx?.createdAt,
      );
      if (!mounted) return;
      if (_saveMore && !_isEditing) {
        setState(() {
          _saving = false;
          _amountText = '0';
          _categoryId = null;
          _categoryLocked = false;
          _autoPickedCategoryId = null;
          _note.clear();
          _merchant.clear();
          _tagIds.clear();
          _showKeypad = true;
        });
        _applyAutoCategory();
        showAppSnack(context, '已保存，继续记下一笔');
      } else {
        Navigator.of(context).pop('saved');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnack(context, '保存失败：$e', error: true);
    }
  }

  Future<void> _delete() async {
    final tx = widget.initialTx;
    if (tx == null) return;
    if (await ref.read(repositoryProvider).hasActiveReimbursements(tx.id)) {
      if (!mounted) return;
      showAppSnack(context, '这笔账单有报销记录，请先在报销区块里删除报销到账', error: true);
      return;
    }
    if (!mounted) return;
    final ok = await confirmDialog(
      context,
      title: '删除这笔记录？',
      message: '删除后会同步到你的服务器；本机支持在提示条中撤销。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok) return;
    try {
      await ref.read(repositoryProvider).softDeleteTransaction(tx.id);
    } on StateError catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop('deleted');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(ledgerDataProvider);
    final data = async.valueOrNull;
    if (data != null) _loadRulesIfNeeded();
    final merchantSuggestions = data == null
        ? const <String>[]
        : suggestMerchants(transactions: data.transactions, query: _merchant.text);
    final accounts = data?.accounts.where((a) => !a.isArchived).toList() ?? const <AccountRecord>[];
    final categories = data?.categoriesOf(_type, topOnly: true) ?? const <CategoryRecord>[];
    final selectedCategory = data?.categoryById(_categoryId);
    final topSelectedId = selectedCategory == null ? null : (selectedCategory.parentId ?? selectedCategory.id);
    final children = topSelectedId == null
        ? const <CategoryRecord>[]
        : (data?.categories.where((c) => c.parentId == topSelectedId) ?? const <CategoryRecord>[]).toList();

    if (!_initializedDefaults && data != null && accounts.isNotEmpty) {
      _initializedDefaults = true;
      _accountId ??= accounts.first.id;
      if (_type == 'TRANSFER') {
        _toAccountId ??= accounts.length > 1 ? accounts[1].id : null;
      }
    }
    final effectiveAccountId = _accountId ?? (accounts.isNotEmpty ? accounts.first.id : null);
    final account = data?.accountById(effectiveAccountId);
    final toAccount = data?.accountById(_toAccountId);
    final liveTx = widget.initialTx == null
        ? null
        : (data?.transactions.where((t) => t.id == widget.initialTx!.id).firstOrNull ?? widget.initialTx);

    final typeColor = _type == 'EXPENSE'
        ? scheme.onSurface
        : _type == 'INCOME'
            ? AppColors.green
            : AppColors.gold;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑账单' : '记一笔'),
        actions: [
          if (_isEditing)
            IconButton(
              tooltip: '删除',
              onPressed: _delete,
              icon: Icon(Icons.delete_outline_rounded, color: scheme.error),
            ),
        ],
      ),
      body: Column(
        children: [
          // 类型切换 + 金额
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: theme.brightness == Brightness.light ? AppColors.blueSoft.withValues(alpha: 0.7) : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      _TypeTab(label: '支出', selected: _type == 'EXPENSE', onTap: () => _switchType('EXPENSE')),
                      _TypeTab(label: '收入', selected: _type == 'INCOME', onTap: () => _switchType('INCOME')),
                      _TypeTab(label: '转账', selected: _type == 'TRANSFER', onTap: () => _switchType('TRANSFER')),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => setState(() => _showKeypad = true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: typeColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '¥',
                            style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w700, color: typeColor),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _displayAmount,
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.numberStyle(
                              fontSize: 46,
                              fontWeight: FontWeight.w700,
                              color: _amountText == '0' ? scheme.onSurface.withValues(alpha: 0.28) : typeColor,
                              letterSpacing: -1,
                              height: 1.05,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (_showKeypad)
                          Container(
                            width: 2.5,
                            height: 34,
                            color: scheme.primary.withValues(alpha: 0.75),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 表单区域
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              children: [
                if (_type != 'TRANSFER')
                  SoftCard(
                    padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('分类', style: theme.textTheme.titleMedium),
                            const Spacer(),
                            if (_categoryId != null && _autoPickedCategoryId == _categoryId)
                              const TagPill(label: '自动匹配', color: AppColors.blue, icon: Icons.auto_fix_high_rounded, dense: true),
                            if (_categoryId == null)
                              Text('请选择', style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: categories.length,
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 6,
                            childAspectRatio: 0.92,
                          ),
                          itemBuilder: (ctx, i) {
                            final c = categories[i];
                            final selected = topSelectedId == c.id;
                            final color = hexColor(c.color);
                            return InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _pickCategory(c.id),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(milliseconds: 160),
                                        width: 50,
                                        height: 50,
                                        decoration: BoxDecoration(
                                          color: selected ? color : color.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(18),
                                          boxShadow: selected
                                              ? [
                                                  BoxShadow(
                                                    color: color.withValues(alpha: 0.32),
                                                    blurRadius: 10,
                                                    offset: const Offset(0, 4),
                                                  ),
                                                ]
                                              : null,
                                        ),
                                        child: Icon(
                                          categoryIconData(c.icon, c.name),
                                          color: selected ? Colors.white : color,
                                          size: 24,
                                        ),
                                      ),
                                      if (selected)
                                        Positioned(
                                          right: -5,
                                          top: -5,
                                          child: Container(
                                            width: 18,
                                            height: 18,
                                            decoration: BoxDecoration(
                                              color: scheme.primary,
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 2),
                                            ),
                                            child: const Icon(Icons.check_rounded, size: 11, color: Colors.white),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                                      color: selected ? scheme.primary : scheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        if (children.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Divider(color: scheme.outlineVariant.withValues(alpha: 0.6)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: children.map((child) {
                              final selected = _categoryId == child.id;
                              return ChoiceChip(
                                label: Text(child.name),
                                selected: selected,
                                onSelected: (_) => _pickCategory(selected ? topSelectedId : child.id),
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (_type != 'TRANSFER') const SizedBox(height: 12),
                SoftCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: account != null
                            ? IconAvatar(icon: accountIconData(account.type), color: hexColor(account.color), size: 40)
                            : const IconAvatar(icon: Icons.wallet_rounded, size: 40),
                        title: Text(_type == 'TRANSFER' ? '转出账户' : '账户'),
                        subtitle: Text(account?.name ?? '请选择账户'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _pickAccount(isTo: false),
                      ),
                      if (_type == 'TRANSFER') ...[
                        Divider(color: scheme.outlineVariant.withValues(alpha: 0.6)),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: toAccount != null
                              ? IconAvatar(icon: accountIconData(toAccount.type), color: hexColor(toAccount.color), size: 40)
                              : const IconAvatar(icon: Icons.move_down_rounded, size: 40, color: AppColors.gold),
                          title: const Text('转入账户'),
                          subtitle: Text(toAccount?.name ?? '请选择转入账户'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _pickAccount(isTo: true),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Icon(Icons.event_rounded, size: 18, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 8),
                          Text('时间', style: theme.textTheme.titleMedium),
                          const SizedBox(width: 4),
                          Expanded(
                            child: TextButton(
                              onPressed: () => _pickDate(),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                minimumSize: const Size(0, 32),
                                alignment: Alignment.centerRight,
                              ),
                              child: Text(
                                '${_occurredAt.year}/${_occurredAt.month}/${_occurredAt.day} ${weekdays[_occurredAt.weekday - 1]}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _pickTime(),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              minimumSize: const Size(0, 32),
                            ),
                            child: Text(
                              '${_occurredAt.hour.toString().padLeft(2, '0')}:${_occurredAt.minute.toString().padLeft(2, '0')}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const SizedBox(width: 26),
                          ActionChip(
                            label: const Text('今天'),
                            onPressed: () => _setQuickDate(0),
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(width: 8),
                          ActionChip(
                            label: const Text('昨天'),
                            onPressed: () => _setQuickDate(1),
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(width: 8),
                          ActionChip(
                            label: const Text('前天'),
                            onPressed: () => _setQuickDate(2),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    children: [
                      TextField(
                        controller: _merchant,
                        focusNode: _merchantFocus,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          hintText: '商家 / 地点',
                          prefixIcon: Icon(Icons.storefront_outlined, size: 20),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 8),
                        ),
                      ),
                      if (_merchantFocus.hasFocus && merchantSuggestions.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: merchantSuggestions.map((name) {
                              return ActionChip(
                                label: Text(name, style: const TextStyle(fontSize: 12)),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                onPressed: () => _pickMerchantSuggestion(name),
                              );
                            }).toList(),
                          ),
                        ),
                      Divider(color: scheme.outlineVariant.withValues(alpha: 0.6)),
                      TextField(
                        controller: _note,
                        focusNode: _noteFocus,
                        textInputAction: TextInputAction.done,
                        maxLines: 2,
                        minLines: 1,
                        decoration: const InputDecoration(
                          hintText: '备注',
                          prefixIcon: Icon(Icons.edit_note_rounded, size: 20),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 8),
                        ),
                      ),
                      Divider(color: scheme.outlineVariant.withValues(alpha: 0.6)),
                      Row(
                        children: [
                          Icon(Icons.sell_outlined, size: 19, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                if (_tagIds.isEmpty)
                                  Text('添加标签', style: theme.textTheme.bodySmall),
                                ..._tagIds.map((id) {
                                  final tag = data?.tagById(id);
                                  return TagPill(label: tag?.name ?? '标签', dense: true);
                                }),
                              ],
                            ),
                          ),
                          TextButton(onPressed: _pickTags, child: const Text('选择')),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_isEditing && liveTx != null && liveTx.type == 'EXPENSE' && data != null) ...[
                  const SizedBox(height: 12),
                  ReimbursementSection(tx: liveTx, entries: data.reimbursementEntries),
                ],
              ],
            ),
          ),
          // 键盘 / 保存
          if (_showKeypad)
            Container(
              decoration: BoxDecoration(
                color: theme.brightness == Brightness.light ? const Color(0xFFE8EEFF) : scheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _Keypad(
                        onKey: _pressKey,
                        onDone: () => setState(() => _showKeypad = false),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                height: 26,
                                child: Switch(
                                  value: _saveMore,
                                  onChanged: _isEditing ? null : (v) => setState(() => _saveMore = v),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text('保存并再记', style: theme.textTheme.bodySmall),
                            ],
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: _saving ? null : _save,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 46),
                                backgroundColor: scheme.primary,
                              ),
                              child: _saving
                                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                  : Text(_isEditing ? '保存修改' : '保存'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF20335F).withValues(alpha: 0.08),
                    blurRadius: 18,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      if (!_isEditing)
                        Row(
                          children: [
                            SizedBox(
                              height: 26,
                              child: Switch(
                                value: _saveMore,
                                onChanged: (v) => setState(() => _saveMore = v),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text('再记', style: theme.textTheme.bodySmall),
                          ],
                        ),
                      const Spacer(),
                      SizedBox(
                        width: 160,
                        child: FilledButton(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                          child: Text(_isEditing ? '保存修改' : '保存'),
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
}

class _TypeTab extends StatelessWidget {
  const _TypeTab({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? scheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.28),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
              color: selected ? Colors.white : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({required this.onKey, required this.onDone});
  final ValueChanged<String> onKey;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final light = Theme.of(context).brightness == Brightness.light;
    Widget key(String label, {VoidCallback? onTap, IconData? icon, Color? fg, double fontSize = 22, Color? bg}) {
      final box = bg ?? (light ? Colors.white : scheme.surfaceContainerHighest.withValues(alpha: 0.65));
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Material(
            color: box,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap ?? () => onKey(label),
              child: SizedBox(
                height: 50,
                child: Center(
                  child: icon != null
                      ? Icon(icon, size: 23, color: fg ?? scheme.onSurface)
                      : Text(
                          label,
                          style: AppTheme.numberStyle(fontSize: fontSize, fontWeight: FontWeight.w600, color: fg ?? scheme.onSurface),
                        ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final accent = light ? AppColors.blueSoft : scheme.primaryContainer;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          key('1'),
          key('2'),
          key('3'),
          key('⌫', icon: Icons.backspace_outlined, fg: AppColors.tangerine, bg: light ? AppColors.orangeSoft : null),
        ]),
        Row(children: [key('4'), key('5'), key('6'), key('C', fg: scheme.onSurfaceVariant, bg: accent)]),
        Row(children: [key('7'), key('8'), key('9'), key('', onTap: onDone, icon: Icons.keyboard_arrow_down_rounded, bg: accent)]),
        Row(children: [
          key('.', fg: scheme.onSurface),
          key('0'),
          key('00'),
          key('完成', onTap: onDone, fg: scheme.primary, fontSize: 15, bg: light ? AppColors.blueSoft : scheme.primaryContainer),
        ]),
      ],
    );
  }
}
