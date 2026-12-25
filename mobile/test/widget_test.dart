import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/main.dart';
import 'package:mobile/screens/login_page.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('启动后显示潘多拉登录页', (tester) async {
    await tester.pumpWidget(const PandoraApp());
    await tester.pumpAndSettle();
    // 验证实际登录页面和关键交互，而不是依赖装饰性品牌文字。
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text('忘记密码？'), findsOneWidget);
    expect(find.byKey(const Key('login_username')), findsOneWidget);
    expect(find.byKey(const Key('login_password')), findsOneWidget);
  });

  testWidgets('空账号显示表单校验', (tester) async {
    await tester.pumpWidget(const PandoraApp());
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('login_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login_button')));
    await tester.pump();
    expect(find.text('请填写账号'), findsOneWidget);
  });

  testWidgets('演示账号登录后显示工作空间', (tester) async {
    await tester.pumpWidget(const PandoraApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('login_username')), 'demo001');
    await tester.enterText(
        find.byKey(const Key('login_password')), 'demo123456');
    await tester.ensureVisible(
      find.byKey(const Key('login_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login_button')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('事件纪'), findsOneWidget);
    expect(find.text('首页'), findsWidgets);
    expect(find.text('公司'), findsOneWidget);
    expect(find.text('日志'), findsOneWidget);
    expect(find.text('AI地图'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.byKey(const Key('login_username')), findsNothing);
  });
}
