import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/core/models.dart';
import 'package:mobile/crm/crm_gateway.dart';
import 'package:mobile/crm/crm_models.dart';
import 'package:mobile/data/repository.dart';
import 'package:mobile/screens/crm_customer_detail_page.dart';
import 'package:mobile/screens/crm_customers_page.dart';
import 'package:mobile/screens/crm_follow_up_reminders_page.dart';

const founder =
    UserProfile(id: 1, username: 'founder', name: '创始人', role: 'FOUNDER');

class ReminderApp extends Fake implements AppState {
  ReminderApp(this.crmGateway);

  @override
  final CrmGateway crmGateway;
  @override
  UserProfile? user = founder;
}

class ReminderGateway extends DemoCrmGateway {
  int loads = 0;
  int opens = 0;
  final pending = Completer<void>();

  @override
  Future<List<CrmFollowUpReminder>> followUpReminders(UserProfile user) async {
    loads++;
    return [
      for (final offset in [-1, 0, 3])
        CrmFollowUpReminder(
          activityId: 'activity-$offset',
          customerId: 'C-003',
          customerName: '客户$offset',
          title: '回访计划',
          dueDate: chinaNow
              .add(Duration(days: offset))
              .toIso8601String()
              .split('T')
              .first,
        ),
    ];
  }

  @override
  Future<CrmCustomer> customerById(UserProfile user, String customerId) async {
    opens++;
    await pending.future;
    return super.customerById(user, customerId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues(
      {'pandora_access_token': 'fixture'}));

  test('直接按提醒中的客户编号获取详情，不依赖关键词搜索顺序', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/crm/customers/17');
      expect(request.url.hasQuery, isFalse);
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {'id': 17, 'name': '同名客户', 'businessCreditCode': 'private'}
          })),
          200);
    });
    addTearDown(client.close);
    final gateway =
        ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
    const employee =
        UserProfile(id: 12, username: 'staff', name: '员工', role: 'EMPLOYEE');
    final customer = await gateway.customerById(employee, '17');
    expect(customer.id, '17');
    expect(customer.name, '同名客户');
    expect(customer.businessCreditCode, isEmpty);
  });

  test('档案不存在、权限被收回或返回错误客户时拒绝跳转', () async {
    for (final status in [403, 404, 200]) {
      final client = MockClient((_) async =>
          http.Response('{"code":0,"data":{"id":18,"name":"other"}}', status));
      addTearDown(client.close);
      final gateway =
          ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
      await expectLater(
          gateway.customerById(founder, '17'),
          throwsA(isA<AppFailure>().having((error) => error.message, 'message',
              contains({403: '权限', 404: '客户不存在', 200: '不符'}[status]!))));
    }
  });

  testWidgets('从客户 CRM 打开三个分组的提醒，连续点击只打开一次，返回保留分组并更新计数', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final gateway = ReminderGateway();
    final app = ReminderApp(gateway);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: CrmCustomersPage(app: app))));
    await tester.pumpAndSettle();
    final entry = find.byKey(const Key('crm_followup_reminders'));
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    for (final group in {'逾期': -1, '今日': 0, '即将到期': 3}.entries) {
      await tester.tap(find.widgetWithText(Tab, group.key));
      await tester.pumpAndSettle();
      final row = find.text('客户${group.value}');
      final previousOpens = gateway.opens;
      await tester.tap(row);
      if (!gateway.pending.isCompleted) {
        await tester.pump();
        await tester.tap(row);
        gateway.pending.complete();
      }
      await tester.pumpAndSettle();
      expect(gateway.opens, previousOpens + 1);
      expect(
          tester
              .widget<CrmCustomerDetailPage>(find.byType(CrmCustomerDetailPage))
              .customer
              .id,
          'C-003');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
    }
    final beforeReturn = gateway.loads;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(gateway.loads, beforeReturn + 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情加载失败后保留提醒并可再次点击', (tester) async {
    final gateway = ReminderGateway();
    final app = ReminderApp(gateway);
    await tester
        .pumpWidget(MaterialApp(home: CrmFollowUpRemindersPage(app: app)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('客户-1'));
    gateway.pending.completeError(const AppFailure('客户不存在或已无权查看'));
    await tester.pumpAndSettle();
    expect(find.textContaining('无法打开客户档案'), findsOneWidget);
    expect(find.byType(CrmCustomerDetailPage), findsNothing);
    await tester.tap(find.text('客户-1'));
    await tester.pumpAndSettle();
    expect(gateway.opens, 2);
  });
}
