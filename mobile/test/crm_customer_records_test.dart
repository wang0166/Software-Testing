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
import 'package:mobile/screens/crm_customer_detail_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _founder =
    UserProfile(id: 1, username: 'founder', name: '负责人', role: 'FOUNDER');
const _staff = UserProfile(
    id: 12,
    username: 'demo001',
    name: '员工',
    role: 'EMPLOYEE',
    departmentId: 3,
    teamId: 8);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('服务申请、操作记录按客户隔离，来源真实且历史不向普通员工开放', () async {
    final gateway = DemoCrmGateway(clock: () => DateTime(2026, 12, 10));
    final request = await gateway.submitServiceRequest(
        _staff, 'C-003', 'REDEMPTION_REVERSAL', 'BR-02', '登记场次有误');
    expect(request.status, 'PENDING');
    expect(request.source, 'DEMO');
    expect((await gateway.serviceRequests(_founder, 'C-003')).single.id,
        request.id);
    expect(await gateway.serviceRequests(_founder, 'C-001'), isEmpty);
    final audit = (await gateway.audit(_founder, 'C-003')).single;
    expect(audit.action, '核销纠错申请');
    expect(audit.source, 'DEMO');
    expect(await gateway.audit(_founder, 'C-001'), isEmpty);
    await expectLater(
        gateway.audit(_staff, 'C-003'), throwsA(isA<Exception>()));
    await expectLater(
        gateway.serviceRequests(_staff, 'C-001'), throwsA(isA<Exception>()));
  });

  test('来源和审核字段兼容旧接口；缺少记录列表不能冒充空记录', () async {
    FlutterSecureStorage.setMockInitialValues(
        {'pandora_access_token': 'test-token'});
    dynamic payload = {
      'items': [
        {
          'action': '编辑档案',
          'operatorName': '管理员',
          'createdAt': '2026-12-10',
          'summary': '更新资料',
          'source': 'ADMIN_WEB'
        },
        {
          'action': '权益核销',
          'operatorName': '员工',
          'createdAt': '2026-12-10',
          'summary': '登记使用',
          'source': 'MOBILE'
        },
        {
          'action': '历史记录',
          'operatorName': '员工',
          'createdAt': '2026-12-09',
          'summary': '旧接口'
        },
      ]
    };
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      expect(request.url.queryParameters['size'], '20');
      return http.Response.bytes(
        utf8.encode(jsonEncode({'code': 0, 'data': payload})),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    addTearDown(client.close);
    final gateway =
        ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
    final audit = await gateway.audit(_founder, 'C-003');
    expect(audit.map((e) => crmRecordSourceLabel(e.source)).toList(),
        ['管理端', '移动端', '来源未提供']);
    expect(audit.first.action, '编辑档案');
    expect(audit.first.operatorName, '管理员');
    expect(audit.first.summary, '更新资料');
    payload = {
      'items': [
        {
          'id': 'REQ-1',
          'type': 'TICKET_RENEWAL',
          'status': 'APPROVED',
          'source': 'ADMIN_WEB',
          'reviewerName': '审核人甲',
          'reviewedAt': '2026-12-10',
          'reviewNote': '同意续期'
        },
      ]
    };
    final request = (await gateway.serviceRequests(_founder, 'C-003')).single;
    expect(request.reviewerName, '审核人甲');
    expect(request.reviewNote, '同意续期');
    expect(request.status, 'APPROVED');
    expect(paths, [
      '/api/crm/customers/C-003/audit',
      '/api/crm/customers/C-003/service-requests'
    ]);
    payload = {'items': []};
    expect(await gateway.audit(_founder, 'C-003'), isEmpty);
    payload = {'total': 1};
    await expectLater(
        gateway.audit(_founder, 'C-003'), throwsA(isA<Exception>()));
    await expectLater(
        gateway.serviceRequests(_founder, 'C-003'), throwsA(isA<Exception>()));
  });

  testWidgets('客户详情保留操作记录，移除服务申请及权益写入入口', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState()..user = _founder;
    addTearDown(app.dispose);
    final customer = (await app.crmGateway.customers(_founder, search: 'C-003'))
        .items
        .single;
    await app.crmGateway.submitServiceRequest(
        _staff, 'C-003', 'REDEMPTION_REVERSAL', 'BR-02', '登记场次有误');
    await tester.pumpWidget(
        MaterialApp(home: CrmCustomerDetailPage(app: app, customer: customer)));
    await tester.pumpAndSettle();
    final scroll = find.descendant(
        of: find.byKey(const Key('crm_customer_detail')),
        matching: find.byType(Scrollable));
    for (final key in [
      'crm_followups_section',
      'crm_ticket_pass_section',
      'crm_benefits_section',
      'crm_redemptions_section',
      'crm_records_section'
    ]) {
      await tester.scrollUntilVisible(find.byKey(Key(key)), 150,
          scrollable: scroll);
      await tester.pumpAndSettle();
      for (final label in [
        '线下订单登记',
        '跨业务服务与参与记录',
        '客户服务申请',
        '申请配置或补发权益',
        '登记使用',
        '申请续期'
      ]) {
        expect(find.text(label), findsNothing);
      }
      expect(find.byTooltip('申请核销纠错'), findsNothing);
      expect(find.byKey(const Key('crm_service_requests_entry')), findsNothing);
    }
    final audit = find.byKey(const Key('crm_customer_audit_entry'));
    await tester.ensureVisible(audit);
    await tester.tap(audit);
    await tester.pumpAndSettle();
    expect(find.text('客户操作记录'), findsOneWidget);
    expect(find.text('客户编号：C-003'), findsOneWidget);
    expect(find.text('核销纠错申请'), findsOneWidget);
    expect(find.text('来源：演示数据'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('负责人姓名展示在客户基础信息，编辑入口为图标按钮', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState()..user = _founder;
    addTearDown(app.dispose);
    final base = (await app.crmGateway.customers(_founder, search: 'C-003'))
        .items
        .single;
    final customer = CrmCustomer.fromJson({
      ...base.toJson(),
      'ownerIds': [12, 13],
      'ownerNames': ['苏以安', '周知夏'],
    });
    await tester.pumpWidget(MaterialApp(
      home: CrmCustomerDetailPage(app: app, customer: customer),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('crm_owner_names')), findsOneWidget);
    final ownerLabel =
        tester.widget<Text>(find.byKey(const Key('crm_owner_names')));
    final ownerText = ownerLabel.textSpan!.toPlainText();
    expect(ownerText, contains('主要：苏以安'));
    expect(ownerText, contains('协作：周知夏'));
    expect(find.byTooltip('修改负责人分配'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('客户详情展示主要联系人摘要并可进入联系人管理', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState()..user = _founder;
    addTearDown(app.dispose);
    final customer = (await app.crmGateway.customers(_founder, search: 'C-003'))
        .items
        .single;
    await tester.pumpWidget(
        MaterialApp(home: CrmCustomerDetailPage(app: app, customer: customer)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('crm_contacts_section')), findsOneWidget);
    expect(find.text('知秋客户'), findsOneWidget);
    expect(
        find.byKey(const Key('crm_customer_contacts_entry')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('普通员工保留客户跟进，无申请和操作记录入口', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState()..user = _staff;
    addTearDown(app.dispose);
    final customer = (await app.crmGateway.customers(_staff)).items.single;
    await tester.pumpWidget(
        MaterialApp(home: CrmCustomerDetailPage(app: app, customer: customer)));
    await tester.pumpAndSettle();
    final scroll = find.descendant(
        of: find.byKey(const Key('crm_customer_detail')),
        matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(
        find.byKey(const Key('crm_add_followup')), 150,
        scrollable: scroll);
    expect(find.byKey(const Key('crm_add_followup')), findsOneWidget);
    await tester.scrollUntilVisible(
        find.byKey(const Key('crm_redemptions_section')), 150,
        scrollable: scroll);
    expect(find.byKey(const Key('crm_records_section')), findsNothing);
    expect(find.byKey(const Key('crm_service_requests_entry')), findsNothing);
    expect(find.byKey(const Key('crm_customer_audit_entry')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
