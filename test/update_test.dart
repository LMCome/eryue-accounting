import 'package:eryue_accounting/core/app_updater.dart';
import 'package:eryue_accounting/core/theme.dart';
import 'package:eryue_accounting/features/update/update_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('UpdateInfo parses update.json and builds mirror urls', () {
    final info = UpdateInfo.fromJson({
      'versionCode': 6,
      'versionName': '1.4.0',
      'tag': 'app-v1.4.0',
      'asset': 'eryue-accounting-arm64-v8a.apk',
      'notes': '新增应用内自动更新',
      'sha256': 'A' * 64,
      'size': 123456,
    });
    expect(info, isNotNull);
    expect(info!.versionCode, 6);
    expect(info.versionName, '1.4.0');
    expect(info.sha256, 'a' * 64);
    expect(info.downloadUrls, contains('https://gh-proxy.com/https://github.com/LMCome/eryue-accounting/releases/download/app-v1.4.0/eryue-accounting-arm64-v8a.apk'));
    expect(info.downloadUrls, contains('https://ghproxy.net/https://github.com/LMCome/eryue-accounting/releases/download/app-v1.4.0/eryue-accounting-arm64-v8a.apk'));
    expect(info.downloadUrls.any((u) => u.startsWith('https://github.com/')), isTrue);
  });

  test('UpdateInfo rejects invalid payloads and drops malformed sha', () {
    expect(UpdateInfo.fromJson({'versionCode': 0, 'versionName': '1.0', 'tag': 't', 'asset': 'a'}), isNull);
    expect(UpdateInfo.fromJson('bad'), isNull);
    final info = UpdateInfo.fromJson({
      'versionCode': 7,
      'versionName': '1.4.1',
      'tag': 'app-v1.4.1',
      'asset': 'x.apk',
      'notes': '',
      'sha256': 'not-a-sha',
      'size': -1,
    });
    expect(info, isNotNull);
    expect(info!.sha256, isEmpty);
    expect(info.size, 0);
  });

  testWidgets('UpdateDialog shows forced update info with single primary button', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const info = UpdateInfo(
      versionCode: 6,
      versionName: '1.4.0',
      tag: 'app-v1.4.0',
      asset: 'eryue-accounting-arm64-v8a.apk',
      notes: '新增应用内自动更新',
      size: 26 * 1024 * 1024,
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(
        body: Center(
          child: UpdateDialog(info: info, currentVersionName: '1.3.1', currentVersionCode: 5),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('新增应用内自动更新'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);
    expect(find.text('强制更新'), findsOneWidget);
  });
}
