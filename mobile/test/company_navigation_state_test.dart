import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/screens/crm_customers_page.dart';
import 'package:mobile/screens/shell_page.dart';
import 'package:mobile/screens/view_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('离开公司再返回时保留顶部频道选择和横向滚动位置',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);

    final app = AppState();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.login('founder', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ShellPage(app: app)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nav_1')));
    await tester.pumpAndSettle();

    final tabsScroll = find.byKey(const Key('company_tabs_scroll'));
    final scrollRect = tester.getRect(tabsScroll);
    await tester.dragFrom(
      Offset(scrollRect.right - 16, scrollRect.center.dy),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();

    final crmTab = find.byKey(const Key('company_tab_4'));
    await tester.ensureVisible(crmTab);
    await tester.pumpAndSettle();
    await tester.tap(crmTab);
    await tester.pumpAndSettle();

    expect(find.byType(CrmCustomersPage), findsOneWidget);
    final selectedTab = find.byKey(const Key('company_tab_semantics_4'));
    expect(
      tester.getSemantics(selectedTab).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );
    final beforeOffset =
        tester.widget<SingleChildScrollView>(tabsScroll).controller!.offset;
    expect(beforeOffset, greaterThan(0));

    // Switching to another bottom-level section must not dispose ViewPage.
    await tester.tap(find.byKey(const Key('nav_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav_1')));
    await tester.pumpAndSettle();

    expect(find.byType(ViewPage), findsOneWidget);
    expect(find.byType(CrmCustomersPage), findsOneWidget);
    expect(
      tester.getSemantics(selectedTab).hasFlag(SemanticsFlag.isSelected),
      isTrue,
    );
    final afterOffset =
        tester.widget<SingleChildScrollView>(tabsScroll).controller!.offset;
    expect(afterOffset, closeTo(beforeOffset, 1));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('公司内部切换频道后保留客户 CRM 的筛选状态',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.login('founder', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pumpAndSettle();

    final crmTab = find.byKey(const Key('company_tab_4'));
    await tester.ensureVisible(crmTab);
    await tester.pumpAndSettle();
    await tester.tap(crmTab);
    await tester.pumpAndSettle();

    final enterpriseFilter = find.widgetWithText(ChoiceChip, '企业客户');
    expect(enterpriseFilter, findsOneWidget);
    await tester.ensureVisible(enterpriseFilter);
    await tester.pumpAndSettle();
    await tester.tap(enterpriseFilter);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(enterpriseFilter).selected, isTrue);

    final statsTab = find.byKey(const Key('company_tab_3'));
    await tester.ensureVisible(statsTab);
    await tester.pumpAndSettle();
    await tester.tap(statsTab);
    await tester.pumpAndSettle();
    await tester.tap(crmTab);
    await tester.pumpAndSettle();

    expect(find.byType(CrmCustomersPage), findsOneWidget);
    expect(tester.widget<ChoiceChip>(enterpriseFilter).selected, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
