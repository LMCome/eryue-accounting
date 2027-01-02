import '../data/database.dart';
import '../data/repository.dart';

/// 原生通知监听识别出的微信支付草稿（字段与 Android AutoBookStore 对齐）。
class AutoBookDraft {
  const AutoBookDraft({
    required this.id,
    required this.txId,
    required this.amountCents,
    required this.merchant,
    required this.categoryName,
    required this.accountName,
    required this.note,
    required this.occurredAt,
    required this.raw,
    required this.capturedAtMs,
  });

  final String id;
  final String txId;
  final int amountCents;
  final String merchant;
  final String categoryName;
  final String accountName;
  final String note;
  final String occurredAt;
  final String raw;
  final int capturedAtMs;

  static AutoBookDraft? fromMap(Map<String, dynamic> map) {
    final id = map['id']?.toString().trim() ?? '';
    final txId = map['txId']?.toString().trim() ?? '';
    final amountCents = (map['amountCents'] as num?)?.toInt() ?? 0;
    final occurredAt = map['occurredAt']?.toString().trim() ?? '';
    if (id.isEmpty || txId.isEmpty || amountCents <= 0 || occurredAt.isEmpty) return null;
    return AutoBookDraft(
      id: id,
      txId: txId,
      amountCents: amountCents,
      merchant: map['merchant']?.toString().trim() ?? '',
      categoryName: map['categoryName']?.toString().trim() ?? '',
      accountName: map['accountName']?.toString().trim() ?? '',
      note: map['note']?.toString().trim() ?? '',
      occurredAt: occurredAt,
      raw: map['raw']?.toString() ?? '',
      capturedAtMs: (map['capturedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 默认入账账户：优先同名账户（零钱通），其次微信钱包类账户，避免记到已归档账户。
AccountRecord? pickAutoBookAccount(List<AccountRecord> accounts, String? preferredName) {
  final active = accounts.where((a) => !a.isArchived).toList();
  final pool = active.isNotEmpty ? active : accounts;
  if (pool.isEmpty) return null;
  final name = preferredName?.trim() ?? '';
  if (name.isNotEmpty) {
    for (final a in pool) {
      if (a.name == name) return a;
    }
  }
  if (name.isEmpty || name == '零钱通' || name == '微信钱包') {
    for (final a in pool) {
      if (a.type == 'WECHAT') return a;
    }
  }
  return pool.first;
}

/// 默认支出分类：优先同名一级分类，其次「其他支出」，再退到任一支出分类。
CategoryRecord? pickAutoBookCategory(List<CategoryRecord> categories, String? preferredName) {
  final expenses = categories.where((c) => c.type == 'EXPENSE').toList();
  final pool = expenses.isNotEmpty ? expenses : categories;
  if (pool.isEmpty) return null;
  final top = pool.where((c) => c.parentId == null || c.parentId!.isEmpty).toList();
  final topPool = top.isNotEmpty ? top : pool;
  final name = preferredName?.trim() ?? '';
  if (name.isNotEmpty) {
    for (final c in topPool) {
      if (c.name == name) return c;
    }
  }
  for (final c in topPool) {
    if (c.name == '其他支出') return c;
  }
  return topPool.first;
}

class AutoBookDrainResult {
  const AutoBookDrainResult({required this.changed, required this.booked, required this.undone, required this.failed});

  final bool changed;
  final int booked;
  final int undone;
  final int failed;

  static const none = AutoBookDrainResult(changed: false, booked: 0, undone: 0, failed: 0);
}

/// 消费原生自动记账队列：先处理撤销，再写入待入账草稿（幂等，已有交易只标记完成）。
/// 通过依赖注入 NativeBridge 方法，便于在内存数据库上完整验证。
Future<AutoBookDrainResult> drainAutoBookQueue({
  required LedgerRepository repo,
  required Future<List<Map<String, dynamic>>> Function() getPendingSaves,
  required Future<List<Map<String, dynamic>>> Function() getPendingUndos,
  required Future<void> Function(String id) markBooked,
  required Future<void> Function(String id, String error) markFailed,
  required Future<void> Function(String id) finishUndo,
}) async {
  var changed = false;
  var booked = 0;
  var undone = 0;
  var failed = 0;

  Future<void> handleUndos() async {
    final undos = await getPendingUndos();
    for (final raw in undos) {
      final draftId = raw['id']?.toString();
      final txId = raw['txId']?.toString();
      if (draftId == null || draftId.isEmpty) continue;
      try {
        if (txId != null && txId.isNotEmpty) {
          final tx = await repo.transactionById(txId);
          if (tx != null && tx.deletedAt == null) {
            await repo.softDeleteTransaction(txId);
            changed = true;
          }
        }
        await finishUndo(draftId);
        undone++;
      } catch (_) {
        // 撤销失败保留 undo_requested，下次回到 App 时重试
      }
    }
  }

  await handleUndos();

  final saves = await getPendingSaves();
  if (saves.isNotEmpty) {
    final accounts = await repo.allAccounts();
    final categories = await repo.allCategories();
    for (final raw in saves) {
      final draftId = raw['id']?.toString();
      if (draftId == null || draftId.isEmpty) continue;
      final draft = AutoBookDraft.fromMap(raw);
      if (draft == null) {
        await markFailed(draftId, '草稿数据不完整');
        failed++;
        continue;
      }
      try {
        final existing = await repo.transactionById(draft.txId);
        final account = pickAutoBookAccount(accounts, draft.accountName);
        final category = pickAutoBookCategory(categories, draft.categoryName);
        if (account == null || category == null) {
          await markFailed(draftId, '缺少可用账户或支出分类');
          failed++;
          continue;
        }
        final note = draft.note.isEmpty ? (draft.merchant.isEmpty ? '微信支付' : draft.merchant) : draft.note;
        final occurredLocal = DateTime.tryParse(draft.occurredAt) ??
            (draft.capturedAtMs > 0 ? DateTime.fromMillisecondsSinceEpoch(draft.capturedAtMs) : DateTime.now());
        if (existing == null) {
          await repo.saveTransaction(
            id: draft.txId,
            type: 'EXPENSE',
            amountCents: draft.amountCents,
            accountId: account.id,
            categoryId: category.id,
            occurredLocal: occurredLocal,
            occurredAt: draft.occurredAt,
            note: note,
            merchant: draft.merchant,
            source: 'IMPORT',
          );
          changed = true;
          booked++;
        } else if (existing.deletedAt == null &&
            (existing.merchant != draft.merchant ||
                existing.note != note ||
                existing.categoryId != category.id ||
                existing.accountId != account.id)) {
          // 原生侧跨应用合并补充了更具体的商户/分类/账户：更新同一笔交易并重新入队同步
          await repo.saveTransaction(
            id: draft.txId,
            type: 'EXPENSE',
            amountCents: draft.amountCents,
            accountId: account.id,
            categoryId: category.id,
            occurredLocal: occurredLocal,
            occurredAt: existing.occurredAt,
            note: note,
            merchant: draft.merchant,
            source: 'IMPORT',
          );
          changed = true;
          booked++;
        }
        await markBooked(draftId);
      } catch (_) {
        // 写入失败保留 pending，下次回到 App 时重试；避免误删或重复写入
      }
    }
  }

  // 入账写入期间用户点了「撤销」：原生端不会把 undo_requested 改成 booked，这里补删刚写入的交易
  await handleUndos();

  if (!changed && booked == 0 && undone == 0 && failed == 0) return AutoBookDrainResult.none;
  return AutoBookDrainResult(changed: changed, booked: booked, undone: undone, failed: failed);
}
