import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/data/mock_repository.dart';
import 'package:mobile/screens/view_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('演示数据不再自动插入只为点亮红点的虚构异常任务', () async {
    final repo = MockRepository();
    await repo.login('demo002', MockRepository.demoPassword);
    final tasks = await repo.tasks(personal: false);
    expect(tasks.any((task) => task.id == 399 || task.name.contains('演示异常')),
        isFalse);

    await repo.login('leader', MockRepository.demoPassword);
    final rows = await repo.subordinatesTaskOverview();
    final member = rows.firstWhere((row) => row.userId == 13);
    expect(member.tasks.any((task) => task.id == 399), isFalse);
  });

  test('真实受阻任务仍保留状态数据，但不再作为未读红点提醒', () async {
    final repo = MockRepository();
    await repo.login('demo001', MockRepository.demoPassword);
    final task =
        (await repo.tasks(personal: false)).firstWhere((t) => t.id == 310);
    await repo.updateTaskProgress(task,
        status: 'BLOCKED', percent: 65, note: '接口返回 403，请上级协助');
    await repo.login('leader', MockRepository.demoPassword);
    final member = (await repo.subordinatesTaskOverview())
        .firstWhere((row) => row.userId == 12);
    expect(member.visibleIssueCount, greaterThan(0));
    expect(member.tasks.firstWhere((t) => t.id == 310).status, 'BLOCKED');
  });

  testWidgets('下属动态不再渲染问题数量或接口告警红点', (tester) async {
    final app = AppState();
    await tester.runAsync(() => app.login('founder', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: ViewPage(app: app)));
    await tester.pump();
    expect(find.byKey(const Key('team_tab_issue_unavailable')), findsNothing);
    expect(find.byKey(const Key('team_tab_issue_badge')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
