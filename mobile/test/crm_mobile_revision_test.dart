import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/core/models.dart';
import 'package:mobile/crm/crm_follow_up_note.dart';
import 'package:mobile/crm/crm_gateway.dart';
import 'package:mobile/crm/crm_models.dart';
import 'package:mobile/screens/crm_owner_picker_page.dart';

const manager = UserProfile(
    id: 3,
    username: 'manager',
    name: '经理',
    role: 'DEPT_MANAGER',
    departmentId: 3);
const staff = UserProfile(
    id: 12,
    username: 'staff',
    name: '员工',
    role: 'EMPLOYEE',
    departmentId: 3,
    teamId: 8);
const colleague = UserProfile(
    id: 13,
    username: 'colleague',
    name: '同事',
    role: 'EMPLOYEE',
    departmentId: 3,
    teamId: 8);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('负责人数组兼容旧字段并在 copyWith 后保留', () {
    final old =
        CrmCustomer.fromJson({'id': 'C-003', 'ownerId': 12, 'ownerName': '甲'});
    expect(old.ownerIds, [12]);
    expect(old.ownersLabel, '甲');
    final multi = CrmCustomer.fromJson({
      ...old.toJson(),
      'ownerIds': [12, 13],
      'ownerNames': ['甲', '乙']
    });
    expect(multi.copyWith(remark: '更新').ownerIds, [12, 13]);
    expect(multi.ownersLabel, '甲、乙');
    final empty = CrmCustomer.fromJson(
        {...old.toJson(), 'ownerIds': [], 'ownerNames': []});
    expect(empty.ownerIds, [12]);
    expect(empty.ownersLabel, '甲');
  });

  test('多人归属同时生效，越权、空名单和停用候选不能覆盖原名单', () async {
    final gateway = DemoCrmGateway();
    final updated = await gateway.assignOwners(manager, 'C-003', [12, 13, 13]);
    expect(updated.ownerIds, [12, 13]);
    expect((await gateway.customers(staff, search: 'C-003')).items.single.id,
        'C-003');
    expect(
        (await gateway.customers(colleague, search: 'C-003')).items.single.id,
        'C-003');
    await expectLater(
        gateway.assignOwners(staff, 'C-003', [12]), throwsA(isA<Exception>()));
    await expectLater(gateway.assignOwners(manager, 'C-003', [12, 21]),
        throwsA(isA<Exception>()));
    await expectLater(
        gateway.assignOwners(manager, 'C-003', []), throwsA(isA<Exception>()));
    expect(
        (await gateway.customers(manager, search: 'C-003'))
            .items
            .single
            .ownerIds,
        [12, 13]);
    await gateway.assignOwners(manager, 'C-003', [13]);
    expect((await gateway.customers(staff, search: 'C-003')).items, isEmpty);
  });

  test('正式接口提交完整数组并拒绝旧单人响应', () async {
    FlutterSecureStorage.setMockInitialValues(
        {'pandora_access_token': 'test-token'});
    var reply = {
      'id': 'C-003',
      'ownerIds': [12, 13],
      'ownerNames': ['甲', '乙']
    };
    final client = MockClient((request) async {
      expect(request.method, 'PUT');
      expect(request.url.path, '/api/crm/customers/C-003/owner');
      expect(jsonDecode(request.body), {
        'ownerIds': [12, 13]
      });
      return http.Response.bytes(
          utf8.encode(jsonEncode({'code': 0, 'data': reply})), 200);
    });
    addTearDown(client.close);
    final gateway =
        ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
    expect((await gateway.assignOwners(manager, 'C-003', [12, 13])).ownersLabel,
        '甲、乙');
    reply = {'id': 'C-003', 'ownerId': 12, 'ownerName': '甲'};
    await expectLater(gateway.assignOwners(manager, 'C-003', [12, 13]),
        throwsA(isA<Exception>()));
  });

  test('客户跟进结构化详情可读写并兼容旧备注；不混入跨业务记录', () async {
    const note = CrmFollowUpNote(
        method: '微信',
        content: '确认活动档期',
        feedback: '有意向',
        nextPlan: '发方案',
        nextDate: '2026-12-20');
    expect(CrmFollowUpNote.parse(note.encode()).encode(), note.encode());
    expect(CrmFollowUpNote.parse('旧跟进备注').content, '旧跟进备注');
    final gateway = DemoCrmGateway();
    await gateway.addActivity(staff,
        customerId: 'C-003',
        kind: 'FOLLOW_UP',
        title: '活动沟通',
        date: '2026-12-11',
        status: 'IN_PROGRESS',
        participantIds: [12, 13],
        note: note.encode());
    final rows = await gateway.customerFollowUps(staff, 'C-003');
    expect(rows.single.kind, 'FOLLOW_UP');
    expect(CrmFollowUpNote.parse(rows.single.note).nextPlan, '发方案');
    expect((await gateway.customerActivities(staff, 'C-003')).length,
        greaterThan(1));
  });

  test('混合活动接口第二页的跟进不会丢失', () async {
    FlutterSecureStorage.setMockInitialValues(
        {'pandora_access_token': 'test-token'});
    final client = MockClient((request) async {
      final page = request.url.queryParameters['page'];
      final rows = page == '1'
          ? List.generate(20, (i) => {'id': 'A-$i', 'kind': 'SERVICE'})
          : [
              {'id': 'F-1', 'kind': 'FOLLOW_UP', 'date': '2026-12-11'}
            ];
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {'items': rows, 'total': 21}
          })),
          200);
    });
    addTearDown(client.close);
    final gateway =
        ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
    expect(
        (await gateway.customerFollowUps(manager, 'C-003')).single.id, 'F-1');
  });

  testWidgets('负责人选择页面跨搜索保留多选和原负责人', (tester) async {
    final customer =
        CrmCustomer.fromJson({'id': 'C-003', 'ownerId': 12, 'ownerName': '甲'});
    const candidates = [
      CrmCandidate(id: '12', label: '甲', detail: '部门'),
      CrmCandidate(id: '13', label: '乙', detail: '部门')
    ];
    CrmOwnerAssignmentDraft? result;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      result = await Navigator.of(context)
                          .push<CrmOwnerAssignmentDraft>(MaterialPageRoute(
                              builder: (_) => CrmOwnerPickerPage(
                                  customer: customer,
                                  load: (query) async => candidates
                                      .where((c) => c.label.contains(query))
                                      .toList())));
                    },
                    child: const Text('打开选择器'))))));
    await tester.tap(find.text('打开选择器'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CheckboxListTile>(
                find.byKey(const ValueKey('crm_owner_12')))
            .value,
        isTrue);
    await tester.enterText(find.byKey(const Key('crm_owner_search')), '乙');
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('crm_owner_13')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('crm_primary_owner_13')));
    await tester.enterText(
        find.byKey(const Key('crm_owner_handover_note')), '已完成需求交接，待发送报价方案');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('crm_save_owners')));
    await tester.pumpAndSettle();
    expect(result?.ownerIds, [13, 12]);
    expect(result?.handoverNote, '已完成需求交接，待发送报价方案');
  });
}
