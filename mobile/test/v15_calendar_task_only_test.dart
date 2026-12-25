import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/screens/view_page.dart';
import 'package:mobile/screens/dispatch_page.dart';
import 'package:mobile/core/models.dart';
import 'package:mobile/screens/crm_customers_page.dart';
import 'package:mobile/screens/employee_archive_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('默认日历只展示任务，不出现日志状态或日志统计', (tester) async {
    final app = AppState();
    await tester.runAsync(() => app.login('demo001', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pumpAndSettle();

    expect(find.text('日历视图'), findsWidgets);
    expect(find.text('有日志'), findsNothing);
    expect(find.text('工作日志'), findsNothing);
    expect(find.textContaining('日志'), findsNothing);
    expect(find.byKey(const Key('view_create_task')), findsOneWidget);
  });

  testWidgets('任务创建入口在日历与任务清单上始终可见且不重复', (tester) async {
    final app = AppState();
    await tester.runAsync(() => app.login('demo001', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pumpAndSettle();

    expect(find.text('创建任务'), findsOneWidget);
    await tester.tap(find.text('任务清单'));
    await tester.pumpAndSettle();
    expect(find.text('创建任务'), findsOneWidget);
    expect(find.byKey(const Key('view_create_task')), findsOneWidget);

    await tester.tap(find.byKey(const Key('view_create_task')));
    await tester.pumpAndSettle();
    expect(find.byType(DispatchPage), findsOneWidget);
    expect(find.text('创建派发任务'), findsOneWidget);
    expect(find.text('任务派发申请'), findsNothing);
    expect(find.text('任务标题'), findsOneWidget);
  });

  testWidgets('手机宽度下派发任务页面可打开', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final app = AppState();
    await tester.runAsync(() => app.login('demo001', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('view_create_task')));
    await tester.pumpAndSettle();
    expect(find.byType(DispatchPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('其他类型的派发申请可以打开编辑界面', (tester) async {
    final app = AppState();
    await tester.runAsync(() => app.login('demo001', 'demo123456'));
    const issued = IssuedTask(
      id: 1,
      name: '其他任务',
      details: '说明',
      startDate: '2026-12-04T09:00:00',
      deadline: '2026-12-05T09:00:00',
      taskType: 'OTHER',
      recordType: 'CREATE_REQUEST',
    );
    await tester.pumpWidget(
      MaterialApp(home: DispatchPage(app: app, editing: issued)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DispatchPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('客户CRM和人员档案不显示创建任务入口', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.login('founder', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pumpAndSettle();

    final crm = find.byKey(const ValueKey('company_tab_4'));
    await tester.ensureVisible(crm);
    await tester.pumpAndSettle();
    await tester.tap(crm);
    await tester.pumpAndSettle();
    expect(find.byType(CrmCustomersPage), findsOneWidget);
    expect(find.byKey(const Key('view_create_task')), findsNothing);
    expect(find.text('创建任务'), findsNothing);

    final employees = find.byKey(const ValueKey('company_tab_5'));
    await tester.ensureVisible(employees);
    await tester.pumpAndSettle();
    await tester.tap(employees);
    await tester.pumpAndSettle();
    expect(find.byType(EmployeeArchivePage), findsOneWidget);
    expect(find.byKey(const Key('view_create_task')), findsNothing);
    expect(find.text('创建任务'), findsNothing);

    final tasks = find.byKey(const ValueKey('company_tab_1'));
    await tester.ensureVisible(tasks);
    await tester.pumpAndSettle();
    await tester.tap(tasks);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('view_create_task')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
