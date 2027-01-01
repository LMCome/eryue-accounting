import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api_client.dart';
import 'core/formatters.dart';
import 'core/secure_store.dart';
import 'data/database.dart';
import 'data/repository.dart';
import 'data/sync_engine.dart';
import 'domain/ai_models.dart';
import 'domain/local_stats.dart';

// ---------------------------------------------------------------------------
// 基础设施
// ---------------------------------------------------------------------------

final secureStoreProvider = Provider<SecureStore>((ref) => SecureStore());

final dbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final store = ref.watch(secureStoreProvider);
  return ApiClient(store, onAuthLost: () {
    Future.microtask(() => ref.read(sessionProvider.notifier).forceLogout());
  });
});

final repositoryProvider = Provider<LedgerRepository>((ref) {
  final repo = LedgerRepository(ref.watch(dbProvider), onLocalChanged: () {
    Future.microtask(() => ref.read(syncProvider.notifier).scheduleSync());
  });
  return repo;
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  return SyncEngine(
    api: ref.watch(apiClientProvider),
    db: ref.watch(dbProvider),
    repo: ref.watch(repositoryProvider),
  );
});

// ---------------------------------------------------------------------------
// 同步状态
// ---------------------------------------------------------------------------

class SyncUiState {
  const SyncUiState({
    this.started = false,
    this.syncing = false,
    this.pending = 0,
    this.lastSyncedAt,
    this.error,
    this.lastResult,
  });

  final bool started;
  final bool syncing;
  final int pending;
  final String? lastSyncedAt;
  final String? error;
  final SyncResult? lastResult;

  SyncUiState copyWith({
    bool? started,
    bool? syncing,
    int? pending,
    String? lastSyncedAt,
    String? error,
    bool clearError = false,
    SyncResult? lastResult,
  }) {
    return SyncUiState(
      started: started ?? this.started,
      syncing: syncing ?? this.syncing,
      pending: pending ?? this.pending,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      error: clearError ? null : (error ?? this.error),
      lastResult: lastResult ?? this.lastResult,
    );
  }
}

class SyncController extends StateNotifier<SyncUiState> {
  SyncController(this._ref) : super(const SyncUiState());
  final Ref _ref;
  Timer? _debounce;
  StreamSubscription<int>? _pendingSub;

  Future<void> start() async {
    final store = _ref.read(secureStoreProvider);
    final deviceId = await store.getOrCreateDeviceId();
    final db = _ref.read(dbProvider);
    await db.ensureSyncState(deviceId);
    final repo = _ref.read(repositoryProvider);
    final pending = await db.pendingCount();
    final last = await repo.getLastSyncedAt();
    _pendingSub?.cancel();
    _pendingSub = db.watchPendingCount().listen((count) {
      if (mounted) state = state.copyWith(pending: count);
    });
    if (!mounted) return;
    state = state.copyWith(started: true, pending: pending, lastSyncedAt: last);
  }

  void scheduleSync() {
    if (!state.started) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 900), () {
      syncNow(silent: true);
    });
  }

  Future<SyncResult> syncNow({bool clearLocalFirst = false, bool silent = false}) async {
    if (!state.started) {
      await start();
    }
    if (state.syncing) {
      final running = _ref.read(syncEngineProvider).running;
      if (running != null) return running;
    }
    if (mounted) state = state.copyWith(syncing: true, clearError: true);
    final engine = _ref.read(syncEngineProvider);
    final result = await engine.sync(clearLocalFirst: clearLocalFirst);
    final db = _ref.read(dbProvider);
    final repo = _ref.read(repositoryProvider);
    final pending = await db.pendingCount();
    final last = await repo.getLastSyncedAt();
    if (mounted) {
      state = SyncUiState(
        started: true,
        syncing: false,
        pending: pending,
        lastSyncedAt: last,
        error: result.ok ? null : result.error,
        lastResult: result,
      );
    }
    if (result.ok) {
      _ref.invalidate(ledgerDataProvider);
      _ref.invalidate(aiConversationsProvider);
      _ref.invalidate(followupsProvider);
      _ref.invalidate(followupsSummaryProvider);
      _ref.invalidate(healthV2Provider);
    }
    return result;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pendingSub?.cancel();
    super.dispose();
  }
}

final syncProvider = StateNotifierProvider<SyncController, SyncUiState>((ref) {
  return SyncController(ref);
});

// ---------------------------------------------------------------------------
// 登录会话
// ---------------------------------------------------------------------------

class SessionState {
  const SessionState({
    this.initialized = false,
    this.loggedIn = false,
    this.busy = false,
    this.serverUrl,
    this.username,
  });

  final bool initialized;
  final bool loggedIn;
  final bool busy;
  final String? serverUrl;
  final String? username;

  SessionState copyWith({
    bool? initialized,
    bool? loggedIn,
    bool? busy,
    String? serverUrl,
    String? username,
  }) {
    return SessionState(
      initialized: initialized ?? this.initialized,
      loggedIn: loggedIn ?? this.loggedIn,
      busy: busy ?? this.busy,
      serverUrl: serverUrl ?? this.serverUrl,
      username: username ?? this.username,
    );
  }
}

class SessionController extends StateNotifier<SessionState> {
  SessionController(this._ref) : super(const SessionState());
  final Ref _ref;

  Future<void> init() async {
    final store = _ref.read(secureStoreProvider);
    final server = await store.serverUrl;
    final access = await store.accessToken;
    final refresh = await store.refreshToken;
    final username = await store.username;
    final loggedIn = server != null && server.isNotEmpty && ((access != null && access.isNotEmpty) || (refresh != null && refresh.isNotEmpty));
    if (loggedIn) {
      await _ref.read(apiClientProvider).configureBaseUrl();
    }
    if (!mounted) return;
    state = SessionState(
      initialized: true,
      loggedIn: loggedIn,
      serverUrl: server,
      username: username,
    );
    if (loggedIn) {
      await _ref.read(syncProvider.notifier).start();
      unawaited(_ref.read(syncProvider.notifier).syncNow(silent: true));
    }
  }

  /// [clearLocalFirst] 为 true 时清空本地业务数据并拉取服务器快照（换服务器）。
  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
    bool clearLocalFirst = false,
  }) async {
    if (state.busy) return;
    state = state.copyWith(busy: true);
    try {
      final store = _ref.read(secureStoreProvider);
      final api = _ref.read(apiClientProvider);
      final deviceId = await store.getOrCreateDeviceId();
      await api.login(
        serverUrl: serverUrl,
        username: username,
        password: password,
        deviceId: deviceId,
      );
      await _ref.read(syncProvider.notifier).start();
      final result = await _ref.read(syncProvider.notifier).syncNow(
            clearLocalFirst: clearLocalFirst,
            silent: false,
          );
      if (!mounted) return;
      state = SessionState(
        initialized: true,
        loggedIn: true,
        busy: false,
        serverUrl: normalizeServerUrl(serverUrl),
        username: username,
      );
      if (!result.ok) {
        // 登录成功但同步失败：仍进入首页，本地可离线使用并在之后重试。
      }
    } on ApiException {
      if (mounted) state = state.copyWith(busy: false);
      rethrow;
    } catch (_) {
      if (mounted) state = state.copyWith(busy: false);
      rethrow;
    }
  }

  Future<void> logout() async {
    final api = _ref.read(apiClientProvider);
    try {
      await api.logout();
    } catch (_) {}
    if (!mounted) return;
    state = SessionState(
      initialized: true,
      loggedIn: false,
      busy: false,
      serverUrl: state.serverUrl,
      username: state.username,
    );
  }

  void forceLogout() {
    if (!mounted) return;
    state = SessionState(
      initialized: true,
      loggedIn: false,
      busy: false,
      serverUrl: state.serverUrl,
      username: state.username,
    );
  }
}

final sessionProvider = StateNotifierProvider<SessionController, SessionState>((ref) {
  return SessionController(ref);
});

// ---------------------------------------------------------------------------
// 主题
// ---------------------------------------------------------------------------

class ThemeController extends StateNotifier<ThemeMode> {
  ThemeController() : super(ThemeMode.system) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('eryue_theme_mode');
    state = switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('eryue_theme_mode', mode.name);
  }
}

final themeProvider = StateNotifierProvider<ThemeController, ThemeMode>((ref) {
  return ThemeController();
});

// ---------------------------------------------------------------------------
// 本地账本数据流（多表合并）
// ---------------------------------------------------------------------------

class LedgerData {
  const LedgerData({
    required this.accounts,
    required this.categories,
    required this.tags,
    required this.transactions,
    required this.budgets,
    this.balanceAdjustments = const [],
    this.reimbursementEntries = const [],
  });

  final List<AccountRecord> accounts;
  final List<CategoryRecord> categories;
  final List<TagRecord> tags;
  final List<TxRecord> transactions;
  final List<BudgetRecord> budgets;
  final List<BalanceAdjustmentRecord> balanceAdjustments;
  final List<ReimbursementEntryRecord> reimbursementEntries;

  AccountRecord? accountById(String? id) {
    if (id == null) return null;
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  CategoryRecord? categoryById(String? id) {
    if (id == null) return null;
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  TagRecord? tagById(String? id) {
    if (id == null) return null;
    for (final t in tags) {
      if (t.id == id) return t;
    }
    return null;
  }

  List<CategoryRecord> categoriesOf(String type, {bool topOnly = false}) {
    final list = categories.where((c) => c.type == type && (topOnly ? c.parentId == null : true)).toList();
    return list;
  }
}

Stream<LedgerData> _combineLedgerStreams(LedgerRepository repo) {
  late StreamController<LedgerData> controller;
  final subs = <StreamSubscription<dynamic>>[];
  var accounts = <AccountRecord>[];
  var categories = <CategoryRecord>[];
  var tags = <TagRecord>[];
  var transactions = <TxRecord>[];
  var budgets = <BudgetRecord>[];
  var balanceAdjustments = <BalanceAdjustmentRecord>[];
  var reimbursementEntries = <ReimbursementEntryRecord>[];
  var mask = 0;

  void emit() {
    if (mask == 127 && !controller.isClosed) {
      controller.add(LedgerData(
        accounts: List.unmodifiable(accounts),
        categories: List.unmodifiable(categories),
        tags: List.unmodifiable(tags),
        transactions: List.unmodifiable(transactions),
        budgets: List.unmodifiable(budgets),
        balanceAdjustments: List.unmodifiable(balanceAdjustments),
        reimbursementEntries: List.unmodifiable(reimbursementEntries),
      ));
    }
  }

  controller = StreamController<LedgerData>(
    onListen: () {
      subs.add(repo.watchAccounts().listen((v) {
        accounts = v;
        mask |= 1;
        emit();
      }));
      subs.add(repo.watchCategories().listen((v) {
        categories = v;
        mask |= 2;
        emit();
      }));
      subs.add(repo.watchTags().listen((v) {
        tags = v;
        mask |= 4;
        emit();
      }));
      subs.add(repo.watchTransactions().listen((v) {
        transactions = v;
        mask |= 8;
        emit();
      }));
      subs.add(repo.watchBudgets().listen((v) {
        budgets = v;
        mask |= 16;
        emit();
      }));
      subs.add(repo.watchBalanceAdjustments().listen((v) {
        balanceAdjustments = v;
        mask |= 32;
        emit();
      }));
      subs.add(repo.watchReimbursementEntries().listen((v) {
        reimbursementEntries = v;
        mask |= 64;
        emit();
      }));
    },
    onCancel: () async {
      for (final s in subs) {
        await s.cancel();
      }
    },
  );
  return controller.stream;
}

final ledgerDataProvider = StreamProvider<LedgerData>((ref) {
  final repo = ref.watch(repositoryProvider);
  return _combineLedgerStreams(repo);
});

// ---------------------------------------------------------------------------
// AI 对话列表
// ---------------------------------------------------------------------------

class AiConversation {
  const AiConversation({
    required this.id,
    required this.title,
    this.lastMessageAt,
    this.createdAt,
  });
  final String id;
  final String title;
  final String? lastMessageAt;
  final String? createdAt;
}

final aiConversationsProvider = FutureProvider((ref) async {
  final api = ref.watch(apiClientProvider);
  final data = await api.get('/ai/conversations', query: {'limit': 50});
  final list = (data is Map ? data['data'] : null) as List? ?? const [];
  return list.map((raw) {
    final m = Map<String, dynamic>.from(raw as Map);
    return AiConversation(
      id: m['id'].toString(),
      title: m['title']?.toString() ?? '新对话',
      lastMessageAt: m['lastMessageAt']?.toString(),
      createdAt: m['createdAt']?.toString(),
    );
  }).toList();
});

// 供页面便捷读取统计结果
List<FhTrendItem> buildLocalHealthTrend({
  required LedgerData data,
  required String endMonth,
  int months = 6,
}) {
  return LocalStatsService.healthTrend(
    endMonth: endMonth,
    months: months,
    transactions: data.transactions,
    accounts: data.accounts,
    budgets: data.budgets,
    adjustments: data.balanceAdjustments,
    reimbursements: data.reimbursementEntries,
  );
}

// ---------------------------------------------------------------------------
// AI 记忆 / 跟进中心 / 财务健康分 2.0（服务端）
// ---------------------------------------------------------------------------

final aiMemoriesProvider = FutureProvider<List<AiMemoryItem>>((ref) async {
  final loggedIn = ref.watch(sessionProvider.select((s) => s.loggedIn));
  if (!loggedIn) return const [];
  final raw = await ref.watch(apiClientProvider).get('/ai/memories', query: {'includeDisabled': true});
  final list = (raw is Map ? raw['data'] : null) as List? ?? const [];
  return list.whereType<Map>().map((e) => AiMemoryItem.fromJson(Map<String, dynamic>.from(e))).toList();
});

final followupsProvider = FutureProvider<List<FollowupItem>>((ref) async {
  final loggedIn = ref.watch(sessionProvider.select((s) => s.loggedIn));
  if (!loggedIn) return const [];
  final raw = await ref.watch(apiClientProvider).get('/ai/followups', query: {'month': currentMonth()});
  final list = (raw is Map ? raw['data'] : null) as List? ?? const [];
  return list.whereType<Map>().map((e) => FollowupItem.fromJson(Map<String, dynamic>.from(e))).toList();
});

final followupsSummaryProvider = FutureProvider<FollowupSummary>((ref) async {
  final loggedIn = ref.watch(sessionProvider.select((s) => s.loggedIn));
  if (!loggedIn) return const FollowupSummary(openCount: 0, highCount: 0);
  final raw = await ref.watch(apiClientProvider).get('/ai/followups/summary', query: {'month': currentMonth()});
  return FollowupSummary.fromJson(Map<String, dynamic>.from(raw as Map));
});

final healthV2Provider = FutureProvider.family<HealthV2Data, String>((ref, month) async {
  final loggedIn = ref.watch(sessionProvider.select((s) => s.loggedIn));
  if (!loggedIn) throw StateError('not_logged_in');
  final raw = await ref.watch(apiClientProvider).get('/insights/health-v2', query: {'month': month});
  return HealthV2Data.fromJson(Map<String, dynamic>.from(raw as Map));
});
