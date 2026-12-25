import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile/core/models.dart';
import 'package:mobile/core/app_state.dart';
import 'package:mobile/crm/crm_gateway.dart';
import 'package:mobile/crm/crm_models.dart';
import 'package:mobile/screens/crm_customer_detail_page.dart';

const founder =
    UserProfile(id: 1, username: 'founder', name: '负责人', role: 'FOUNDER');
const manager = UserProfile(
    id: 3,
    username: 'manager',
    name: '经理',
    role: 'DEPT_MANAGER',
    departmentId: 3);
const staff = UserProfile(
    id: 12,
    username: 'demo001',
    name: '员工',
    role: 'EMPLOYEE',
    departmentId: 3,
    teamId: 8);
const colleague = UserProfile(
    id: 13,
    username: 'demo002',
    name: '同事',
    role: 'EMPLOYEE',
    departmentId: 3,
    teamId: 8);

DemoCrmGateway gateway() => DemoCrmGateway(clock: () => DateTime(2026, 12, 10));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('客户资料、会员资格、核销、负责人及财务权限独立', () async {
    final g = gateway();
    expect(CrmAccess.forUser(manager).editCustomers, isTrue);
    expect(CrmAccess.forUser(manager).editMembership, isFalse);
    expect(CrmAccess.forUser(staff).redeemBenefits, isTrue);
    expect(CrmAccess.forUser(staff).editCustomers, isFalse);
    expect(CrmAccess.forUser(staff).assignOwners, isFalse);
    expect(CrmAccess.forUser(staff).mallOrders, isFalse);
    expect(CrmAccess.forUser(staff).writeActivities, isTrue);
    final c = (await g.customers(manager, search: 'C-001')).items.single;
    await expectLater(
        g.updateCustomer(manager, c.id,
            name: c.name,
            category: c.category,
            business: c.business,
            tier: '尊享会员',
            memberExpiresAt: c.memberExpiresAt,
            linkedMallMemberId: c.linkedMallMemberId,
            linkedTicketCardId: c.linkedTicketCardId,
            remark: c.remark),
        throwsA(isA<Exception>()));
    final saved = await g.updateCustomer(manager, c.id,
        name: '${c.name}更新',
        category: c.category,
        business: c.business,
        tier: c.memberTier,
        memberExpiresAt: c.memberExpiresAt,
        linkedMallMemberId: c.linkedMallMemberId,
        linkedTicketCardId: c.linkedTicketCardId,
        remark: c.remark);
    expect(saved.id, c.id);
    expect(saved.memberTier, c.memberTier);
    await expectLater(
        g.consumeBenefit(staff, 'B-01'), throwsA(isA<Exception>()));
    expect(
        (await g.consumeBenefit(staff, 'B-03', activityTitle: '年卡服务')).used, 4);
    await expectLater(g.mallOrders(staff, 'C-003'), throwsA(isA<Exception>()));
  });

  test('来源只能从已核验归属的候选中关联，不能跨客户读取或覆盖订单', () async {
    final g = gateway();
    expect(await g.mallOrders(founder, 'C-005'), isEmpty);
    final sources = await g.candidates(founder, 'C-005', 'MALL', search: '105');
    expect(sources.single.id, 'MALL-DEMO-105');
    expect(
        await g.candidates(founder, 'C-005', 'MALL', search: '101'), isEmpty);
    await expectLater(g.linkSource(founder, 'C-005', 'MALL', 'MALL-DEMO-101'),
        throwsA(isA<Exception>()));
    await expectLater(
        g.linkSource(founder, 'C-001', 'TICKET', 'TICKET-DEMO-202'),
        throwsA(isA<Exception>()));
    await expectLater(g.linkSource(staff, 'C-003', 'TICKET', 'TICKET-DEMO-202'),
        throwsA(isA<Exception>()));
    final linked =
        await g.linkSource(founder, 'C-005', 'MALL', sources.single.id);
    expect(linked.linkedMallMemberId, 'MALL-DEMO-105');
    expect((await g.mallOrders(founder, 'C-005')).single.orderNo,
        'PD-20261120-005');
    final c = await g.linkSource(founder, 'C-001', 'TICKET', 'TICKET-DEMO-101');
    expect(c.annualCardRemaining, 4);
    final b = (await g.benefits(founder, c.id))
        .singleWhere((b) => b.title == '年卡观演次数');
    await g.consumeBenefit(founder, b.id, activityTitle: '新一场演出');
    expect((await g.ticketPass(founder, c.id))!.usedCount, 3);
    expect((await g.benefitRedemptions(founder, c.id)).first.activityTitle,
        '新一场演出');
    expect((await g.audit(founder, c.id)).any((a) => a.action == '关联演出年卡'),
        isTrue);
  });

  test('分配负责人限制在职员工和部门，客户归属立即更新', () async {
    final g = DemoCrmGateway(disabledUserIds: {12});
    final rows = await g.candidates(manager, 'C-003', 'OWNER');
    expect(rows.any((e) => e.id == '12'), isFalse);
    expect(rows.any((e) => e.id == '21'), isFalse);
    await expectLater(
        g.assignOwner(manager, 'C-003', 12), throwsA(isA<Exception>()));
    await expectLater(
        g.assignOwner(manager, 'C-003', 21), throwsA(isA<Exception>()));
    final updated = await g.assignOwner(manager, 'C-003', 13);
    expect(updated.ownerId, 13);
    expect((await g.customers(colleague)).items.single.id, 'C-003');
    expect((await g.audit(manager, 'C-003')).first.action, '分配负责人');
  });

  test('客户跟进可以更新进度；已完成记录、外部订单禁止直接修改', () async {
    final g = gateway();
    final a = await g.addActivity(staff,
        customerId: 'C-003',
        kind: 'FOLLOW_UP',
        title: '电话回访',
        date: '2026-12-10',
        status: 'PLANNED',
        participantIds: [12, 13],
        note: '确认档期');
    final result = await g.updateActivity(staff, 'C-003', a.id,
        title: a.title,
        date: a.date,
        status: 'COMPLETED',
        participantIds: a.participantIds,
        note: '已确认');
    expect(result.status, 'COMPLETED');
    expect(result.participantIds, [12, 13]);
    expect(result.ownerName, a.ownerName);
    await expectLater(
        g.updateActivity(staff, 'C-003', a.id,
            title: a.title,
            date: a.date,
            status: 'PLANNED',
            participantIds: [12],
            note: ''),
        throwsA(isA<Exception>()));
    await expectLater(
        g.updateActivity(founder, 'C-001', 'A-07',
            title: '篡改订单',
            date: a.date,
            status: 'IN_PROGRESS',
            participantIds: [8],
            note: ''),
        throwsA(isA<Exception>()));
    await expectLater(
        g.addActivity(staff,
            customerId: 'C-003',
            kind: 'MALL',
            title: '伪造商城订单',
            date: a.date,
            status: 'COMPLETED',
            participantIds: [12]),
        throwsA(isA<Exception>()));
    expect((await g.employeeActivities(founder, 13)).any((x) => x.id == a.id),
        isTrue);
  });

  test('续期、核销纠错、权益补发只是申请，禁止重复申请及跨客户流水', () async {
    final g = gateway();
    final before = (await g.benefits(founder, 'C-003')).single.used;
    final request = await g.submitServiceRequest(
        staff, 'C-003', 'REDEMPTION_REVERSAL', 'BR-02', '登记场次有误');
    expect(request.status, 'PENDING');
    expect((await g.benefits(founder, 'C-003')).single.used, before);
    await expectLater(
        g.submitServiceRequest(
            staff, 'C-003', 'REDEMPTION_REVERSAL', 'BR-02', '再次提交申请'),
        throwsA(isA<Exception>()));
    await expectLater(
        g.submitServiceRequest(
            staff, 'C-003', 'REDEMPTION_REVERSAL', 'BR-01', '其他客户流水'),
        throwsA(isA<Exception>()));
    await expectLater(
        g.submitServiceRequest(staff, 'C-003', 'BENEFIT_CONFIG', '', '申请补发次数'),
        throwsA(isA<Exception>()));
    final pass = (await g.ticketPass(founder, 'C-003'))!;
    await g.submitServiceRequest(
        founder, 'C-003', 'TICKET_RENEWAL', pass.id, '客户申请续期');
    expect((await g.ticketPass(founder, 'C-003'))!.validUntil, pass.validUntil);
    expect((await g.serviceRequests(staff, 'C-003')).single.id, request.id);
    expect((await g.serviceRequests(founder, 'C-003')).length, 2);
    final expired = DemoCrmGateway(clock: () => DateTime(2028, 1, 1));
    await expectLater(
        expired.consumeBenefit(founder, 'B-03'), throwsA(isA<Exception>()));
  });

  test('线下订单独立登记并可修改待审核记录，不能伪造付款或重复编号', () async {
    final g = gateway();
    final revenueBefore = (await g.revenueSummary(founder)).totalAmountFen;
    final o = await g.saveOfflineOrder(manager, 'C-002',
        referenceNo: 'OFF-001',
        summary: '参访服务',
        date: '2026-12-10',
        amountFen: 120050,
        note: '纸质合同补录');
    expect(o.status, 'PENDING');
    final edited = await g.saveOfflineOrder(manager, 'C-002',
        orderId: o.id,
        referenceNo: o.referenceNo,
        summary: '参访服务更正',
        date: o.date,
        amountFen: 130050,
        note: '核对单据');
    expect(edited.id, o.id);
    expect(edited.amountFen, 130050);
    expect((await g.offlineOrders(manager, 'C-002')).single.status, 'PENDING');
    await expectLater(
        g.saveOfflineOrder(founder, 'C-005',
            referenceNo: 'off-001',
            summary: '重复登记',
            date: o.date,
            amountFen: 130050,
            note: ''),
        throwsA(isA<Exception>()));
    await expectLater(
        g.saveOfflineOrder(staff, 'C-003',
            referenceNo: 'OFF-002',
            summary: '无权登记',
            date: o.date,
            amountFen: 100,
            note: ''),
        throwsA(isA<Exception>()));
    expect((await g.revenueSummary(founder)).totalAmountFen, revenueBefore);
    expect(await g.mallOrders(founder, 'C-002'), isEmpty);
  });

  testWidgets('演示客户详情可以选择核验后的商城会员并立即显示真实样例订单', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState();
    addTearDown(app.dispose);
    late CrmCustomer customer;
    await tester.runAsync(() async {
      await app.login('founder', 'demo123456');
      customer = (await app.crmGateway.customers(app.user!, search: 'C-005'))
          .items
          .single;
    });
    await tester.pumpWidget(
        MaterialApp(home: CrmCustomerDetailPage(app: app, customer: customer)));
    await tester.pumpAndSettle();
    final detailScroll = find.descendant(
        of: find.byKey(const Key('crm_customer_detail')),
        matching: find.byType(Scrollable));
    final link = find.byKey(const Key('crm_link_mall'));
    await tester.scrollUntilVisible(link, 150, scrollable: detailScroll);
    await tester.tap(link);
    await tester.pumpAndSettle();
    final candidate = find.text('MALL-DEMO-105');
    await tester.ensureVisible(candidate);
    await tester.pumpAndSettle();
    await tester.tap(candidate);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    final saved = (await app.crmGateway.customers(app.user!, search: 'C-005'))
        .items
        .single;
    expect(saved.linkedMallMemberId, 'MALL-DEMO-105');
    final order = find.text('PD-20261120-005');
    await tester.scrollUntilVisible(order, 150, scrollable: detailScroll);
    expect(order, findsOneWidget);
    await tester.ensureVisible(order);
    await tester.pumpAndSettle();
    await tester.tap(order);
    await tester.pumpAndSettle();
    expect(find.text('商城订单详情'), findsOneWidget);
    expect(find.text('金额：¥800.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
