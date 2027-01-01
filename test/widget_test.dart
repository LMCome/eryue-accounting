import 'package:eryue_accounting/core/theme.dart';
import 'package:eryue_accounting/core/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('AmountText 渲染人民币金额', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Center(child: AmountText(12345)),
        ),
      ),
    );
    expect(find.text('¥123.45'), findsOneWidget);
  });

  testWidgets('AmountText 带符号时只显示一个正负号', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Column(
            children: [
              AmountText(1200, showSign: true),
              AmountText(-1200, showSign: true),
            ],
          ),
        ),
      ),
    );
    expect(find.text('+¥12'), findsOneWidget);
    expect(find.text('-¥12'), findsOneWidget);
    expect(find.text('++¥12'), findsNothing);
  });

  testWidgets('ThemeData 使用蓝白背景与蓝色主色', (WidgetTester tester) async {
    final theme = AppTheme.light();
    expect(theme.scaffoldBackgroundColor, AppColors.paper);
    expect(theme.colorScheme.primary, AppColors.blue);
  });
}
