import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/core/models.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/crm/crm_gateway.dart';
import 'package:mobile/crm/crm_models.dart';
import 'package:mobile/screens/crm_customers_page.dart';
import 'package:mobile/screens/crm_customer_detail_page.dart';
import 'package:mobile/screens/employee_archive_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const founder = UserProfile(id: 1, username: 'founder', name: '负责人', role: 'FOUNDER');
  const manager = UserProfile(id: 3, username: 'manager', name: '经理',
    role: 'DEPT_MANAGER', departmentId: 3);
  const staff = UserProfile(id: 12, username: 'demo001', name: '员工',
    role: 'EMPLOYEE', departmentId: 3);
  const disabled = UserProfile(id: 12, username: 'demo001', name: '员工',
    role: 'EMPLOYEE', departmentId: 3, isActive: false);

  test('不同岗位的客户、敏感信息及合同权限分离', () {
    expect(CrmAccess.forUser(founder).contracts, isTrue);
    expect(CrmAccess.forUser(founder).sensitiveCustomers, isTrue);
    expect(CrmAccess.forUser(founder).mallOrders, isTrue);
    expect(CrmAccess.forUser(manager).contractAlerts, isTrue);
    expect(CrmAccess.forUser(manager).contracts, isFalse);
    expect(CrmAccess.forUser(manager).revenue, isFalse);
    expect(CrmAccess.forUser(staff).employees, isFalse);
    expect(CrmAccess.forUser(staff).revenue, isFalse);
    expect(CrmAccess.forUser(staff).mallOrders, isFalse);
    expect(CrmAccess.forUser(disabled).customers, isFalse);
    expect(CrmAccess.forUser(const UserProfile(
      id: 91, username: 'outsider', name: '其他', role: 'UNKNOWN')).customers, isFalse);
  });

  test('客户分部门分配范围，并且分页、筛选有效', () async {
    final gateway = DemoCrmGateway();
    final all = await gateway.customers(founder, page: 1, size: 2);
    expect(all.items.length, 2);
    expect(all.total, 5);
    expect(all.hasMore, isTrue);
    final later = await gateway.customers(founder, page: 3, size: 2);
    expect(later.items.length, 1);
    expect(later.hasMore, isFalse);
    final own = await gateway.customers(staff);
    expect(own.items.length, 1);
    expect(own.items.single.id, 'C-003');
    final dept = await gateway.customers(manager);
    expect(dept.items.every((e) => e.departmentId == 3 && !e.sensitive), isTrue);
    const leader = UserProfile(id: 8, username: 'leader', name: '组长',
      role: 'TEAM_LEADER', departmentId: 3, teamId: 8);
    final team = await gateway.customers(leader);
    expect(team.items.map((c) => c.id).toSet(), {'C-001','C-003'});
    final companies = await gateway.customers(founder, category: 'COMPANY');
    expect(companies.total, 2);
    final matched = await gateway.customers(founder, search: '云杉');
    expect(matched.items.single.id, 'C-002');
  });

  test('权益核销有上限、业务记录保留多名参与人员', () async {
    final gateway = DemoCrmGateway(clock: () => DateTime(2026, 12, 10));
    final before = (await gateway.benefits(founder, 'C-001')).first;
    expect(before.remaining, 3);
    final updated = await gateway.consumeBenefit(founder, before.id);
    expect(updated.used, 2);
    final task = await gateway.addActivity(founder, customerId: 'C-001',
      kind: 'VISIT', title: '企业参访联络', date: '2026-12-13',
      status: 'PLANNED', participantIds: [8, 12, 12]);
    expect(task.participantIds, [8, 12]);
    expect((await gateway.customerActivities(founder, 'C-001'))
      .any((a) => a.id == task.id), isTrue);
    await expectLater(gateway.consumeBenefit(staff, before.id), throwsA(isA<Exception>()));
    for (var i = 0; i < 2; i++) {
      await gateway.consumeBenefit(founder, before.id);
    }
    await expectLater(gateway.consumeBenefit(founder, before.id), throwsA(isA<Exception>()));
    final annual = await gateway.consumeBenefit(founder, 'B-03');
    expect(annual.used, 4);
    final afterCustomer = await gateway.customers(founder, search: 'C-003');
    expect(afterCustomer.items.single.annualCardUsed, 4);
    final updatedPass = await gateway.ticketPass(founder, 'C-003');
    expect(updatedPass!.usedCount, 4);
    expect(updatedPass.usages.length, 4);
    final revenue = await gateway.revenueSummary(founder);
    expect(revenue.byBusinessFen.values.reduce((a,b) => a+b), revenue.totalAmountFen);
    await expectLater(gateway.revenueSummary(staff), throwsA(isA<Exception>()));
  });

  test('员工合同日期提醒不包含离职员工和已过期日期', () async {
    final gateway = DemoCrmGateway();
    final page = await gateway.employees(founder, expiringOnly: true);
    expect(page.items.length, 2);
    expect(page.items.every((e) => e.contractExpiring(DateTime.now())), isTrue);
    final gatewayWithDisabled = DemoCrmGateway(disabledUserIds: {12});
    final pending = await gatewayWithDisabled.employees(founder, expiringOnly: true);
    expect(pending.items.every((e) => e.id != 12), isTrue);
    expect(const EmployeeArchive(id: 42, departmentId: 1, name: '测试',
      department: '运营部', duty: '协助', role: 'EMPLOYEE',
      accountStatus: 'DISABLED', contractEnd: '2026-12-01',
      contractArchiveStatus: 'ARCHIVED').contractExpiring(DateTime(2026, 11, 24)), isFalse);
  });

  test('客户档案支持编辑、商城订单、演出年卡及权益履约流水', () async {
    final gateway = DemoCrmGateway();
    final edited = await gateway.updateCustomer(founder, 'C-001',
      name: '演示客户·星河更新', category: 'PERSON', business: '线上商城',
      tier: '尊享会员', memberExpiresAt: '2027-12-31',
      linkedMallMemberId: 'MALL-DEMO-101',
      linkedTicketCardId: '', remark: '已更新客户档案');
    expect(edited.name, '演示客户·星河更新');
    expect(edited.memberExpiresAt, '2027-12-31');
    expect(edited.memberTier, '尊享会员');

    final orders = await gateway.mallOrders(founder, 'C-001');
    expect(orders, isNotEmpty);
    expect(orders.every((order) => order.customerId == 'C-001'), isTrue);
    expect(orders.first.amountFen, greaterThan(0));

    final pass = await gateway.ticketPass(founder, 'C-003');
    expect(pass, isNotNull);
    expect(pass!.cardNo, 'TICKET-DEMO-202');
    expect(pass.usages.length, 3);
    expect(pass.remaining, 5);

    await gateway.consumeBenefit(founder, 'B-01',
      activityTitle: '年度音乐会', note: '现场完成服务');
    final history = await gateway.benefitRedemptions(founder, 'C-001');
    expect(history.first.activityTitle, '年度音乐会');
    expect(history.first.operatorName, founder.name);
  });

  test('劳动合同材料可查询、演示上传并更新归档状态', () async {
    final gateway = DemoCrmGateway();
    final before = await gateway.contractDocuments(founder, 12);
    expect(before, isNotEmpty);
    final uploaded = await gateway.uploadContractDocument(founder, 12,
      filePath: 'C:/demo/renewal.pdf', fileName: '续签劳动合同.pdf');
    expect(uploaded.fileName, '续签劳动合同.pdf');
    expect(uploaded.status, 'PENDING');
    final after = await gateway.contractDocuments(founder, 12);
    expect(after.length, before.length + 1);
    final employee = (await gateway.employees(founder, search: '林小满')).items.single;
    expect(employee.contractArchiveStatus, 'PENDING');
    await expectLater(gateway.contractDocuments(staff, 12),
      throwsA(isA<Exception>()));
  });

  testWidgets('员工档案详情展示合同材料和业务参与记录', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    addTearDown(app.dispose);
    await tester.runAsync(() => app.login('founder', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: EmployeeArchivePage(app: app))));
    await tester.pumpAndSettle();
    final employee = find.text('林小满').first;
    await tester.ensureVisible(employee);
    await tester.tap(employee);
    await tester.pumpAndSettle();
    expect(find.text('劳动合同材料'), findsOneWidget);
    expect(find.text('林小满_劳动合同_演示件.pdf'), findsOneWidget);
    expect(find.text('参与过的业务'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('客户档案详情展示商城订单、年卡和权益核销历史', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    addTearDown(app.dispose);
    late CrmCustomer customer;
    await tester.runAsync(() async {
      await app.login('founder', 'demo123456');
      customer = (await app.crmGateway.customers(founder, search: 'C-003')).items.single;
    });
    await tester.pumpWidget(MaterialApp(home: CrmCustomerDetailPage(
      app: app, customer: customer)));
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: find.byKey(const Key('crm_customer_detail')),
      matching: find.byType(Scrollable),
    );
    Future<Finder> showSection(String key) async {
      final section = find.byKey(Key(key));
      await tester.scrollUntilVisible(section, 200, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(section, findsOneWidget);
      return section;
    }
    Finder within(Finder section, String text) =>
      find.descendant(of: section, matching: find.text(text));

    final ticketSection = await showSection('crm_ticket_pass_section');
    expect(within(ticketSection, '演出年卡与使用记录'), findsOneWidget);
    expect(within(ticketSection, '历史核销场次'), findsOneWidget);
    expect(within(ticketSection, '夏日音乐现场'), findsOneWidget);

    final benefitsSection = await showSection('crm_benefits_section');
    expect(within(benefitsSection, '会员权益与服务履约'), findsOneWidget);
    expect(within(benefitsSection, '年卡观演次数'), findsOneWidget);

    final redemptionsSection = await showSection('crm_redemptions_section');
    expect(within(redemptionsSection, '权益核销历史'), findsOneWidget);
    expect(within(redemptionsSection, '年卡观演次数'), findsWidgets);
    expect(find.descendant(
      of: redemptionsSection,
      matching: find.textContaining('现场核销'),
    ), findsOneWidget);

    // C-003 has a ticket pass but no mall orders. Exercise a separate customer
    // with actual seeded orders instead of only checking a section heading.
    late CrmCustomer mallCustomer;
    await tester.runAsync(() async {
      mallCustomer = (await app.crmGateway.customers(founder, search: 'C-001')).items.single;
    });
    await tester.pumpWidget(MaterialApp(home: CrmCustomerDetailPage(
      key: const ValueKey('mall-customer-detail'), app: app, customer: mallCustomer)));
    await tester.pumpAndSettle();
    final ordersSection = await showSection('crm_mall_orders_section');
    expect(within(ordersSection, '商城订单'), findsOneWidget);
    expect(within(ordersSection, 'PD-20261110-001'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机窄屏 CRM 列表及档案页面没有 Flutter 异常', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    await tester.runAsync(() => app.login('founder', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: CrmCustomersPage(app: app))));
    await tester.pumpAndSettle();
    expect(find.text('客户与会员'), findsNothing);
    expect(find.byKey(const Key('crm_customer_list')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: EmployeeArchivePage(app: app))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hr_contract_alert_card')), findsNothing);
    expect(find.byKey(const Key('hr_contract_expiring_filter')), findsOneWidget);
    expect(find.text('人员与业务档案'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('客户 360 档案独立编辑页更新原资料，关联编号不能手填', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    addTearDown(app.dispose);
    late CrmCustomer customer;
    await tester.runAsync(() async {
      await app.login('founder', 'demo123456');
      customer = (await app.crmGateway.customers(founder, search: 'C-001')).items.single;
    });
    await tester.pumpWidget(MaterialApp(home: CrmCustomerDetailPage(
      app: app, customer: customer)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('crm_edit_customer')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('crm_customer_name')), '星河会员更新');
    final expiryField = find.byKey(const Key('crm_member_expiry'));
    await tester.ensureVisible(expiryField);
    expect(tester.widget<TextFormField>(expiryField).controller!.text, '2027-08-31');
    expect(find.byKey(const Key('crm_mall_member_id')), findsNothing);
    expect(find.byKey(const Key('crm_ticket_card_id')), findsNothing);
    final saveButton = find.byKey(const Key('crm_customer_save'));
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(find.text('星河会员更新'), findsOneWidget);
    expect(find.text('商城会员编号：MALL-DEMO-101'), findsOneWidget);
    final saved = (await app.crmGateway.customers(founder, search: 'C-001')).items.single;
    expect(saved.name, '星河会员更新');
    expect(saved.id, 'C-001');
    expect(saved.memberExpiresAt, '2027-08-31');
    expect(find.text('客户档案已更新'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('新增客户档案使用独立页面并正常提交', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    await tester.runAsync(() => app.login('founder', 'demo123456'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: CrmCustomersPage(app: app))));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('crm_add_customer')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('crm_customer_name')), '新增长名称客户');
    await tester.ensureVisible(find.byKey(const Key('crm_customer_remark')));
    await tester.enterText(find.byKey(const Key('crm_customer_remark')), '用于验证独立页面表单生命周期');
    await tester.tap(find.byKey(const Key('crm_customer_save')));
    await tester.pumpAndSettle();

    expect(find.text('客户档案已保存'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
