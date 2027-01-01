import '../data/database.dart';

/// 从历史账单里提取商家联想：按使用次数排序，再按名称排序；输入关键字时只保留包含关键字的商家。
List<String> suggestMerchants({
  required List<TxRecord> transactions,
  required String query,
  int limit = 6,
}) {
  final counts = <String, int>{};
  for (final tx in transactions) {
    if (tx.deletedAt != null) continue;
    final name = tx.merchant.trim();
    if (name.isEmpty) continue;
    counts[name] = (counts[name] ?? 0) + 1;
  }
  if (counts.isEmpty) return const [];
  final q = query.trim().toLowerCase();
  final entries = counts.entries.where((e) => q.isEmpty || e.key.toLowerCase().contains(q)).toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return entries.take(limit).map((e) => e.key).toList();
}
