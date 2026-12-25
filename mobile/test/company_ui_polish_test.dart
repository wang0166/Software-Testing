import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/screens/view_page.dart';
import 'package:mobile/screens/crm_customers_page.dart';
import 'package:mobile/screens/employee_archive_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('公司入口单行横向滚动，并显示后续入口提示', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.login('founder', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pump();

    final first = find.byKey(const Key('company_tab_0'));
    for (var i = 0; i < 6; i++) {
      final tab = find.byKey(ValueKey('company_tab_$i'));
      expect(tab, findsOneWidget);
      expect(
          tester.getTopLeft(tab).dy, closeTo(tester.getTopLeft(first).dy, 1));
    }
    expect(find.byKey(const Key('company_tabs_more_hint')), findsOneWidget);

    final tabsScroll = find.byKey(const Key('company_tabs_scroll'));
    final scrollRect = tester.getRect(tabsScroll);
    await tester.dragFrom(
      Offset(scrollRect.right - 20, scrollRect.center.dy),
      const Offset(-360, 0),
    );
    await tester.pumpAndSettle();

    final crmTab = find.byKey(const Key('company_tab_4'));
    await tester.ensureVisible(crmTab);
    await tester.pumpAndSettle();
    await tester.tap(crmTab);
    await tester.pumpAndSettle();
    expect(find.byType(CrmCustomersPage), findsOneWidget);

    final archiveTab = find.byKey(const Key('company_tab_5'));
    await tester.ensureVisible(archiveTab);
    await tester.pumpAndSettle();
    await tester.tap(archiveTab);
    await tester.pumpAndSettle();
    expect(find.byType(EmployeeArchivePage), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('任务清单不再提供单独的交接筛选入口', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.login('leader', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('company_tab_1')));
    await tester.pump();
    expect(find.byKey(const Key('task_handover_filter')), findsNothing);
    expect(find.text('交接状态'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
