import 'dart:convert';
import 'dart:io';

import 'package:eryue_accounting/core/app_updater.dart';
import 'package:eryue_accounting/core/secure_store.dart';
import 'package:eryue_accounting/core/theme.dart';
import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/domain/ai_models.dart';
import 'package:eryue_accounting/features/accounts/accounts_page.dart';
import 'package:eryue_accounting/features/ai/ai_chat_page.dart';
import 'package:eryue_accounting/features/ai/ai_memory_page.dart';
import 'package:eryue_accounting/features/ai/ai_parse_page.dart';
import 'package:eryue_accounting/features/assets/asset_flow_page.dart';
import 'package:eryue_accounting/features/assets/assets_page.dart';
import 'package:eryue_accounting/features/auth/login_page.dart';
import 'package:eryue_accounting/features/budget/budget_page.dart';
import 'package:eryue_accounting/features/budget/budget_suggest_page.dart';
import 'package:eryue_accounting/features/categories/categories_page.dart';
import 'package:eryue_accounting/features/export/export_page.dart';
import 'package:eryue_accounting/features/followups/followups_page.dart';
import 'package:eryue_accounting/features/health/health_page.dart';
import 'package:eryue_accounting/features/health/health_v2_view.dart';
import 'package:eryue_accounting/features/import/bill_import_page.dart';
import 'package:eryue_accounting/features/notifications/notification_drafts_page.dart';
import 'package:eryue_accounting/features/receipt/receipt_page.dart';
import 'package:eryue_accounting/features/recurring/recurring_page.dart';
import 'package:eryue_accounting/features/reimbursements/reimbursements_page.dart';
import 'package:eryue_accounting/features/rules/category_rules_page.dart';
import 'package:eryue_accounting/features/savings/savings_plan_page.dart';
import 'package:eryue_accounting/features/shell/main_shell.dart';
import 'package:eryue_accounting/features/stats/stats_page.dart';
import 'package:eryue_accounting/features/transactions/calendar_page.dart';
import 'package:eryue_accounting/features/transactions/record_page.dart';
import 'package:eryue_accounting/features/update/update_dialog.dart';
import 'package:eryue_accounting/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _now = '2027-01-01T12:10:00+08:00';
const _month = '2027-01';

AccountRecord _acc(String id, String name, String type, String color, int opening) => AccountRecord(
      id: id,
      name: name,
      type: type,
      color: color,
      openingBalanceCents: opening,
      currency: 'CNY',
      sortOrder: 0,
      isArchived: false,
      createdAt: _now,
      updatedAt: _now,
      dirty: false,
    );

CategoryRecord _cat(String id, String name, String type, String icon, String color, {String? parentId, int sort = 0}) => CategoryRecord(
      id: id,
      name: name,
      type: type,
      parentId: parentId,
      icon: icon,
      color: color,
      isSystem: false,
      sortOrder: sort,
      createdAt: _now,
      updatedAt: _now,
      dirty: false,
    );

TxRecord _tx(String id, String type, int cents, String cat, String acc, String date, String time, String note, String merchant, {bool reimb = false}) => TxRecord(
      id: id,
      type: type,
      amountCents: cents,
      accountId: acc,
      categoryId: type == 'TRANSFER' ? null : cat,
      tagIdsJson: '[]',
      occurredAt: '${date}T$time:00+08:00',
      occurredDate: date,
      note: note,
      merchant: merchant,
      source: 'MANUAL',
      reimburseWanted: reimb,
      createdAt: _now,
      updatedAt: _now,
      dirty: false,
    );

BudgetRecord _budget(String id, String scope, String? cat, int cents) => BudgetRecord(
      id: id,
      month: _month,
      scope: scope,
      categoryId: cat,
      amountCents: cents,
      createdAt: _now,
      updatedAt: _now,
      dirty: false,
    );

final _sample = LedgerData(
  accounts: [
    _acc('a1', '现金', 'CASH', '#F0A21C', 0),
    _acc('a2', '支付宝', 'ALIPAY', '#3568FF', 0),
    _acc('a3', '微信钱包', 'WECHAT', '#1FA463', 0),
    _acc('a4', '储蓄卡', 'BANK', '#4B9A8F', 320000),
  ],
  categories: [
    _cat('c1', '餐饮', 'EXPENSE', 'restaurant', '#FF8A3D', sort: 1),
    _cat('c11', '早餐', 'EXPENSE', 'local_cafe', '#F0A21C', parentId: 'c1', sort: 2),
    _cat('c2', '交通', 'EXPENSE', 'directions_bus', '#3568FF', sort: 3),
    _cat('c3', '购物', 'EXPENSE', 'shopping_bag', '#9B72CF', sort: 4),
    _cat('c4', '日用', 'EXPENSE', 'local_grocery_store', '#1FA463', sort: 5),
    _cat('c5', '娱乐', 'EXPENSE', 'sports_esports', '#F0A21C', sort: 6),
    _cat('c6', '居住', 'EXPENSE', 'home', '#4B9A8F', sort: 7),
    _cat('c7', '工资', 'INCOME', 'payments', '#1FA463', sort: 1),
    _cat('c8', '兼职', 'INCOME', 'work', '#3568FF', sort: 2),
  ],
  tags: const [],
  transactions: [
    _tx('t1', 'EXPENSE', 2500, 'c1', 'a2', '2027-01-31', '12:10', '午饭', '沙县小吃'),
    _tx('t2', 'EXPENSE', 400, 'c2', 'a3', '2027-01-31', '08:20', '地铁', '杭州地铁'),
    _tx('t3', 'EXPENSE', 12860, 'c4', 'a4', '2027-01-30', '19:45', '超市采购', '盒马'),
    _tx('t4', 'EXPENSE', 1800, 'c1', 'a2', '2027-01-30', '15:30', '奶茶', '霸王茶姬'),
    _tx('t5', 'EXPENSE', 4500, 'c5', 'a2', '2027-01-28', '20:15', '电影票', '万达影城'),
    _tx('t6', 'EXPENSE', 3250, 'c2', 'a2', '2027-01-29', '22:40', '打车', '滴滴'),
    _tx('t7', 'INCOME', 500000, 'c7', 'a4', '2027-01-15', '10:00', '12月工资', '公司'),
    _tx('t8', 'EXPENSE', 69900, 'c3', 'a2', '2027-01-20', '13:20', '羽绒服', '优衣库'),
    _tx('t9', 'EXPENSE', 250000, 'c6', 'a4', '2027-01-05', '09:00', '房租', '房东'),
  ],
  budgets: [
    _budget('b1', 'TOTAL', null, 500000),
    _budget('b2', 'CATEGORY', 'c1', 60000),
    _budget('b3', 'CATEGORY', 'c3', 80000),
  ],
);

final _empty = LedgerData(
  accounts: _sample.accounts,
  categories: _sample.categories,
  tags: const [],
  transactions: const [],
  budgets: const [],
);

final _historySample = LedgerData(  accounts: _sample.accounts,
  categories: _sample.categories,
  tags: const [],
  transactions: [
    ..._sample.transactions,
    _tx('h1', 'EXPENSE', 3800, 'c1', 'a2', '2026-12-12', '12:00', '午饭', '沙县小吃'),
    _tx('h2', 'EXPENSE', 15600, 'c4', 'a4', '2026-12-18', '19:00', '日用品', '盒马'),
    _tx('h3', 'EXPENSE', 6200, 'c2', 'a2', '2026-12-20', '08:00', '通勤', '地铁'),
    _tx('h4', 'EXPENSE', 4200, 'c1', 'a2', '2026-11-10', '12:00', '午饭', '沙县小吃'),
    _tx('h5', 'EXPENSE', 18900, 'c3', 'a2', '2026-11-15', '20:00', '衣服', '优衣库'),
    _tx('h6', 'EXPENSE', 5000, 'c2', 'a3', '2026-11-18', '18:00', '打车', '滴滴'),
    _tx('h7', 'EXPENSE', 3600, 'c1', 'a2', '2026-10-09', '12:00', '午饭', '沙县小吃'),
    _tx('h8', 'EXPENSE', 9800, 'c4', 'a4', '2026-10-14', '19:00', '超市', '盒马'),
  ],
  budgets: _sample.budgets,
);

final _p2Sample = LedgerData(
  accounts: _sample.accounts,
  categories: _sample.categories,
  tags: const [],
  transactions: [
    ..._sample.transactions,
    _tx('t10', 'EXPENSE', 12000, 'c3', 'a2', '2027-01-10', '12:00', '学院教材报销', '新华书店', reimb: true),
    _tx('t11', 'EXPENSE', 6800, 'c4', 'a2', '2027-01-12', '18:30', '实验耗材', '文二路文具店', reimb: true),
  ],
  budgets: _sample.budgets,
  balanceAdjustments: [
    BalanceAdjustmentRecord(
      id: 'adj1',
      accountId: 'a4',
      amountCents: -2500,
      beforeBalanceCents: 312000,
      afterBalanceCents: 309500,
      occurredAt: '2027-01-01T09:00:00+08:00',
      occurredDate: '2027-01-01',
      reason: '对账补齐',
      note: '银行卡实际余额校准',
      createdAt: _now,
      updatedAt: _now,
      dirty: false,
    ),
  ],
  reimbursementEntries: [
    ReimbursementEntryRecord(
      id: 're1',
      transactionId: 't10',
      accountId: 'a4',
      amountCents: 7000,
      occurredAt: '2027-01-11T10:00:00+08:00',
      occurredDate: '2027-01-11',
      note: '学院报销第一批',
      createdAt: _now,
      updatedAt: _now,
      dirty: false,
    ),
  ],
);

class _FakeSecureStore extends SecureStore {
  @override
  Future<String?> get serverUrl async => null;
  @override
  Future<String?> get username async => null;
  @override
  Future<String?> get accessToken async => null;
  @override
  Future<String?> get refreshToken async => null;
}

ThemeData _previewTheme(ThemeData b) {
  TextStyle? fam(TextStyle? s) => s?.copyWith(fontFamily: 'sans-serif');
  final i = b.inputDecorationTheme;
  final orig = b.textTheme;
  final textTheme = orig.apply(fontFamily: 'sans-serif').copyWith(
    headlineMedium: orig.headlineMedium,
    headlineSmall: orig.headlineSmall,
    titleLarge: orig.titleLarge,
  );
  return b.copyWith(
    textTheme: textTheme,
    primaryTextTheme: b.primaryTextTheme.apply(fontFamily: 'sans-serif'),
    appBarTheme: b.appBarTheme,
    inputDecorationTheme: i.copyWith(
      hintStyle: fam(i.hintStyle),
      labelStyle: fam(i.labelStyle),
      floatingLabelStyle: fam(i.floatingLabelStyle),
      errorStyle: fam(i.errorStyle),
    ),
    dialogTheme: b.dialogTheme.copyWith(
      contentTextStyle: fam(b.dialogTheme.contentTextStyle),
    ),
    listTileTheme: b.listTileTheme.copyWith(
      titleTextStyle: fam(b.listTileTheme.titleTextStyle),
      subtitleTextStyle: fam(b.listTileTheme.subtitleTextStyle),
    ),
    chipTheme: b.chipTheme.copyWith(
      labelStyle: fam(b.chipTheme.labelStyle),
      secondaryLabelStyle: fam(b.chipTheme.secondaryLabelStyle),
    ),
    snackBarTheme: b.snackBarTheme.copyWith(contentTextStyle: fam(b.snackBarTheme.contentTextStyle)),
    filledButtonTheme: FilledButtonThemeData(
      style: b.filledButtonTheme.style?.copyWith(textStyle: WidgetStatePropertyAll(fam(b.filledButtonTheme.style?.textStyle?.resolve({})))),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: b.outlinedButtonTheme.style?.copyWith(textStyle: WidgetStatePropertyAll(fam(b.outlinedButtonTheme.style?.textStyle?.resolve({})))),
    ),
    textButtonTheme: TextButtonThemeData(
      style: b.textButtonTheme.style?.copyWith(textStyle: WidgetStatePropertyAll(fam(b.textButtonTheme.style?.textStyle?.resolve({})))),
    ),
  );
}

Future<void> _pumpPage(WidgetTester tester, Widget page, {LedgerData? data, List<Override> overrides = const [], double height = 1612}) async {
  tester.view.physicalSize = Size(720, height);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ledgerDataProvider.overrideWith((ref) => Stream.value(data ?? _sample)),
        syncProvider.overrideWith((ref) => SyncController(ref)),
        ...overrides,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _previewTheme(AppTheme.light()),
        locale: const Locale('zh', 'CN'),
        home: page,
      ),
    ),
  );
  await tester.pump();
  await tester.runAsync(() async {
    final ctx = tester.element(find.byType(Scaffold).first);
    await precacheImage(const AssetImage('assets/images/mascot.png'), ctx);
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

const _wechatPreview = '''微信支付账单明细,,,,,,,,
微信昵称：[测试],,,,,,,,
交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
2026-12-31 12:10:00,商户消费,瑞幸咖啡,生椰拿铁,支出,¥18.00,零钱,支付成功,1,1,"/",
2026-12-30 19:45:00,商户消费,盒马,水果,支出,¥128.60,零钱,支付成功,2,2,"/",
2026-12-29 08:20:00,商户消费,杭州地铁,地铁,支出,¥4.00,零钱,支付成功,3,3,"/",
2026-12-28 20:00:00,转账,张三,转账,收入,¥200.00,零钱,已存入零钱,4,4,"/",
2026-12-30 19:45:00,商户消费,盒马,水果,支出,¥128.60,零钱,支付成功,5,5,"/",
''';

void _resetPrefs() => SharedPreferences.setMockInitialValues({});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final loader = FontLoader('Fredoka')..addFont(rootBundle.load('assets/fonts/Fredoka-Variable.ttf'));
    await loader.load();
    final titleLoader = FontLoader('FZVariety')..addFont(rootBundle.load('assets/fonts/FZVariety.ttf'));
    await titleLoader.load();
    final cnFile = File(r'C:\Windows\Fonts\msyh.ttc');
    if (cnFile.existsSync()) {
      final cnData = ByteData.sublistView(cnFile.readAsBytesSync());
      final cnLoader = FontLoader('sans-serif')..addFont(Future<ByteData>.value(cnData));
      await cnLoader.load();
      for (final family in ['Ahem', 'FlutterTest', 'Roboto']) {
        final extra = FontLoader(family)..addFont(Future<ByteData>.value(cnData));
        await extra.load();
      }
    }
    final iconFile = File(r'D:\dev\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf');
    if (iconFile.existsSync()) {
      final iconData = ByteData.sublistView(iconFile.readAsBytesSync());
      final iconLoader = FontLoader('MaterialIcons')..addFont(Future<ByteData>.value(iconData));
      await iconLoader.load();
    }
  });

  testWidgets('home-populated', (tester) async {
    await _pumpPage(tester, const MainShell());
    await expectLater(find.byType(MainShell), matchesGoldenFile('goldens/home_populated.png'));
  });

  testWidgets('home-empty', (tester) async {
    await _pumpPage(tester, const MainShell(), data: _empty);
    await expectLater(find.byType(MainShell), matchesGoldenFile('goldens/home_empty.png'));
  });

  testWidgets('stats', (tester) async {
    await _pumpPage(tester, const StatsPage());
    await expectLater(find.byType(StatsPage), matchesGoldenFile('goldens/stats.png'));
  });

  testWidgets('budget', (tester) async {
    await _pumpPage(tester, const BudgetPage(initialMonth: _month));
    await expectLater(find.byType(BudgetPage), matchesGoldenFile('goldens/budget.png'));
  });

  testWidgets('health', (tester) async {
    await _pumpPage(tester, const HealthPage(initialMonth: _month));
    await expectLater(find.byType(HealthPage), matchesGoldenFile('goldens/health.png'));
  });

  testWidgets('record', (tester) async {
    await _pumpPage(tester, const RecordPage());
    await expectLater(find.byType(RecordPage), matchesGoldenFile('goldens/record.png'));
  });

  testWidgets('accounts', (tester) async {
    await _pumpPage(tester, const AccountsPage());
    await expectLater(find.byType(AccountsPage), matchesGoldenFile('goldens/accounts.png'));
  });

  testWidgets('categories', (tester) async {
    await _pumpPage(tester, const CategoriesPage());
    await expectLater(find.byType(CategoriesPage), matchesGoldenFile('goldens/categories.png'));
  });

  testWidgets('settings', (tester) async {
    await _pumpPage(tester, const MainShell());
    await tester.tap(find.text('我的'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await expectLater(find.byType(MainShell), matchesGoldenFile('goldens/settings.png'));
  });

  testWidgets('auto-book', (tester) async {
    const channel = MethodChannel('eryue/native');
    final logs = [
      {
        'capturedAtMs': DateTime(2027, 1, 2, 12, 30).millisecondsSinceEpoch,
        'packageName': 'com.eg.android.AlipayGphone',
        'title': '',
        'raw': '交易提醒 你有一笔12.50元的支出 交易对象：星巴克',
        'status': 'booked',
        'reason': '已自动记账',
        'amountCents': 1250,
        'merchant': '星巴克',
        'categoryName': '餐饮',
      },
      {
        'capturedAtMs': DateTime(2027, 1, 2, 11, 8).millisecondsSinceEpoch,
        'packageName': 'com.jingdong.app.mall',
        'title': '京东',
        'raw': '京东 订单支付成功，实付¥59.90',
        'status': 'booked',
        'reason': '已自动记账',
        'amountCents': 5990,
        'merchant': '京东',
        'categoryName': '购物',
      },
      {
        'capturedAtMs': DateTime(2027, 1, 2, 10, 20).millisecondsSinceEpoch,
        'packageName': 'com.tencent.mm',
        'title': '微信支付',
        'raw': '微信支付 支付成功 ¥32.00',
        'status': 'skipped',
        'reason': '重复通知，已忽略',
        'amountCents': 3200,
        'merchant': '微信支付',
        'categoryName': '其他支出',
      },
      {
        'capturedAtMs': DateTime(2027, 1, 1, 20, 15).millisecondsSinceEpoch,
        'packageName': 'com.unionpay',
        'title': '云闪付',
        'raw': '云闪付 收款到账¥50.00',
        'status': 'ignored',
        'reason': '排除词:收款到账',
        'amountCents': 0,
        'merchant': '',
        'categoryName': '',
      },
    ];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'isNotificationAccessEnabled':
          return true;
        case 'isAutoBookEnabled':
          return true;
        case 'getNotificationDrafts':
          return '[]';
        case 'getAutoBookLogs':
          return jsonEncode(logs);
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await _pumpPage(tester, const NotificationDraftsPage(), height: 2080);
    await tester.pump(const Duration(milliseconds: 100));
    await expectLater(find.byType(NotificationDraftsPage), matchesGoldenFile('goldens/auto_book_page.png'));
  });

  testWidgets('login', (tester) async {
    await _pumpPage(tester, const LoginPage(), overrides: [
      secureStoreProvider.overrideWithValue(_FakeSecureStore()),
    ]);
    await expectLater(find.byType(LoginPage), matchesGoldenFile('goldens/login.png'));
  });

  testWidgets('ai-parse', (tester) async {
    await _pumpPage(tester, const AiParsePage());
    await expectLater(find.byType(AiParsePage), matchesGoldenFile('goldens/ai_parse.png'));
  });

  testWidgets('ai-chat', (tester) async {
    await _pumpPage(tester, const AiChatPage());
    await expectLater(find.byType(AiChatPage), matchesGoldenFile('goldens/ai_chat.png'));
  });

  testWidgets('export', (tester) async {
    await _pumpPage(tester, const ExportPage());
    await expectLater(find.byType(ExportPage), matchesGoldenFile('goldens/export.png'));
  });

  testWidgets('rules', (tester) async {
    SharedPreferences.setMockInitialValues({
      'eryue_category_rules_preset_seeded_v1': true,
      'eryue_category_rules_v1': jsonEncode([
        {'id': 'r1', 'keyword': '沙县', 'categoryId': 'c3', 'type': 'EXPENSE', 'createdAtMs': 1},
        {'id': 'r2', 'keyword': '滴滴', 'categoryId': 'c1', 'type': 'EXPENSE', 'createdAtMs': 2},
        {'id': 'r3', 'keyword': '电影院', 'categoryId': 'c5', 'type': 'EXPENSE', 'createdAtMs': 3},
      ]),
    });
    await _pumpPage(tester, const CategoryRulesPage());
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(CategoryRulesPage), matchesGoldenFile('goldens/rules.png'));
    _resetPrefs();
  });

  testWidgets('recurring', (tester) async {
    SharedPreferences.setMockInitialValues({
      'eryue_recurring_rules_v1': jsonEncode([
        {
          'id': 'r1',
          'name': '房租',
          'type': 'EXPENSE',
          'amountCents': 250000,
          'accountId': 'a4',
          'categoryId': 'c6',
          'note': '每月房租',
          'merchant': '房东',
          'frequency': 'MONTHLY',
          'interval': 1,
          'startDate': '2027-01-05',
          'nextDate': '2027-01-05',
          'enabled': true,
          'createdAtMs': 1,
        },
        {
          'id': 'r2',
          'name': '视频会员',
          'type': 'EXPENSE',
          'amountCents': 2500,
          'accountId': 'a2',
          'categoryId': 'c5',
          'note': '',
          'merchant': '视频会员',
          'frequency': 'MONTHLY',
          'interval': 1,
          'startDate': '2027-01-15',
          'nextDate': '2027-01-15',
          'enabled': true,
          'createdAtMs': 2,
        },
        {
          'id': 'r3',
          'name': '生活费',
          'type': 'INCOME',
          'amountCents': 200000,
          'accountId': 'a4',
          'categoryId': 'c7',
          'note': '',
          'merchant': '家里',
          'frequency': 'MONTHLY',
          'interval': 1,
          'startDate': '2026-12-01',
          'nextDate': '2027-01-01',
          'enabled': true,
          'createdAtMs': 3,
        },
      ]),
    });
    await _pumpPage(tester, const RecurringPage());
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(find.byType(RecurringPage), matchesGoldenFile('goldens/recurring.png'));
    _resetPrefs();
  });

  testWidgets('bill-import', (tester) async {
    _resetPrefs();
    await _pumpPage(tester, const BillImportPage(initialText: _wechatPreview));
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(find.byType(BillImportPage), matchesGoldenFile('goldens/bill_import.png'));
    _resetPrefs();
  });

  testWidgets('calendar', (tester) async {
    await _pumpPage(tester, CalendarPage(initialMonth: _month, today: DateTime(2027, 1, 1)));
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(CalendarPage), matchesGoldenFile('goldens/calendar.png'));
  });

  testWidgets('assets', (tester) async {
    await _pumpPage(tester, const AssetsPage(initialMonth: _month), data: _p2Sample);
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(AssetsPage), matchesGoldenFile('goldens/assets.png'));
  });

  testWidgets('receipt-month', (tester) async {
    await _pumpPage(tester, const ReceiptPage(initialMonth: _month), height: 3000);
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(find.byType(ReceiptPage), matchesGoldenFile('goldens/receipt_month.png'));
  });

  testWidgets('receipt-year', (tester) async {
    await _pumpPage(tester, const ReceiptPage(initialMonth: _month), height: 3320);
    await tester.tap(find.text('年度总结'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(ReceiptPage), matchesGoldenFile('goldens/receipt_year.png'));
  });

  testWidgets('reimbursements', (tester) async {
    await _pumpPage(tester, const ReimbursementsPage(), data: _p2Sample, height: 1900);
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(ReimbursementsPage), matchesGoldenFile('goldens/reimbursements.png'));
  });

  testWidgets('asset-flow', (tester) async {
    await _pumpPage(tester, const AssetFlowPage(), data: _p2Sample, height: 1900);
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(AssetFlowPage), matchesGoldenFile('goldens/asset_flow.png'));
  });

  testWidgets('record-reimburse', (tester) async {
    final tx = _p2Sample.transactions.firstWhere((t) => t.id == 't10');
    await _pumpPage(tester, RecordPage(initialTx: tx), data: _p2Sample, height: 1900);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.drag(find.byType(ListView), const Offset(0, -720));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await expectLater(find.byType(RecordPage), matchesGoldenFile('goldens/record_reimburse.png'));
  });

  testWidgets('budget-suggest', (tester) async {
    await _pumpPage(tester, const BudgetSuggestPage(initialMonth: _month), data: _historySample);
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(BudgetSuggestPage), matchesGoldenFile('goldens/budget_suggest.png'));
  });

  testWidgets('budget-wizard-flow', (tester) async {
    _resetPrefs();
    await _pumpPage(tester, const BudgetSuggestPage(initialMonth: '2027-01'), data: _historySample);
    await tester.tap(find.text('生成推荐预算'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('下一步：预览'), findsOneWidget);
    await expectLater(find.byType(BudgetSuggestPage), matchesGoldenFile('goldens/budget_adjust.png'));
    final nextButton = tester.widget<FilledButton>(
      find.ancestor(of: find.text('下一步：预览'), matching: find.byType(FilledButton)).first,
    );
    nextButton.onPressed!.call();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.textContaining('预算确认'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(find.textContaining('确认应用'), findsOneWidget);
    await expectLater(find.byType(BudgetSuggestPage), matchesGoldenFile('goldens/budget_preview.png'));
    _resetPrefs();
  });

  testWidgets('savings', (tester) async {
    SharedPreferences.setMockInitialValues({
      'eryue_savings_plans_v1': jsonEncode([
        {
          'id': 'p1',
          'name': '旅行基金',
          'targetCents': 300000,
          'savedCents': 128000,
          'deadline': '2027-06-30',
          'createdAt': '2026-12-01',
          'cadence': 'WEEKLY',
          'periodAmountCents': 10000,
          'durationPeriods': 12,
          'remindWeekday': 4,
          'remindTime': '08:30',
        },
        {
          'id': 'p2',
          'name': '新耳机',
          'targetCents': 89900,
          'savedCents': 89900,
          'deadline': '2027-01-10',
          'createdAt': '2026-11-10',
        },
        {
          'id': 'p3',
          'name': '应急金',
          'targetCents': 100000,
          'savedCents': 20000,
          'createdAt': '2027-01-20',
        },
      ]),
    });
    await _pumpPage(tester, SavingsPlanPage(today: DateTime(2027, 1, 1)));
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(find.byType(SavingsPlanPage), matchesGoldenFile('goldens/savings.png'));
    _resetPrefs();
  });

  testWidgets('health-v2', (tester) async {
    await _pumpPage(
      tester,
      Scaffold(
        appBar: AppBar(title: const Text('财务健康')),
        body: HealthV2View(data: _healthV2Sample, onAction: (_) {}),
      ),
    );
    await expectLater(find.byType(HealthV2View), matchesGoldenFile('goldens/health_v2.png'));
  });

  testWidgets('followups', (tester) async {
    await _pumpPage(
      tester,
      const FollowupsPage(),
      overrides: [followupsProvider.overrideWith((ref) async => _followupSample)],
    );
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(find.byType(FollowupsPage), matchesGoldenFile('goldens/followups.png'));
  });

  testWidgets('ai-memory', (tester) async {
    await _pumpPage(
      tester,
      const AiMemoryPage(),
      overrides: [aiMemoriesProvider.overrideWith((ref) async => _memorySample)],
    );
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(find.byType(AiMemoryPage), matchesGoldenFile('goldens/ai_memory.png'));
  });

  testWidgets('update-dialog', (tester) async {
    await _pumpPage(
      tester,
      const Scaffold(
        body: Center(
          child: UpdateDialog(
            info: UpdateInfo(
              versionCode: 6,
              versionName: '1.4.0',
              tag: 'app-v1.4.0',
              asset: 'eryue-accounting.apk',
              notes: '新增应用内自动更新：打开 App 自动检查新版本，弹窗内下载并校验安装包，支持断线重试与安装权限引导。',
              size: 81447449,
            ),
            currentVersionName: '1.3.1',
            currentVersionCode: 5,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(find.byType(UpdateDialog), matchesGoldenFile('goldens/update_dialog.png'));
  });
}

const _healthV2Sample = HealthV2Data(
  month: '2026-12',
  status: 'OK',
  score: 78,
  grade: 'B',
  gradeLabel: '稳健',
  warning: false,
  formulaVersion: 'fhs-v2',
  unlockedDimensions: 4,
  totalDimensions: 5,
  unlockText: '已解锁 4/5 维 · 补齐「历史支出」即满格',
  weekStart: '2027-01-28',
  weekEnd: '2027-01-03',
  dimensions: [
    HealthV2Dimension(key: 'SAVINGS', label: '储蓄力', weight: 30, available: true, score: 92.0, displayValue: '27.6%', target: '≥ 30%', explanation: '本月收入 5000 元，存下 1380 元。'),
    HealthV2Dimension(key: 'BUDGET', label: '预算纪律', weight: 20, available: true, score: 88.0, displayValue: '82.4%', target: '≤ 80%', explanation: '总预算 5000 元，已用 4120 元。'),
    HealthV2Dimension(key: 'EMERGENCY', label: '应急储备', weight: 20, available: false, score: null, displayValue: '缺少历史支出', target: '6 个月', explanation: '近 3 个月还没有足够的支出记录。'),
    HealthV2Dimension(key: 'PACE', label: '消费节奏', weight: 15, available: true, score: 71.0, displayValue: '1.08 倍', target: '≤ 1.0 倍', explanation: '本月支出是近 3 个月月均的 1.08 倍。'),
    HealthV2Dimension(key: 'GOALS', label: '目标进度', weight: 15, available: true, score: 55.0, displayValue: '55%', target: '完成目标', explanation: '2 个攒钱计划，平均进度 55%，已完成 0 个。'),
  ],
  actions: [
    HealthV2Action(kind: 'SET_BUDGET', title: '把预算拉回安全线', detail: '预算使用控制在 80% 以内，预算纪律这一项就能拿满分。', action: 'OPEN_BUDGET', label: '去设预算', priority: 'HIGH'),
    HealthV2Action(kind: 'CONTRIBUTE_GOAL', title: '给攒钱目标加一笔', detail: '每次存一点，进度会更有反馈，目标维度也能继续涨分。', action: 'OPEN_SAVINGS', label: '去存一笔', priority: 'NORMAL'),
    HealthV2Action(kind: 'SLOW_DOWN', title: '放慢这个月的消费节奏', detail: '本月支出已是近 3 月均值的 1.08 倍，先缓一缓非必要开销。', action: 'OPEN_STATS', label: '看支出排行', priority: 'NORMAL'),
  ],
  trend: [
    HealthV2TrendPoint(weekStart: '2026-11-30', score: 74, grade: 'B'),
    HealthV2TrendPoint(weekStart: '2026-12-07', score: 76, grade: 'B'),
    HealthV2TrendPoint(weekStart: '2026-12-14', score: 72, grade: 'B'),
    HealthV2TrendPoint(weekStart: '2026-12-21', score: 75, grade: 'B'),
    HealthV2TrendPoint(weekStart: '2027-01-28', score: 78, grade: 'B'),
  ],
);

const _followupSample = [
  FollowupItem(id: 'f1', kind: 'BUDGET_GUARD', title: '总预算已用 90%', body: '已花 ¥90.00，还剩 ¥10.00，后面每一笔都算在预算里。', priority: 'HIGH', action: 'OPEN_BUDGET', actionData: {}, status: 'OPEN'),
  FollowupItem(id: 'f2', kind: 'SAVINGS_DEADLINE', title: '「新耳机」还有 3 天到期', body: '目标 ¥1000.00，已存 ¥200.00，还差 ¥800.00。', priority: 'NORMAL', action: 'OPEN_SAVINGS', actionData: {}, status: 'OPEN'),
  FollowupItem(id: 'f3', kind: 'NO_SAVINGS_PLAN', title: '这个月有结余，给它找个去处', body: '本月结余 ¥1200.00，新建一个攒钱计划会更有动力。', priority: 'LOW', action: 'OPEN_SAVINGS', actionData: {}, status: 'OPEN'),
];

const _memorySample = [
  AiMemoryItem(id: 'm1', content: '每月生活费 2000 元，月中到账', kind: 'FACT', source: 'USER', enabled: true, createdAt: '2026-12-31T10:00:00'),
  AiMemoryItem(id: 'm2', content: '我习惯用支付宝付日常开销', kind: 'HABIT', source: 'AUTO', enabled: true, createdAt: '2026-12-31T10:05:00'),
  AiMemoryItem(id: 'm3', content: '想在今年攒够旅行基金', kind: 'GOAL', source: 'USER', enabled: true, createdAt: '2026-12-31T10:06:00'),
  AiMemoryItem(id: 'm4', content: '不喜欢记账时被频繁提醒', kind: 'PREFERENCE', source: 'AUTO', enabled: false, createdAt: '2026-12-31T10:07:00'),
];
