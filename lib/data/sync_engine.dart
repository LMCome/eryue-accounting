import 'dart:convert';

import 'package:drift/drift.dart';

import '../core/api_client.dart';
import 'database.dart';
import 'repository.dart';

class SyncResult {
  const SyncResult({
    required this.ok,
    this.error,
    this.pushed = 0,
    this.pulled = 0,
    this.errorCode,
  });

  final bool ok;
  final String? error;
  final String? errorCode;
  final int pushed;
  final int pulled;
}

class SyncEngine {
  SyncEngine({required this.api, required this.db, required this.repo});

  final ApiClient api;
  final AppDatabase db;
  final LedgerRepository repo;

  Future<SyncResult>? _running;

  Future<SyncResult>? get running => _running;

  Future<SyncResult> sync({bool clearLocalFirst = false}) {
    final current = _running;
    if (current != null) return current;
    final future = _doSync(clearLocalFirst: clearLocalFirst);
    _running = future;
    future.whenComplete(() => _running = null);
    return future;
  }

  Future<SyncResult> _doSync({required bool clearLocalFirst}) async {
    try {
      final hasLocal = await db.hasLocalBusinessData();
      final initialCursor = await repo.getCursor();
      if (clearLocalFirst || (initialCursor == 0 && !hasLocal)) {
        final raw = await api.get('/sync/snapshot');
        final snapshot = _asMap(raw);
        await repo.applySnapshot(snapshot);
        final snapCursor = (snapshot['cursor'] as num?)?.toInt() ?? 0;
        // snapshot 已把 cursor 设为当前最大 revision；之后只拉增量。
        if (snapCursor < 0) {
          await repo.setCursor(0);
        }
        return const SyncResult(ok: true, pulled: 1);
      }

      var pushed = 0;
      var pulled = 0;

      // 1) 推送 outbox（循环直到清空或遇到错误）
      while (true) {
        final outboxQuery = db.select(db.outboxEntries)..orderBy([(t) => OrderingTerm.asc(t.createdAt)]);
        outboxQuery.limit(500);
        final entries = await outboxQuery.get();
        if (entries.isEmpty) break;
        final byMutation = {for (final e in entries) e.mutationId: e};
        final mutations = entries.map((e) {
          Map<String, dynamic>? payload;
          if (e.op != 'DELETE' && e.payloadJson != null && e.payloadJson!.isNotEmpty) {
            payload = _asMap(jsonDecode(e.payloadJson!));
          }
          return {
            'mutationId': e.mutationId,
            'entityType': e.entityType,
            'entityId': e.entityId,
            'op': e.op,
            'clientUpdatedAt': e.clientUpdatedAt,
            'payload': payload,
          };
        }).toList();

        final resp = _asMap(await api.post('/sync/push', data: {'mutations': mutations}));
        final results = (resp['results'] as List? ?? const []);
        for (final raw in results) {
          final r = _asMap(raw);
          final mutationId = r['mutationId']?.toString();
          final entry = byMutation[mutationId];
          final entityType = r['entityType']?.toString() ?? entry?.entityType;
          final entityId = r['entityId']?.toString() ?? entry?.entityId;
          if (mutationId != null) {
            await (db.delete(db.outboxEntries)..where((t) => t.mutationId.equals(mutationId))).go();
          }
          final status = r['status']?.toString();
          final serverRecord = r['serverRecord'];
          if (entityType != null && entityId != null && serverRecord is Map) {
            // clearDirty=false：若该实体还有更新的本地 outbox，则保留本地。
            await repo.applyServerRecord(
              entityType,
              Map<String, dynamic>.from(serverRecord),
              clearDirty: false,
            );
          } else if (status == 'APPLIED' && entityType != null && entityId != null) {
            await repo.markEntityClean(entityType, entityId);
          }
          if (status == 'APPLIED') pushed++;
        }
        // 理论上服务端返回结果数等于请求数；异常响应避免死循环。
        if (results.length < entries.length) break;
      }

      // 2) 拉取增量
      var pullCursor = await repo.getCursor();
      while (true) {
        final raw = await api.get('/sync/pull', query: {'cursor': pullCursor, 'limit': 500});
        final page = _asMap(raw);
        final items = (page['items'] as List? ?? const []);
        for (final rawItem in items) {
          if (rawItem is Map) {
            await repo.applyPullItem(Map<String, dynamic>.from(rawItem));
            pulled++;
          }
        }
        final next = (page['nextCursor'] as num?)?.toInt() ?? pullCursor;
        final hasMore = page['hasMore'] == true;
        if (next != pullCursor) {
          pullCursor = next;
          await repo.setCursor(pullCursor);
        }
        if (!hasMore || items.isEmpty) break;
      }

      await (db.update(db.syncStates)..where((t) => t.id.equals(1))).write(
        SyncStatesCompanion(lastSyncedAt: Value(nowUtcForRepo())),
      );
      return SyncResult(ok: true, pushed: pushed, pulled: pulled);
    } on ApiException catch (e) {
      return SyncResult(ok: false, error: e.message, errorCode: e.code);
    } catch (e) {
      return SyncResult(ok: false, error: '同步失败：$e', errorCode: 'SYNC_FAILED');
    }
  }

  Map<String, dynamic> _asMap(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return <String, dynamic>{};
  }
}

String nowUtcForRepo() => DateTime.now().toUtc().toIso8601String();
