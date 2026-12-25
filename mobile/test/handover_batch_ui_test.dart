import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/data/mock_repository.dart';
import 'package:mobile/screens/task_handover_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('同一离职员工的全部未完成工作只选择一名接手人', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState();
    addTearDown(app.dispose);
    final repo = app.repo as MockRepository;
    repo.disabledUserIds.add(12);

    // MockRepository 使用真实 Future.delayed；在 testWidgets 中通过 runAsync 等待。
    await tester
        .runAsync(() => app.login('leader', MockRepository.demoPassword));
    final pending = (await tester.runAsync(() => repo.taskHandovers()))!;
    final employeeItems = pending.where((h) => h.originalUserId == 12).toList();
    expect(employeeItems.length, greaterThan(1));
    expect(employeeItems.every((h) => h.pending), isTrue);

    Future<void> settle() async {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 5),
      );
    }

    await tester.pumpWidget(MaterialApp(
      home: TaskHandoverInboxPage(app: app, formerUserId: 12),
    ));
    await settle();
    final employeeCard = find.byKey(const Key('handover_employee_12'));
    await tester.ensureVisible(employeeCard);
    await tester.tap(employeeCard);
    await settle();

    final detail = find.byType(TaskHandoverBatchDetailPage);
    expect(detail, findsOneWidget);
    expect(find.text('统一接手人（在职员工）'), findsOneWidget);

    final list = find.descendant(of: detail, matching: find.byType(ListView));
    final scrollable = find
        .descendant(
          of: list,
          matching: find.byType(Scrollable),
        )
        .first;
    Future<void> reveal(Finder target) async {
      await tester.scrollUntilVisible(
        target,
        160,
        scrollable: scrollable,
        maxScrolls: 24,
      );
      await tester.ensureVisible(target);
      await settle();
      expect(target, findsOneWidget);
    }

    final selector = find.byKey(const Key('handover_successor_select'));
    await reveal(selector);
    await tester.tap(selector);
    await settle();
    await tester.tap(find.text('陈星禾').last);
    await settle();

    final note = find.byKey(const Key('handover_note'));
    await reveal(note);
    await tester.enterText(note, '统一承接接口联调、用例评审及回归测试');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();

    final submit = find.text('将 ${employeeItems.length} 项工作统一交接');
    await reveal(submit);
    await tester.tap(submit);
    await settle();
    expect(find.text('确认统一交接？'), findsOneWidget);
    await tester.tap(find.text('确认交接'));
    await settle();
    expect(detail, findsNothing);

    final after = (await tester.runAsync(() => repo.taskHandovers()))!;
    final transferred = after.where((h) => h.originalUserId == 12).toList();
    expect(transferred.length, employeeItems.length);
    expect(
      transferred.map((h) => h.id).toSet(),
      employeeItems.map((h) => h.id).toSet(),
    );
    expect(transferred.every((h) => !h.pending), isTrue);
    expect(transferred.map((h) => h.newAssigneeId).toSet(), {13});
    expect(transferred.every((h) => h.newAssignmentId != null), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  });
}
