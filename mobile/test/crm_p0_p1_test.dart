import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/core/models.dart';
import 'package:mobile/crm/crm_gateway.dart';
import 'package:mobile/crm/crm_models.dart';
import 'package:mobile/screens/crm_duplicate_review_page.dart';

const founder =
    UserProfile(id: 1, username: 'founder', name: '创始人', role: 'FOUNDER');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('CRM P0/P1 客户管理能力', () {
    test('主要负责人固定在负责人数组首位，其余人员作为协作负责人', () async {
      final parsed = CrmCustomer.fromJson({
        'id': 'C-003',
        'ownerId': 13,
        'ownerName': '陈星禾',
        'ownerIds': [12, 13],
        'ownerNames': ['林小满', '陈星禾']
      });
      expect(parsed.ownerIds, [13, 12]);
      expect(parsed.ownerNames, ['陈星禾', '林小满']);
      final legacyEmptyArray = CrmCustomer.fromJson({
        'id': 'C-legacy',
        'ownerId': 12,
        'ownerName': '旧负责人',
        'ownerIds': [],
        'ownerNames': [],
      });
      expect(legacyEmptyArray.ownerIds, [12]);
      expect(legacyEmptyArray.ownerNames, ['旧负责人']);
      final gateway = DemoCrmGateway();
      final updated = await gateway.assignOwners(founder, 'C-003', [13, 12],
          handoverNote: '已沟通客户预算，下一步发送报价方案');
      expect(updated.ownerId, 13);
      expect(updated.ownerNames.first, '陈星禾');
      final audit = await gateway.audit(founder, 'C-003');
      expect(audit.first.action, '分配负责人');
      expect(audit.first.summary, contains('林小满'));
      expect(audit.first.summary, contains('下一步发送报价方案'));
    });

    test('联系人支持多联系人和唯一主要联系人', () async {
      final gateway = DemoCrmGateway();
      final before = await gateway.contacts(founder, 'C-002');
      expect(before.where((item) => item.isPrimary).length, 1);
      final created = await gateway.saveContact(founder, 'C-002',
          name: '新联系人',
          position: '采购负责人',
          phone: '13800138000',
          email: 'buyer@example.com',
          isPrimary: true);
      expect(created.isPrimary, isTrue);
      final after = await gateway.contacts(founder, 'C-002');
      expect(after.where((item) => item.isPrimary).length, 1);
      expect(
          after.firstWhere((item) => item.id == created.id).isPrimary, isTrue);
    });

    test('无敏感信息权限的客户编辑不会清空统一社会信用代码', () async {
      const manager = UserProfile(
        id: 3,
        username: 'manager',
        name: '部门经理',
        role: 'DEPT_MANAGER',
        departmentId: 3,
      );
      final gateway = DemoCrmGateway();
      final before =
          (await gateway.customers(founder, search: 'C-002')).items.single;
      final managerView =
          (await gateway.customers(manager, search: 'C-002')).items.single;
      expect(managerView.businessCreditCode, isEmpty);
      await gateway.updateCustomer(manager, 'C-002',
          name: managerView.name,
          category: managerView.category,
          business: managerView.business,
          tier: managerView.memberTier,
          memberExpiresAt: managerView.memberExpiresAt,
          linkedMallMemberId: managerView.linkedMallMemberId,
          linkedTicketCardId: managerView.linkedTicketCardId,
          remark: managerView.remark,
          businessCreditCode: '');
      final after =
          (await gateway.customers(founder, search: 'C-002')).items.single;
      expect(after.businessCreditCode, before.businessCreditCode);
    });

    test('客户重复核验匹配名称和统一社会信用代码', () async {
      final gateway = DemoCrmGateway();
      final matches = await gateway.findPotentialDuplicates(founder,
          name: '演示企业·云杉科技', businessCreditCode: '91310000DEMO00001X');
      expect(matches, hasLength(1));
      expect(matches.single.customer.id, 'C-002');
      expect(matches.single.matchedFields, contains('客户名称相同'));
      await expectLater(
          gateway.createCustomer(founder,
              name: '演示企业·云杉科技',
              category: 'COMPANY',
              business: '企业参访',
              tier: '企业客户',
              businessCreditCode: '91310000DEMO00001X'),
          throwsA(isA<Exception>()));
      final allowed = await gateway.createCustomer(founder,
          name: '演示企业·云杉科技',
          category: 'COMPANY',
          business: '企业参访',
          tier: '企业客户',
          businessCreditCode: '91310000DEMO00001X',
          duplicateOverrideReason: '同名不同主体，已核验工商信息');
      expect(allowed.businessCreditCode, '91310000DEMO00001X');
    });

    test('脱敏电话只按尾号提示疑似重复，正式电话查重由后端完成', () async {
      final gateway = DemoCrmGateway();
      final matches = await gateway.findPotentialDuplicates(founder,
          name: '另一个客户名称', phone: '13800001201');
      expect(matches.any((item) => item.customer.id == 'C-001'), isTrue);
      expect(
          matches
              .firstWhere((item) => item.customer.id == 'C-001')
              .matchedFields,
          contains('联系人电话尾号相同（需人工核验）'));
      await expectLater(
          gateway.createCustomer(founder,
              name: '另一个客户名称',
              category: 'PERSON',
              business: '会员服务',
              tier: '普通客户',
              duplicateCheckPhone: '13800001201'),
          throwsA(isA<Exception>()));
      final created = await gateway.createCustomer(founder,
          name: '另一个客户名称',
          category: 'PERSON',
          business: '会员服务',
          tier: '普通客户',
          duplicateCheckPhone: '13800001201',
          duplicateOverrideReason: '电话尾号相同，已人工核实为不同客户');
      expect(created.name, '另一个客户名称');
    });

    test('停用主要联系人后自动提升其他有效联系人，脱敏字段不被覆盖', () async {
      final gateway = DemoCrmGateway();
      final original = (await gateway.contacts(founder, 'C-002')).single;
      final second = await gateway.saveContact(founder, 'C-002',
          name: '备用联系人', position: '行政助理', isPrimary: false);
      await gateway.saveContact(founder, 'C-002',
          contactId: original.id,
          name: original.name,
          position: original.position,
          phone: original.phone,
          email: original.email,
          note: original.note,
          isPrimary: false,
          active: false);
      final after = await gateway.contacts(founder, 'C-002');
      expect(
          after
              .where((item) => item.active && item.isPrimary)
              .map((item) => item.id),
          [second.id]);
      final preserved = after.singleWhere((item) => item.id == original.id);
      expect(preserved.phone, original.phone);
      expect(preserved.email, original.email);
      expect(preserved.active, isFalse);

      const manager = UserProfile(
        id: 3,
        username: 'manager',
        name: '部门经理',
        role: 'DEPT_MANAGER',
        departmentId: 3,
      );
      final realContact = await gateway.saveContact(founder, 'C-002',
          name: '敏感字段保留测试',
          phone: '13800138000',
          email: 'buyer@example.com',
          isPrimary: false);
      final managerContact = (await gateway.contacts(manager, 'C-002'))
          .singleWhere((item) => item.id == realContact.id);
      expect(managerContact.phone, '138****8000');
      expect(managerContact.email, 'b***@example.com');
      await gateway.saveContact(manager, 'C-002',
          contactId: realContact.id,
          name: '敏感字段保留测试-更新',
          phone: managerContact.phone,
          email: managerContact.email,
          isPrimary: false);
      final founderContact = (await gateway.contacts(founder, 'C-002'))
          .singleWhere((item) => item.id == realContact.id);
      expect(founderContact.phone, '13800138000');
      expect(founderContact.email, 'buyer@example.com');
    });

    test('无敏感权限更新客户时不向后端提交统一社会信用代码空值', () async {
      const manager = UserProfile(
        id: 3,
        username: 'manager',
        name: '部门经理',
        role: 'DEPT_MANAGER',
        departmentId: 3,
      );
      FlutterSecureStorage.setMockInitialValues(
          {'pandora_access_token': 'test-token'});
      final client = MockClient((request) async {
        expect(request.method, 'PUT');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body.containsKey('businessCreditCode'), isFalse);
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'code': 0,
              'data': {
                'id': 'C-002',
                'name': '云杉科技',
                'category': 'COMPANY',
                'business': '企业参访',
                'memberTier': '企业客户',
                'memberExpiresAt': '',
                'ownerId': 3,
                'ownerName': '经理',
                'departmentId': 3,
                'businessCreditCode': '91310000DEMO00001X',
              }
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      addTearDown(client.close);
      final gateway =
          ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
      final updated = await gateway.updateCustomer(manager, 'C-002',
          name: '云杉科技',
          category: 'COMPANY',
          business: '企业参访',
          tier: '企业客户',
          memberExpiresAt: '',
          linkedMallMemberId: '',
          linkedTicketCardId: '',
          remark: '',
          businessCreditCode: '');
      expect(updated.businessCreditCode, isEmpty);
    });

    test('联系人接口即使返回明文，移动端也按用户敏感权限脱敏展示', () async {
      const manager = UserProfile(
        id: 3,
        username: 'manager',
        name: '部门经理',
        role: 'DEPT_MANAGER',
        departmentId: 3,
      );
      FlutterSecureStorage.setMockInitialValues(
          {'pandora_access_token': 'test-token'});
      final client = MockClient((request) async => http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'items': [
                {
                  'id': 'CT-002',
                  'customerId': 'C-002',
                  'name': '联系人',
                  'phone': '13900112222',
                  'email': 'contact@example.com',
                  'status': 'ACTIVE',
                  'isPrimary': true,
                }
              ]
            },
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'}));
      addTearDown(client.close);
      final gateway =
          ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
      final contact = (await gateway.contacts(manager, 'C-002')).single;
      expect(contact.phone, '139****2222');
      expect(contact.email, 'c***@example.com');
    });

    test('更新脱敏联系人时不向后端回写掩码电话和邮箱', () async {
      FlutterSecureStorage.setMockInitialValues(
          {'pandora_access_token': 'test-token'});
      final client = MockClient((request) async {
        expect(request.method, 'PUT');
        expect(request.url.path, '/api/crm/customers/C-002/contacts/CT-002');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body.containsKey('phone'), isFalse);
        expect(body.containsKey('email'), isFalse);
        expect(body['name'], '云杉联系人新姓名');
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'code': 0,
              'data': {
                'id': 'CT-002',
                'customerId': 'C-002',
                'name': '云杉联系人新姓名',
                'phone': '139****2202',
                'email': 'contact***@example.com',
                'status': 'ACTIVE',
                'isPrimary': true,
              }
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      addTearDown(client.close);
      final gateway =
          ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
      final updated = await gateway.saveContact(founder, 'C-002',
          contactId: 'CT-002',
          name: '云杉联系人新姓名',
          phone: '139****2202',
          email: 'contact***@example.com',
          isPrimary: true);
      expect(updated.name, '云杉联系人新姓名');
    });

    test('已脱敏占位文字不会被当作真实电话邮箱提交', () async {
      FlutterSecureStorage.setMockInitialValues(
          {'pandora_access_token': 'test-token'});
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body.containsKey('phone'), isFalse);
        expect(body.containsKey('email'), isFalse);
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'code': 0,
              'data': {
                'id': 'CT-PLACEHOLDER',
                'customerId': 'C-002',
                'name': '占位联系人',
                'phone': '已脱敏',
                'email': '已脱敏',
                'status': 'ACTIVE',
                'isPrimary': false,
              }
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      addTearDown(client.close);
      final gateway =
          ApiCrmGateway(baseUrl: 'https://example.invalid/api', client: client);
      await gateway.saveContact(founder, 'C-002',
          contactId: 'CT-PLACEHOLDER',
          name: '占位联系人',
          phone: '已脱敏',
          email: '已脱敏');
    });

    test('无敏感信息权限的联系人编辑保留原电话和邮箱', () async {
      const manager = UserProfile(
        id: 3,
        username: 'manager',
        name: '部门经理',
        role: 'DEPT_MANAGER',
        departmentId: 3,
      );
      final gateway = DemoCrmGateway();
      final created = await gateway.saveContact(founder, 'C-002',
          name: '采购联系人',
          position: '采购负责人',
          phone: '13800138000',
          email: 'buyer@example.com');
      final managerView = (await gateway.contacts(manager, 'C-002'))
          .singleWhere((item) => item.id == created.id);
      expect(managerView.phone, contains('*'));
      expect(managerView.email, contains('*'));
      await gateway.saveContact(manager, 'C-002',
          contactId: created.id,
          name: '采购联系人更新',
          position: '采购负责人',
          phone: managerView.phone,
          email: managerView.email);
      final founderView = (await gateway.contacts(founder, 'C-002'))
          .singleWhere((item) => item.id == created.id);
      expect(founderView.phone, '13800138000');
      expect(founderView.email, 'buyer@example.com');
    });

    test('无敏感信息权限的联系人新建不会写入电话邮箱', () async {
      const manager = UserProfile(
        id: 3,
        username: 'manager',
        name: '部门经理',
        role: 'DEPT_MANAGER',
        departmentId: 3,
      );
      final gateway = DemoCrmGateway();
      final created = await gateway.saveContact(manager, 'C-002',
          name: '仅录姓名联系人',
          position: '行政助理',
          phone: '13800138000',
          email: 'private@example.com');
      expect(created.phone, isEmpty);
      expect(created.email, isEmpty);
    });

    testWidgets('旧版后端未完成电话和统一代码查重时先要求人工确认', (tester) async {
      String? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      result = await Navigator.of(context)
                          .push<String>(MaterialPageRoute(
                        builder: (_) => const CrmDuplicateReviewPage(
                          customerName: '待建档客户',
                          matches: [],
                          nameOnlyCheck: true,
                        ),
                      ));
                    },
                    child: const Text('打开查重提示'),
                  ),
                )),
      ));
      await tester.tap(find.text('打开查重提示'));
      await tester.pumpAndSettle();
      expect(find.textContaining('电话和统一社会信用代码尚未核验'), findsOneWidget);
      await tester.tap(find.byKey(const Key('crm_duplicate_override')));
      await tester.pumpAndSettle();
      expect(result, '');
    });

    test('普通客户不应被误标为有效会员', () async {
      final gateway = DemoCrmGateway();
      final created = await gateway.createCustomer(founder,
          name: '演示普通客户·非会员',
          category: 'PERSON',
          business: '会员服务',
          tier: '普通客户');
      expect(created.effectiveMemberStatus, 'INACTIVE');
      final active = await gateway.customers(founder, memberStatus: 'ACTIVE');
      expect(active.items.any((item) => item.id == created.id), isFalse);
      final inactive =
          await gateway.customers(founder, memberStatus: 'INACTIVE');
      expect(inactive.items.any((item) => item.id == created.id), isTrue);
    });

    test('跟进提醒从下次跟进日期生成，不包含已完成记录', () async {
      final gateway = DemoCrmGateway();
      final reminders = await gateway.followUpReminders(founder);
      final reminder =
          reminders.singleWhere((item) => item.activityId == 'A-08');
      expect(reminder.customerId, 'C-002');
      expect(reminder.dueDate, '2026-12-18');
      expect(reminder.nextPlan, '发送正式参访方案');
    });

    test('客户筛选支持负责人、会员状态、最近跟进及从未跟进', () async {
      final gateway = DemoCrmGateway();
      final byOwner = await gateway.customers(founder, ownerId: 3);
      expect(byOwner.items.map((item) => item.id), contains('C-002'));
      final recent = await gateway.customers(founder, followedWithinDays: 30);
      expect(recent.items.map((item) => item.id), contains('C-002'));
      expect(recent.items.single.lastFollowUpAt, '2026-12-16');
      final none = await gateway.customers(founder, withoutFollowUp: true);
      expect(none.items.any((item) => item.id == 'C-002'), isFalse);
      final activeMembers =
          await gateway.customers(founder, memberStatus: 'ACTIVE');
      expect(activeMembers.items.isNotEmpty, isTrue);
      expect(
          activeMembers.items.every((item) =>
              !item.isCompany && item.effectiveMemberStatus == 'ACTIVE'),
          isTrue);
    });

    test('跟进搜索分页不会只截取最近 20 条', () async {
      final gateway = DemoCrmGateway();
      for (var i = 0; i < 21; i++) {
        await gateway.addActivity(founder,
            customerId: 'C-001',
            kind: 'FOLLOW_UP',
            title: '分页跟进记录 $i',
            date: '2026-12-17',
            status: 'COMPLETED',
            participantIds: [founder.id],
            note: '沟通内容 $i');
      }
      final first = await gateway.searchCustomerFollowUps(founder, 'C-001',
          page: 1, size: 20);
      final second = await gateway.searchCustomerFollowUps(founder, 'C-001',
          page: 2, size: 20);
      expect(first.items, hasLength(20));
      expect(first.hasMore, isTrue);
      expect(second.items, hasLength(1));
      expect(second.hasMore, isFalse);
    });
  });
}
