import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/data/mock_repository.dart';
import 'package:mobile/screens/shell_page.dart';
import 'package:mobile/screens/view_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('下属动态不显示问题红色提醒角标', (tester) async {
    final app = AppState();
    await tester.runAsync(() => app.login('leader', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pump();
    expect(find.byKey(const Key('company_tab_2')), findsOneWidget);
    expect(find.byKey(const Key('team_tab_issue_badge')), findsNothing);
    expect(find.byKey(const Key('team_tab_issue_unavailable')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('普通员工看不到下属动态问题角标', (tester) async {
    final app = AppState();
    await tester.runAsync(() => app.login('demo001', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pump();
    expect(find.byKey(const Key('team_tab_issue_badge')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('底部导航不显示问题或任务角标', (tester) async {
    final app = AppState();
    await tester
        .runAsync(() => app.login('leader', MockRepository.demoPassword));
    await tester.pumpWidget(MaterialApp(home: ShellPage(app: app)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('main_view_issue_badge')), findsNothing);
    expect(find.byKey(const Key('main_view_task_badge')), findsNothing);
    await tester.tap(find.byKey(const Key('nav_1')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('team_tab_issue_badge')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
