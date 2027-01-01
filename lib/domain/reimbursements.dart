import '../data/database.dart';

/// 报销状态：未标记 / 待报销 / 部分报销 / 已报销 / 超额报销。
class ReimbursementSummary {
  const ReimbursementSummary({
    required this.wanted,
    required this.expenseCents,
    required this.receivedCents,
    required this.entryCount,
  });

  final bool wanted;
  final int expenseCents;
  final int receivedCents;
  final int entryCount;

  int get remainingCents {
    final left = expenseCents - receivedCents;
    return left < 0 ? 0 : left;
  }

  double get progress => expenseCents <= 0 ? 0 : (receivedCents / expenseCents).clamp(0, 1).toDouble();

  String get code {
    if (receivedCents > expenseCents && expenseCents > 0) return 'over';
    if (receivedCents >= expenseCents && expenseCents > 0) return 'full';
    if (receivedCents > 0) return 'partial';
    if (wanted) return 'pending';
    return 'none';
  }

  String get label => switch (code) {
        'over' => '超额报销',
        'full' => '已报销',
        'partial' => '部分报销',
        'pending' => '待报销',
        _ => '未报销',
      };

  bool get isTracked => code != 'none';
}

List<ReimbursementEntryRecord> activeReimbursementEntries(List<ReimbursementEntryRecord> all) =>
    all.where((e) => e.deletedAt == null).toList();

Map<String, int> reimbursementTotalsByTransaction(List<ReimbursementEntryRecord> entries) {
  final map = <String, int>{};
  for (final e in entries) {
    if (e.deletedAt != null) continue;
    map[e.transactionId] = (map[e.transactionId] ?? 0) + e.amountCents;
  }
  return map;
}

ReimbursementSummary reimbursementSummaryFor(
  TxRecord tx,
  List<ReimbursementEntryRecord> reimbursements, {
  Map<String, int>? totalsByTx,
}) {
  final active = reimbursements.where((e) => e.deletedAt == null && e.transactionId == tx.id);
  final received = totalsByTx != null
      ? (totalsByTx[tx.id] ?? 0)
      : active.fold<int>(0, (sum, e) => sum + e.amountCents);
  return ReimbursementSummary(
    wanted: tx.reimburseWanted || received > 0,
    expenseCents: tx.amountCents,
    receivedCents: received,
    entryCount: totalsByTx != null && active.isEmpty ? 0 : active.length,
  );
}
