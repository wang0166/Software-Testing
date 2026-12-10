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

const _founder = UserProfile(id: 1, username: 'founder', name: '负责人', role: 'FOUNDER');
const _staff = UserProfile(id: 12, username: 'demo001', name: '员工', role: 'EMPLOYEE', departmentId: 3, teamId: 8);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('服务申请、操作记录按客户隔离，来源真实且历史不向普通员工开放', () async {
    final gateway = DemoCrmGateway(clock: () => DateTime(2026, 12, 10));
    final request = await gateway.submitServiceRequest(_staff, 'C-003',
        'REDEMPTION_REVERSAL', 'BR-02', '登记场次有误');
    expect(request.status, 'PENDING');
    expect(request.source, 'DEMO');
    expect((await gateway.serviceRequests(_founder, 'C-003')).single.id, request.id);
    expect(await gateway.serviceRequests(_founder, 'C-001'), isEmpty);
    final audit = (await gateway.audit(_founder, 'C-003')).single;
    expect(audit.action, '核销纠错申请');
    expect(audit.source, 'DEMO');
    expect(await gateway.audit(_founder, 'C-001'), isEmpty);
    await expectLater(gateway.audit(_staff, 'C-003'), throwsA(isA<Exception>()));
    await expectLater(gateway.serviceRequests(_staff, 'C-001'), throwsA(isA<Exception>()));
  });

  test('来源和审核字段兼容旧接口；缺少记录列表不能冒充空记录', () async {
    FlutterSecureStorage.setMockInitialValues({'pandora_access_token': 'test-token'});
    dynamic payload = {'items': [
      {'action': '编辑档案', 'operatorName': '管理员', 'createdAt': '2026-12-10', 'summary': '更新资料', 'source': 'ADMIN_WEB'},
      {'action': '权益核销', 'operatorName': '员工', 'createdAt': '2026-12-10', 'summary': '登记使用', 'source': 'MOBILE'},
      {'action': '历史记录', 'operatorName': '员工', 'createdAt': '2026-12-09', 'summary': '旧接口'},
    ]};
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
    final gateway = ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
    final audit = await gateway.audit(_founder, 'C-003');
    expect(audit.map((e) => crmRecordSourceLabel(e.source)).toList(), ['管理端', '移动端', '来源未提供']);
    expect(audit.first.action, '编辑档案');
    expect(audit.first.operatorName, '管理员');
    expect(audit.first.summary, '更新资料');
    payload = {'items': [
      {'id': 'REQ-1', 'type': 'TICKET_RENEWAL', 'status': 'APPROVED', 'source': 'ADMIN_WEB',
       'reviewerName': '审核人甲', 'reviewedAt': '2026-12-10', 'reviewNote': '同意续期'},
    ]};
    final request = (await gateway.serviceRequests(_founder, 'C-003')).single;
    expect(request.reviewerName, '审核人甲');
    expect(request.reviewNote, '同意续期');
    expect(request.status, 'APPROVED');
    expect(paths, ['/api/crm/customers/C-003/audit', '/api/crm/customers/C-003/service-requests']);
    payload = {'items': []};
    expect(await gateway.audit(_founder, 'C-003'), isEmpty);
    payload = {'total': 1};
    await expectLater(gateway.audit(_founder, 'C-003'), throwsA(isA<Exception>()));
    await expectLater(gateway.serviceRequests(_founder, 'C-003'), throwsA(isA<Exception>()));
  });

  testWidgets('合并入口可分别打开申请与操作记录，刷新显示新提交的申请', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState()..user = _founder;
    addTearDown(app.dispose);
    final customer = (await app.crmGateway.customers(_founder, search: 'C-003')).items.single;
    await tester.pumpWidget(MaterialApp(home: CrmCustomerDetailPage(app: app, customer: customer)));
    await tester.pumpAndSettle();
    final detailScroll = find.descendant(of: find.byKey(const Key('crm_customer_detail')), matching: find.byType(Scrollable));
    final requests = find.byKey(const Key('crm_service_requests_entry'));
    await tester.scrollUntilVisible(requests, 200, scrollable: detailScroll);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('crm_records_section')), findsOneWidget);
    expect(find.text('业务与操作记录'), findsOneWidget);
    await tester.tap(requests);
    await tester.pumpAndSettle();
    expect(find.text('客户服务申请'), findsOneWidget);
    expect(find.text('客户编号：C-003'), findsOneWidget);
    expect(find.text('暂无客户服务申请'), findsOneWidget);
    await app.crmGateway.submitServiceRequest(_staff, 'C-003', 'REDEMPTION_REVERSAL', 'BR-02', '登记场次有误');
    await tester.tap(find.byKey(const Key('crm_records_refresh')));
    await tester.pumpAndSettle();
    expect(find.text('核销纠错申请'), findsOneWidget);
    expect(find.text('状态：待审核'), findsOneWidget);
    expect(find.text('来源：演示数据'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final audit = find.byKey(const Key('crm_customer_audit_entry'));
    await tester.scrollUntilVisible(audit, 120, scrollable: detailScroll);
    await tester.pumpAndSettle();
    await tester.tap(audit);
    await tester.pumpAndSettle();
    expect(find.text('客户操作记录'), findsOneWidget);
    expect(find.text('客户编号：C-003'), findsOneWidget);
    expect(find.text('核销纠错申请'), findsOneWidget);
    expect(find.text('来源：演示数据'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('普通员工仅显示授权的客户服务申请入口，不显示客户操作记录', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState()..user = _staff;
    addTearDown(app.dispose);
    final customer = (await app.crmGateway.customers(_staff)).items.single;
    await tester.pumpWidget(MaterialApp(home: CrmCustomerDetailPage(app: app, customer: customer)));
    await tester.pumpAndSettle();
    final scroll = find.descendant(of: find.byKey(const Key('crm_customer_detail')), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(find.byKey(const Key('crm_service_requests_entry')), 200, scrollable: scroll);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('crm_records_section')), findsOneWidget);
    expect(find.byKey(const Key('crm_customer_audit_entry')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
