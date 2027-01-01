import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';

class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> with SingleTickerProviderStateMixin {
  late final TabController _tab;
  String _tagColor = '#3568FF';
  String _catColor = '#3568FF';
  String _catIcon = 'restaurant';
  static const palette = ['#3568FF', '#FF8A3D', '#F0A21C', '#1FA463', '#9B72CF', '#4B9A8F', '#F15B5B', '#6F7C8A'];
  static const icons = [
    'restaurant',
    'local_cafe',
    'local_grocery_store',
    'directions_bus',
    'shopping_bag',
    'sports_esports',
    'home',
    'bolt',
    'phone_android',
    'medical_services',
    'school',
    'card_giftcard',
    'more_horiz',
    'account_balance_wallet',
    'work',
    'handyman',
    'trending_up',
    'payments',
  ];

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
    _tab.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  Future<void> _editCategory({CategoryRecord? existing, String? type, String? parentId}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final catType = existing?.type ?? type ?? (_tab.index == 1 ? 'INCOME' : 'EXPENSE');
    String? selectedParent = existing?.parentId ?? parentId;
    _catColor = existing?.color ?? palette[0];
    _catIcon = existing?.icon ?? 'restaurant';
    final formKey = GlobalKey<FormState>();
    final categories = ref.read(ledgerDataProvider).valueOrNull?.categories ?? const <CategoryRecord>[];
    final parentOptions = categories
        .where((c) => c.type == catType && c.parentId == null && c.id != existing?.id)
        .toList();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(existing == null ? '添加${catType == 'EXPENSE' ? '支出' : '收入'}分类' : '编辑分类', style: Theme.of(ctx).textTheme.titleLarge),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: nameCtrl,
                      autofocus: existing == null,
                      maxLength: 12,
                      decoration: const InputDecoration(labelText: '分类名称', hintText: '零食、奶茶', counterText: ''),
                      validator: (v) => (v == null || v.trim().isEmpty) ? '请填写分类名称' : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      initialValue: selectedParent,
                      decoration: const InputDecoration(labelText: '父分类（可选）'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('作为一级分类')),
                        ...parentOptions.map((c) => DropdownMenuItem<String?>(value: c.id, child: Text('归到「${c.name}」下'))),
                      ],
                      onChanged: (v) => setSheet(() => selectedParent = v),
                    ),
                    const SizedBox(height: 14),
                    Text('图标', style: Theme.of(ctx).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: icons.map((key) {
                        final selected = _catIcon == key;
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setSheet(() => _catIcon = key),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: selected ? hexColor(_catColor).withValues(alpha: 0.2) : Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(12),
                              border: selected ? Border.all(color: hexColor(_catColor), width: 1.5) : null,
                            ),
                            child: Icon(categoryIconData(key), size: 20, color: selected ? hexColor(_catColor) : Theme.of(ctx).colorScheme.onSurfaceVariant),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Text('颜色', style: Theme.of(ctx).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: palette.map((c) {
                        final selected = _catColor == c;
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => setSheet(() => _catColor = c),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: hexColor(c),
                              shape: BoxShape.circle,
                              border: selected ? Border.all(color: Theme.of(ctx).colorScheme.onSurface, width: 2.5) : null,
                            ),
                            child: selected ? const Icon(Icons.check_rounded, color: Colors.white, size: 17) : null,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          if (!formKey.currentState!.validate()) return;
                          await ref.read(repositoryProvider).saveCategory(
                                id: existing?.id,
                                name: nameCtrl.text.trim(),
                                type: catType,
                                parentId: selectedParent,
                                icon: _catIcon,
                                color: _catColor,
                                sortOrder: existing?.sortOrder,
                                isSystem: existing?.isSystem ?? false,
                                createdAt: existing?.createdAt,
                              );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        },
                        child: const Text('保存分类'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    if (saved == true && mounted) showAppSnack(context, '分类已保存');
  }

  Future<void> _deleteCategory(CategoryRecord c, List<TxRecord> txs, List<BudgetRecord> budgets) async {
    final children = ref.read(ledgerDataProvider).valueOrNull?.categories.where((x) => x.parentId == c.id && x.deletedAt == null).toList() ?? const <CategoryRecord>[];
    if (children.isNotEmpty) {
      showAppSnack(context, '「${c.name}」下还有 ${children.length} 个子分类，请先处理子分类', error: true);
      return;
    }
    final ids = {c.id};
    final txCount = txs.where((t) => t.deletedAt == null && ids.contains(t.categoryId)).length;
    if (txCount > 0) {
      showAppSnack(context, '有 $txCount 笔交易使用「${c.name}」，不能删除', error: true);
      return;
    }
    final budgetCount = budgets.where((b) => b.deletedAt == null && b.categoryId == c.id).length;
    if (budgetCount > 0) {
      showAppSnack(context, '有 $budgetCount 个预算使用「${c.name}」，请先删除对应预算', error: true);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: '删除分类「${c.name}」？',
      message: '删除后会同步到服务器。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(repositoryProvider).deleteCategory(c.id);
    if (mounted) showAppSnack(context, '分类已删除');
  }

  Future<void> _editTag({TagRecord? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    _tagColor = existing?.color ?? palette[0];
    final formKey = GlobalKey<FormState>();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(existing == null ? '新建标签' : '编辑标签', style: Theme.of(ctx).textTheme.titleLarge),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: nameCtrl,
                      autofocus: true,
                      maxLength: 12,
                      decoration: const InputDecoration(labelText: '标签名称', hintText: '旅行、报销', counterText: ''),
                      validator: (v) => (v == null || v.trim().isEmpty) ? '请填写标签名称' : null,
                    ),
                    const SizedBox(height: 10),
                    Text('颜色', style: Theme.of(ctx).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: palette.map((c) {
                        final selected = _tagColor == c;
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => setSheet(() => _tagColor = c),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: hexColor(c),
                              shape: BoxShape.circle,
                              border: selected ? Border.all(color: Theme.of(ctx).colorScheme.onSurface, width: 2.5) : null,
                            ),
                            child: selected ? const Icon(Icons.check_rounded, color: Colors.white, size: 17) : null,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          if (!formKey.currentState!.validate()) return;
                          await ref.read(repositoryProvider).saveTag(
                                id: existing?.id,
                                name: nameCtrl.text.trim(),
                                color: _tagColor,
                                createdAt: existing?.createdAt,
                              );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        },
                        child: const Text('保存标签'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    if (saved == true && mounted) showAppSnack(context, '标签已保存');
  }

  Future<void> _deleteTag(TagRecord tag, List<TxRecord> txs) async {
    final count = txs.where((t) => t.deletedAt == null && decodeTagIds(t.tagIdsJson).contains(tag.id)).length;
    if (count > 0) {
      showAppSnack(context, '有 $count 笔交易使用了标签「${tag.name}」，不能删除', error: true);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: '删除标签「${tag.name}」？',
      message: '删除后会同步到服务器。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(repositoryProvider).deleteTag(tag.id);
    if (mounted) showAppSnack(context, '标签已删除');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('分类与标签'),
        actions: [
          IconButton(
            tooltip: '添加',
            onPressed: () {
              if (_tab.index == 0) {
                _editCategory(type: 'EXPENSE');
              } else if (_tab.index == 1) {
                _editCategory(type: 'INCOME');
              } else {
                _editTag();
              }
            },
            icon: const Icon(Icons.add_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tab,
          labelColor: Colors.white,
          unselectedLabelColor: scheme.onSurfaceVariant,
          labelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          indicator: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(999)),
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorPadding: const EdgeInsets.symmetric(vertical: 6),
          dividerColor: Colors.transparent,
          splashBorderRadius: BorderRadius.circular(999),
          tabs: const [Tab(text: '支出分类'), Tab(text: '收入分类'), Tab(text: '标签')],
        ),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          if (_tab.index == 2) {
            return _buildTags(theme, scheme, data);
          }
          final type = _tab.index == 0 ? 'EXPENSE' : 'INCOME';
          final tops = data.categories.where((c) => c.type == type && c.parentId == null).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 36),
            children: [
              if (tops.isEmpty)
                AppEmptyState(
                  icon: Icons.category_outlined,
                  title: '还没有分类',
                  actionLabel: '添加分类',
                  onAction: () => _editCategory(type: type),
                )
              else
                ...tops.map((top) {
                  final children = data.categories.where((c) => c.parentId == top.id).toList();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SoftCard(
                      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              CategoryAvatar(icon: top.icon, name: top.name, colorHex: top.color, size: 42),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(top.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                    ),
                                    if (children.isNotEmpty) ...[
                                      const SizedBox(width: 7),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: scheme.primaryContainer.withValues(alpha: 0.8),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '${children.length} 个子分类',
                                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: scheme.primary),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '添加子分类',
                                onPressed: () => _editCategory(type: type, parentId: top.id),
                                icon: const Icon(Icons.add_circle_outline_rounded, size: 21),
                              ),
                              PopupMenuButton<String>(
                                tooltip: '更多',
                                onSelected: (v) {
                                  if (v == 'edit') _editCategory(existing: top, type: type);
                                  if (v == 'delete') _deleteCategory(top, data.transactions, data.budgets);
                                },
                                itemBuilder: (ctx) => const [
                                  PopupMenuItem(value: 'edit', child: Text('编辑')),
                                  PopupMenuItem(value: 'delete', child: Text('删除')),
                                ],
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(Icons.more_vert_rounded, size: 20, color: scheme.onSurfaceVariant),
                                ),
                              ),
                            ],
                          ),
                          if (children.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Divider(color: scheme.outlineVariant.withValues(alpha: 0.55)),
                            const SizedBox(height: 8),
                            ...children.map((c) => Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Row(
                                    children: [
                                      const SizedBox(width: 8),
                                      Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: scheme.onSurfaceVariant),
                                      const SizedBox(width: 6),
                                      CategoryAvatar(icon: c.icon, name: c.name, colorHex: c.color, size: 28),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(c.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _editCategory(existing: c, type: type),
                                        icon: const Icon(Icons.edit_outlined, size: 17),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _deleteCategory(c, data.transactions, data.budgets),
                                        icon: Icon(Icons.delete_outline_rounded, size: 17, color: scheme.error),
                                      ),
                                    ],
                                  ),
                                )),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTags(ThemeData theme, ColorScheme scheme, LedgerData data) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 36),
      children: [
        if (data.tags.isEmpty)
          AppEmptyState(
            icon: Icons.sell_outlined,
            title: '还没有标签',
            actionLabel: '新建标签',
            onAction: () => _editTag(),
          )
        else
          ...data.tags.map((tag) {
            final used = data.transactions.where((t) => t.deletedAt == null && decodeTagIds(t.tagIdsJson).contains(tag.id)).length;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SoftCard(
                padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                child: Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(color: hexColor(tag.color), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tag.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                          Text('$used 笔交易使用', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _editTag(existing: tag),
                      icon: const Icon(Icons.edit_outlined, size: 19),
                    ),
                    IconButton(
                      onPressed: () => _deleteTag(tag, data.transactions),
                      icon: Icon(Icons.delete_outline_rounded, size: 19, color: scheme.error),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
