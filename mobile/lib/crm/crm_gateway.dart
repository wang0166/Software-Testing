import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../core/models.dart';
import '../data/repository.dart';
import 'crm_models.dart';
import 'crm_follow_up_note.dart';

abstract class CrmGateway {
  Future<List<CrmOfflineOrder>> offlineOrders(
      UserProfile user, String customerId);
  Future<CrmOfflineOrder> saveOfflineOrder(UserProfile user, String customerId,
      {String? orderId,
      required String referenceNo,
      required String summary,
      required String date,
      required int amountFen,
      required String note});
  Future<List<CrmServiceRequest>> serviceRequests(
      UserProfile user, String customerId);
  Future<CrmServiceRequest> submitServiceRequest(UserProfile user,
      String customerId, String type, String targetId, String reason);
  Future<List<CrmCandidate>> candidates(
      UserProfile user, String customerId, String type,
      {String search = ''});
  Future<CrmCustomer> linkSource(
      UserProfile user, String customerId, String type, String sourceId);
  Future<CrmCustomer> assignOwner(
      UserProfile user, String customerId, int ownerId);
  Future<CrmCustomer> assignOwners(
      UserProfile user, String customerId, List<int> ownerIds,
      {String handoverNote = ''});
  Future<CrmActivity> updateActivity(
      UserProfile user, String customerId, String activityId,
      {required String title,
      required String date,
      required String status,
      required List<int> participantIds,
      required String note});
  Future<List<CrmAuditEntry>> audit(UserProfile user, String customerId);
  Future<CrmRevenueSummary> revenueSummary(UserProfile user);
  Future<CrmCustomer> customerById(UserProfile user, String customerId);
  Future<CrmPage<CrmCustomer>> customers(UserProfile user,
      {String search = '',
      String category = '',
      String business = '',
      int? ownerId,
      String memberStatus = '',
      int? followedWithinDays,
      bool withoutFollowUp = false,
      int page = 1,
      int size = 20});
  Future<List<CrmCandidate>> ownerOptions(UserProfile user);
  Future<List<CrmContact>> contacts(UserProfile user, String customerId);
  Future<CrmContact> saveContact(UserProfile user, String customerId,
      {String? contactId,
      required String name,
      String position = '',
      String phone = '',
      String email = '',
      String note = '',
      bool isPrimary = false,
      bool active = true});
  Future<List<CrmDuplicateMatch>> findPotentialDuplicates(UserProfile user,
      {required String name,
      String phone = '',
      String businessCreditCode = ''});
  Future<List<CrmFollowUpReminder>> followUpReminders(UserProfile user);
  Future<CrmPage<CrmActivity>> searchCustomerFollowUps(
      UserProfile user, String customerId,
      {String search = '', int page = 1, int size = 20});
  Future<CrmCustomer> createCustomer(UserProfile user,
      {required String name,
      required String category,
      required String business,
      required String tier,
      String remark = '',
      String memberExpiresAt = '',
      String linkedMallMemberId = '',
      String linkedTicketCardId = '',
      String businessCreditCode = '',
      String duplicateOverrideReason = '',
      String duplicateCheckPhone = ''});
  Future<void> requestCustomerChange(UserProfile user, String customerId,
      {required String name, required String business, required String remark});
  Future<CrmCustomer> updateCustomer(UserProfile user, String customerId,
      {required String name,
      required String category,
      required String business,
      required String tier,
      required String memberExpiresAt,
      required String linkedMallMemberId,
      required String linkedTicketCardId,
      required String remark,
      String businessCreditCode = ''});
  Future<List<CrmBenefit>> benefits(UserProfile user, String customerId);
  Future<CrmBenefit> consumeBenefit(UserProfile user, String benefitId,
      {String activityTitle = '', String note = ''});
  Future<List<CrmBenefitRedemption>> benefitRedemptions(
      UserProfile user, String customerId);
  Future<List<CrmMallOrder>> mallOrders(UserProfile user, String customerId);
  Future<CrmTicketPass?> ticketPass(UserProfile user, String customerId);
  Future<List<CrmActivity>> customerActivities(
      UserProfile user, String customerId);
  Future<List<CrmActivity>> customerFollowUps(
      UserProfile user, String customerId);
  Future<CrmActivity> addActivity(UserProfile user,
      {required String customerId,
      required String kind,
      required String title,
      required String date,
      required String status,
      required List<int> participantIds,
      String note = ''});
  Future<CrmPage<EmployeeArchive>> employees(UserProfile user,
      {String search = '',
      bool expiringOnly = false,
      int page = 1,
      int size = 20});
  Future<EmployeeArchive> createEmployee(UserProfile user,
      {required String name,
      required String department,
      required String duty,
      required String contractEnd});
  Future<List<CrmContractDocument>> contractDocuments(
      UserProfile user, int employeeId);
  Future<CrmContractDocument> uploadContractDocument(
      UserProfile user, int employeeId,
      {required String filePath, required String fileName});
  Future<List<CrmActivity>> employeeActivities(
      UserProfile user, int employeeId);
}

/// Demo data is deliberately fictional. NEVER store real CRM/HR PII in the
/// client demo store or SharedPreferences. Data lives only in AppState memory.
class DemoCrmGateway implements CrmGateway {
  final Set<int> disabledUserIds;
  final DateTime Function() _clock;
  int _contactSequence = 0;

  DemoCrmGateway({
    this.disabledUserIds = const {},
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  late final List<CrmCustomer> _customers = [
    const CrmCustomer(
        id: 'C-001',
        name: '演示客户·星河',
        category: 'PERSON',
        business: '会员服务',
        memberTier: '金卡会员',
        memberExpiresAt: '2027-08-31',
        maskedContact: '***-****-1201',
        ownerName: '周知夏',
        remark: '关注活动体验与权益履约',
        ownerId: 8,
        departmentId: 3,
        teamId: 8,
        annualCardUsed: 2,
        annualCardLimit: 6,
        linkedMallMemberId: 'MALL-DEMO-101'),
    const CrmCustomer(
        id: 'C-002',
        name: '演示企业·云杉科技',
        category: 'COMPANY',
        business: '企业参访',
        memberTier: '企业客户',
        memberExpiresAt: '',
        maskedContact: '企业联系人信息已脱敏',
        ownerName: '苏以安',
        remark: '企业参访及沙龙合作',
        ownerId: 3,
        departmentId: 3,
        businessCreditCode: '91310000DEMO00001X'),
    const CrmCustomer(
        id: 'C-003',
        name: '演示客户·知秋',
        category: 'PERSON',
        business: '演出活动',
        memberTier: '演出年卡',
        memberExpiresAt: '2027-06-30',
        maskedContact: '***-****-3102',
        ownerName: '林小满',
        remark: '年卡权益使用需逐次登记',
        ownerId: 12,
        departmentId: 3,
        teamId: 8,
        annualCardUsed: 3,
        annualCardLimit: 8,
        linkedTicketCardId: 'TICKET-DEMO-202'),
    const CrmCustomer(
        id: 'C-004',
        name: '演示客户·春屿',
        category: 'PERSON',
        business: '高端私宴',
        memberTier: '尊享会员',
        memberExpiresAt: '2027-10-31',
        maskedContact: '仅授权人员可见',
        ownerName: '许远山',
        remark: '高敏客户示例，不对普通员工开放',
        ownerId: 1,
        departmentId: 0,
        sensitive: true),
    const CrmCustomer(
        id: 'C-005',
        name: '演示企业·北辰咨询',
        category: 'COMPANY',
        business: '线下沙龙',
        memberTier: '企业客户',
        memberExpiresAt: '',
        maskedContact: '企业联系人信息已脱敏',
        ownerName: '唐予宁',
        remark: '开展跨行业交流活动',
        ownerId: 2,
        departmentId: 2),
  ];

  late final List<CrmBenefit> _benefits = [
    const CrmBenefit(
        id: 'B-01',
        customerId: 'C-001',
        title: '演出优先预约',
        total: 4,
        used: 1,
        serviceStatus: 'IN_PROGRESS'),
    const CrmBenefit(
        id: 'B-02',
        customerId: 'C-001',
        title: '专属活动席位',
        total: 2,
        used: 0,
        serviceStatus: 'PENDING'),
    const CrmBenefit(
        id: 'B-03',
        customerId: 'C-003',
        title: '年卡观演次数',
        total: 8,
        used: 3,
        serviceStatus: 'IN_PROGRESS'),
    const CrmBenefit(
        id: 'B-04',
        customerId: 'C-004',
        title: '私宴管家服务',
        total: 2,
        used: 1,
        serviceStatus: 'IN_PROGRESS'),
  ];

  late final List<CrmActivity> _activities = [
    const CrmActivity(
        id: 'A-01',
        customerId: 'C-001',
        kind: 'PERFORMANCE',
        title: '秋季音乐会观演服务',
        status: 'COMPLETED',
        date: '2026-10-18',
        ownerName: '周知夏',
        note: '入场服务已交付',
        participantIds: [8, 12]),
    const CrmActivity(
        id: 'A-02',
        customerId: 'C-001',
        kind: 'SERVICE',
        title: '会员年卡权益确认',
        status: 'IN_PROGRESS',
        date: '2026-11-28',
        ownerName: '林小满',
        note: '等待客户确认档期',
        participantIds: [12]),
    const CrmActivity(
        id: 'A-03',
        customerId: 'C-002',
        kind: 'VISIT',
        title: '企业创新参访',
        status: 'PLANNED',
        date: '2026-12-10',
        ownerName: '苏以安',
        note: '需确认现场协作人员',
        participantIds: [3, 8]),
    const CrmActivity(
        id: 'A-04',
        customerId: 'C-003',
        kind: 'PERFORMANCE',
        title: '演出年卡场次使用',
        status: 'COMPLETED',
        date: '2026-09-06',
        ownerName: '林小满',
        note: '已记录核销',
        participantIds: [12, 13]),
    const CrmActivity(
        id: 'A-05',
        customerId: 'C-004',
        kind: 'BANQUET',
        title: '高端私宴现场交付',
        status: 'PLANNED',
        date: '2027-01-08',
        ownerName: '许远山',
        note: '高敏演示数据',
        participantIds: [1]),
    const CrmActivity(
        id: 'A-07',
        customerId: 'C-001',
        kind: 'MALL',
        title: '商城会员订单归档',
        status: 'COMPLETED',
        date: '2026-11-10',
        ownerName: '周知夏',
        note: '商城订单系统关联示例（非实时同步）',
        participantIds: [8]),
    const CrmActivity(
        id: 'A-06',
        customerId: 'C-005',
        kind: 'SALON',
        title: '企业创新主题沙龙',
        status: 'IN_PROGRESS',
        date: '2026-12-04',
        ownerName: '唐予宁',
        note: '场地与讲师待确认',
        participantIds: [2, 21]),
    const CrmActivity(
        id: 'A-08',
        customerId: 'C-002',
        kind: 'FOLLOW_UP',
        title: '企业参访方案回访',
        status: 'IN_PROGRESS',
        date: '2026-12-16',
        ownerName: '苏以安',
        note:
            '跟进方式：电话\n沟通内容：已向客户介绍参访流程\n客户反馈：需要内部确认\n下次计划：发送正式参访方案\n下次日期：2026-12-18',
        participantIds: [3, 8]),
  ];

  late final List<CrmMallOrder> _mallOrders = [
    const CrmMallOrder(
        id: 'O-1005',
        customerId: 'C-005',
        orderNo: 'PD-20261120-005',
        itemSummary: '企业活动物料 × 1',
        createdAt: '2026-11-20 10:00',
        status: 'COMPLETED',
        amountFen: 80000),
    const CrmMallOrder(
        id: 'O-1001',
        customerId: 'C-001',
        orderNo: 'PD-20261110-001',
        itemSummary: '会员礼盒 × 1',
        createdAt: '2026-11-10 14:20',
        status: 'COMPLETED',
        amountFen: 128000),
    const CrmMallOrder(
        id: 'O-1002',
        customerId: 'C-001',
        orderNo: 'PD-20261021-008',
        itemSummary: '品牌周边套装 × 2',
        createdAt: '2026-10-21 10:15',
        status: 'COMPLETED',
        amountFen: 56800),
    const CrmMallOrder(
        id: 'O-1003',
        customerId: 'C-001',
        orderNo: 'PD-20260908-013',
        itemSummary: '活动限定商品 × 1',
        createdAt: '2026-09-08 18:02',
        status: 'REFUNDED',
        amountFen: 39900),
  ];
  static const _mallSourceOwners = {
    'MALL-DEMO-101': 'C-001',
    'MALL-DEMO-105': 'C-005'
  };
  static const _ticketSourceOwners = {
    'TICKET-DEMO-202': 'C-003',
    'TICKET-DEMO-101': 'C-001'
  };
  final Map<String, List<CrmAuditEntry>> _audit = {};
  final Map<String, List<CrmServiceRequest>> _requests = {};
  final Map<String, List<CrmOfflineOrder>> _offlineOrders = {};
  late final Map<String, List<CrmContact>> _contacts = {
    'C-001': [
      const CrmContact(
          id: 'CT-001',
          customerId: 'C-001',
          name: '星河会员联系人',
          position: '会员本人',
          phone: '138****1201',
          email: 'star***@example.com',
          isPrimary: true)
    ],
    'C-002': [
      const CrmContact(
          id: 'CT-002',
          customerId: 'C-002',
          name: '云杉企业联系人',
          position: '行政负责人',
          phone: '139****2202',
          email: 'contact***@example.com',
          isPrimary: true)
    ],
    'C-003': [
      const CrmContact(
          id: 'CT-003',
          customerId: 'C-003',
          name: '知秋客户',
          position: '个人客户',
          phone: '137****3102',
          email: '',
          isPrimary: true)
    ],
  };
  void _record(
      UserProfile user, String customerId, String action, String summary) {
    (_audit[customerId] ??= []).insert(
        0,
        CrmAuditEntry(
            action: action,
            operatorName: user.name,
            createdAt: _clock().toIso8601String(),
            summary: summary,
            source: 'DEMO'));
  }

  late final List<CrmTicketPass> _ticketPasses = [
    const CrmTicketPass(
        id: 'PASS-101',
        cardNo: 'TICKET-DEMO-101',
        tier: '演出年卡',
        status: 'ACTIVE',
        validFrom: '2026-01-01',
        validUntil: '2027-08-31',
        usedCount: 2,
        totalCount: 6,
        usages: [
          CrmTicketUsage(
              id: 'TU-101',
              eventTitle: '秋季音乐会',
              usedAt: '2026-10-18',
              venue: '星河剧场',
              status: 'USED'),
          CrmTicketUsage(
              id: 'TU-102',
              eventTitle: '会员专场',
              usedAt: '2026-08-12',
              venue: '星河剧场',
              status: 'USED'),
        ]),
    CrmTicketPass(
        id: 'PASS-202',
        cardNo: 'TICKET-DEMO-202',
        tier: '演出年卡',
        status: 'ACTIVE',
        validFrom: '2026-07-01',
        validUntil: '2027-06-30',
        usedCount: 3,
        totalCount: 8,
        usages: const [
          CrmTicketUsage(
              id: 'TU-01',
              eventTitle: '夏日音乐现场',
              usedAt: '2026-08-16',
              venue: '星河剧场',
              status: 'USED'),
          CrmTicketUsage(
              id: 'TU-02',
              eventTitle: '秋季音乐会',
              usedAt: '2026-09-06',
              venue: '城市音乐厅',
              status: 'USED'),
          CrmTicketUsage(
              id: 'TU-03',
              eventTitle: '会员专场演出',
              usedAt: '2026-10-18',
              venue: '星河剧场',
              status: 'USED'),
        ]),
  ];
  late final List<CrmBenefitRedemption> _redemptions = [
    const CrmBenefitRedemption(
        id: 'BR-01',
        benefitId: 'B-01',
        benefitTitle: '演出优先预约',
        redeemedAt: '2026-10-18 15:30',
        operatorName: '周知夏',
        activityTitle: '秋季音乐会观演服务',
        note: '已完成预约'),
    const CrmBenefitRedemption(
        id: 'BR-02',
        benefitId: 'B-03',
        benefitTitle: '年卡观演次数',
        redeemedAt: '2026-09-06 18:00',
        operatorName: '林小满',
        activityTitle: '秋季音乐会',
        note: '现场核销'),
  ];
  late final Map<int, List<CrmContractDocument>> _contractDocs = {
    12: [
      CrmContractDocument(
          id: 'DOC-12-01',
          employeeId: '12',
          fileName: '林小满_劳动合同_演示件.pdf',
          fileType: 'PDF',
          uploadedAt: '2026-01-15',
          status: 'ARCHIVED')
    ],
    8: [
      CrmContractDocument(
          id: 'DOC-8-01',
          employeeId: '8',
          fileName: '周知夏_劳动合同_演示件.pdf',
          fileType: 'PDF',
          uploadedAt: '2026-02-01',
          status: 'ARCHIVED')
    ],
  };

  late final List<EmployeeArchive> _employees = [
    EmployeeArchive(
        id: 12,
        departmentId: 3,
        name: '林小满',
        department: '运营部',
        duty: '会员运营、活动服务',
        role: 'EMPLOYEE',
        accountStatus: disabledUserIds.contains(12) ? 'DISABLED' : 'ACTIVE',
        contractEnd: _dateAfter(18),
        contractArchiveStatus: 'ARCHIVED'),
    EmployeeArchive(
        id: 13,
        departmentId: 3,
        name: '陈星禾',
        department: '运营部',
        duty: '演出活动支持',
        role: 'EMPLOYEE',
        accountStatus: 'ACTIVE',
        contractEnd: _dateAfter(160),
        contractArchiveStatus: 'ARCHIVED'),
    EmployeeArchive(
        id: 8,
        departmentId: 3,
        name: '周知夏',
        department: '运营部',
        duty: '活动统筹、人员协调',
        role: 'TEAM_LEADER',
        accountStatus: 'ACTIVE',
        contractEnd: _dateAfter(9),
        contractArchiveStatus: 'MISSING'),
    EmployeeArchive(
        id: 3,
        departmentId: 3,
        name: '苏以安',
        department: '运营部',
        duty: '企业客户合作',
        role: 'DEPT_MANAGER',
        accountStatus: 'ACTIVE',
        contractEnd: _dateAfter(240),
        contractArchiveStatus: 'ARCHIVED'),
    const EmployeeArchive(
        id: 1,
        departmentId: 0,
        name: '许远山',
        department: '管理层',
        duty: '公司统筹',
        role: 'FOUNDER',
        accountStatus: 'ACTIVE',
        contractEnd: '',
        contractArchiveStatus: 'MISSING'),
    const EmployeeArchive(
        id: 21,
        departmentId: 2,
        name: '顾清禾',
        department: '产品部',
        duty: '产品与活动协作',
        role: 'EMPLOYEE',
        accountStatus: 'ACTIVE',
        contractEnd: '',
        contractArchiveStatus: 'MISSING'),
    EmployeeArchive(
        id: 2,
        departmentId: 2,
        name: '唐予宁',
        department: '产品部',
        duty: '产品与业务协同',
        role: 'DEPT_MANAGER',
        accountStatus: 'ACTIVE',
        contractEnd: _dateAfter(-6),
        contractArchiveStatus: 'ARCHIVED'),
    const EmployeeArchive(
        id: 14,
        departmentId: 3,
        name: '演示离职员工',
        department: '运营部',
        duty: '已离职，档案留存',
        role: 'EMPLOYEE',
        accountStatus: 'DISABLED',
        contractEnd: '2026-01-01',
        contractArchiveStatus: 'ARCHIVED'),
  ];

  static String _dateAfter(int days) {
    final dt = DateTime.now().add(Duration(days: days));
    return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  CrmAccess _access(UserProfile user) => disabledUserIds.contains(user.id)
      ? const CrmAccess()
      : CrmAccess.forUser(user);
  CrmCustomer _customerForUser(UserProfile user, CrmCustomer customer) =>
      _access(user).sensitiveCustomers
          ? customer
          : customer.copyWith(businessCreditCode: '');

  /// Demo records intentionally contain masked phone numbers. Compare only
  /// the last four digits as a possible duplicate; never claim an exact match.
  String? _phoneMatchLabel(String storedPhone, String inputPhone) {
    final inputDigits = inputPhone.replaceAll(RegExp(r'\D'), '');
    final storedDigits = storedPhone.replaceAll(RegExp(r'\D'), '');
    if (inputDigits.length < 7 || storedDigits.length < 4) return null;
    final masked = storedPhone.contains('*') || storedPhone.contains('•');
    if (masked) {
      return inputDigits
              .endsWith(storedDigits.substring(storedDigits.length - 4))
          ? '联系人电话尾号相同（需人工核验）'
          : null;
    }
    return storedDigits == inputDigits ? '联系人电话相同' : null;
  }

  @override
  Future<CrmRevenueSummary> revenueSummary(UserProfile user) async {
    if (!_access(user).revenue) {
      throw const AppFailure('没有营收数据访问权限');
    }
    final now = DateTime.now();
    return CrmRevenueSummary(
        month: '${now.year}-${now.month.toString().padLeft(2, '0')}',
        // Fictional demonstration amounts; never represent real company revenue.
        totalAmountFen: 12864000,
        orderCount: 42,
        byBusinessFen: const {
          '线上商城': 3280000,
          '演出活动': 5164000,
          '高端私宴': 2780000,
          '企业服务': 1640000,
        });
  }

  List<CrmCustomer> _visible(UserProfile user) {
    final access = _access(user);
    if (!access.customers) {
      throw const AppFailure('当前账号没有客户档案访问权限');
    }
    return _customers.where((c) {
      if (user.role.toUpperCase() == 'FOUNDER') {
        return true;
      }
      // Operational staff can view only records assigned to themselves.
      return c.ownerIds.contains(user.id);
    }).toList();
  }

  CrmCustomer _authorizedCustomer(UserProfile user, String id) {
    for (final item in _visible(user)) {
      if (item.id == id) {
        return item;
      }
    }
    throw const AppFailure('无权查看此客户或客户不存在');
  }

  @override
  Future<CrmCustomer> customerById(UserProfile user, String customerId) async =>
      _customerForUser(user, _authorizedCustomer(user, customerId));

  @override
  Future<CrmPage<CrmCustomer>> customers(UserProfile user,
      {String search = '',
      String category = '',
      String business = '',
      int? ownerId,
      String memberStatus = '',
      int? followedWithinDays,
      bool withoutFollowUp = false,
      int page = 1,
      int size = 20}) async {
    final query = search.trim().toLowerCase();
    final now = chinaNow;
    final list = _visible(user).map((customer) {
      final dates = _activities
          .where((a) => a.customerId == customer.id && a.kind == 'FOLLOW_UP')
          .map((a) => DateTime.tryParse(a.date))
          .whereType<DateTime>()
          .toList()
        ..sort((a, b) => b.compareTo(a));
      return CrmCustomer.fromJson({
        ..._customerForUser(user, customer).toJson(),
        'lastFollowUpAt':
            dates.isEmpty ? '' : dates.first.toIso8601String().substring(0, 10)
      });
    }).where((c) {
      final last = DateTime.tryParse(c.lastFollowUpAt);
      final days = last == null
          ? null
          : DateTime(now.year, now.month, now.day)
              .difference(DateTime(last.year, last.month, last.day))
              .inDays;
      return (category.isEmpty || c.category == category) &&
          (business.isEmpty || c.business == business) &&
          (ownerId == null || c.ownerIds.contains(ownerId)) &&
          (memberStatus.isEmpty ||
              !c.isCompany &&
                  c.effectiveMemberStatus.toUpperCase() ==
                      memberStatus.toUpperCase()) &&
          (!withoutFollowUp || last == null) &&
          (followedWithinDays == null ||
              days != null && days >= 0 && days <= followedWithinDays) &&
          (query.isEmpty ||
              '${c.name} ${c.id} ${c.memberTier} ${c.business} ${c.businessCreditCode}'
                  .toLowerCase()
                  .contains(query));
    }).toList();
    list.sort((a, b) => a.id.compareTo(b.id));
    final start = ((page < 1 ? 1 : page) - 1) * size;
    if (start >= list.length) {
      return CrmPage(items: const [], total: list.length, hasMore: false);
    }
    final result = list.skip(start).take(size).toList();
    return CrmPage(
        items: result,
        total: list.length,
        hasMore: start + result.length < list.length);
  }

  @override
  Future<CrmCustomer> createCustomer(UserProfile user,
      {required String name,
      required String category,
      required String business,
      required String tier,
      String remark = '',
      String memberExpiresAt = '',
      String linkedMallMemberId = '',
      String linkedTicketCardId = '',
      String businessCreditCode = '',
      String duplicateOverrideReason = '',
      String duplicateCheckPhone = ''}) async {
    if (!_access(user).createCustomers) {
      throw const AppFailure('没有新增客户的权限');
    }
    if (linkedMallMemberId.isNotEmpty || linkedTicketCardId.isNotEmpty) {
      throw const AppFailure('请先创建档案，再通过业务卡片关联已核验的来源');
    }
    if (!_access(user).editMembership &&
        (memberExpiresAt.isNotEmpty ||
            tier != (category == 'COMPANY' ? '企业客户' : '普通客户'))) {
      throw const AppFailure('没有调整会员资格的权限');
    }
    if (name.trim().length < 2 ||
        name.trim().length > 60 ||
        !const {'PERSON', 'COMPANY'}.contains(category) ||
        (memberExpiresAt.isNotEmpty &&
            DateTime.tryParse(memberExpiresAt) == null)) {
      throw const AppFailure('请填写正确的客户名称、类型及会员日期');
    }
    final duplicateCode = _access(user).sensitiveCustomers
        ? businessCreditCode.trim().toUpperCase()
        : '';
    final visibleCustomers = _visible(user);
    final nameMatches = visibleCustomers
        .any((c) => c.name.trim().toLowerCase() == name.trim().toLowerCase());
    final codeMatches = _access(user).sensitiveCustomers &&
        duplicateCode.isNotEmpty &&
        visibleCustomers
            .any((c) => c.businessCreditCode.toUpperCase() == duplicateCode);
    final phoneMatches = duplicateCheckPhone
                .replaceAll(RegExp(r'\D'), '')
                .length >=
            7 &&
        visibleCustomers.any((c) => (_contacts[c.id] ?? const <CrmContact>[])
            .any((contact) =>
                _phoneMatchLabel(contact.phone, duplicateCheckPhone) != null));
    if ((nameMatches || codeMatches || phoneMatches) &&
        duplicateOverrideReason.trim().length < 4) {
      throw const AppFailure('客户名称、统一社会信用代码或联系人电话可能重复；如确需建档，请填写重复建档原因');
    }
    if (duplicateOverrideReason.trim().isNotEmpty &&
        duplicateOverrideReason.trim().length < 4) {
      throw const AppFailure('重复建档原因至少填写 4 个字符');
    }
    final id = 'C-${(100 + _customers.length + 1)}';
    final item = CrmCustomer(
        id: id,
        name: name.trim(),
        category: category,
        business: business,
        memberTier: tier,
        memberExpiresAt: memberExpiresAt,
        maskedContact: '未录入',
        ownerName: user.name,
        remark: remark.trim(),
        linkedMallMemberId: linkedMallMemberId.trim(),
        linkedTicketCardId: linkedTicketCardId.trim(),
        ownerId: user.id,
        departmentId: user.departmentId ?? 0,
        teamId: user.teamId ?? 0,
        businessCreditCode: duplicateCode);
    _customers.add(item);
    _record(user, item.id, '新增档案',
        '创建客户资料${duplicateOverrideReason.trim().isEmpty ? '' : '；重复建档原因：${duplicateOverrideReason.trim()}'}');
    return item;
  }

  @override
  Future<void> requestCustomerChange(UserProfile user, String customerId,
      {required String name,
      required String business,
      required String remark}) async {
    _authorizedCustomer(user, customerId);
    throw const AppFailure('演示模式不提交真实审批，请连接后端');
  }

  @override
  Future<CrmCustomer> updateCustomer(UserProfile user, String customerId,
      {required String name,
      required String category,
      required String business,
      required String tier,
      required String memberExpiresAt,
      required String linkedMallMemberId,
      required String linkedTicketCardId,
      required String remark,
      String businessCreditCode = ''}) async {
    final access = _access(user);
    if (!access.editCustomers && !access.editMembership) {
      throw const AppFailure('没有编辑客户的权限');
    }
    final current = _authorizedCustomer(user, customerId);
    if (!access.editCustomers &&
        (name.trim() != current.name ||
            category != current.category ||
            business != current.business ||
            remark.trim() != current.remark)) {
      throw const AppFailure('只有会员资格编辑权限，不能修改基本资料');
    }
    if (linkedMallMemberId != current.linkedMallMemberId ||
        linkedTicketCardId != current.linkedTicketCardId) {
      throw const AppFailure('关联来源只能通过独立的核验关联操作调整');
    }
    if (!_access(user).editMembership &&
        (tier != current.memberTier ||
            memberExpiresAt != current.memberExpiresAt)) {
      throw const AppFailure('没有调整会员资格的权限');
    }
    if (category != current.category) {
      throw const AppFailure('客户类型变更需管理员核验');
    }
    if (name.trim().length < 2 ||
        name.trim().length > 60 ||
        (memberExpiresAt.isNotEmpty &&
            DateTime.tryParse(memberExpiresAt) == null)) {
      throw const AppFailure('客户名称或会员到期日期不正确');
    }
    final index = _customers.indexWhere((item) => item.id == customerId);
    if (index < 0) {
      throw const AppFailure('客户不存在');
    }
    final updated = current.copyWith(
        name: name.trim(),
        category: category,
        business: business,
        memberTier: tier,
        memberExpiresAt: memberExpiresAt,
        linkedMallMemberId: linkedMallMemberId.trim(),
        linkedTicketCardId: linkedTicketCardId.trim(),
        remark: remark.trim(),
        businessCreditCode: access.sensitiveCustomers
            ? businessCreditCode.trim().toUpperCase()
            : current.businessCreditCode);
    _customers[index] = updated;
    _record(
        user,
        customerId,
        '编辑档案',
        [
          if (current.name != updated.name) '名称',
          if (current.business != updated.business) '主要业务',
          if (current.memberTier != updated.memberTier) '会员等级',
          if (current.memberExpiresAt != updated.memberExpiresAt) '会员期限',
          if (current.remark != updated.remark) '备注',
        ].join('、'));
    return _customerForUser(user, updated);
  }

  @override
  Future<List<CrmCandidate>> ownerOptions(UserProfile user) async {
    final visible = _visible(user);
    final eligible = _employees
        .where((employee) =>
            visible.any((customer) => _eligibleOwner(customer, employee)))
        .toList();
    return eligible
        .map((employee) => CrmCandidate(
            id: '${employee.id}',
            label: employee.name,
            detail: employee.department))
        .toList()
      ..sort((a, b) => a.label.compareTo(b.label));
  }

  @override
  Future<List<CrmContact>> contacts(UserProfile user, String customerId) async {
    _authorizedCustomer(user, customerId);
    if (!_access(user).contacts) throw const AppFailure('没有查看客户联系人的权限');
    return List<CrmContact>.unmodifiable(
        (_contacts[customerId] ?? const <CrmContact>[])
            .map((contact) => crmContactForUser(user, contact)));
  }

  @override
  Future<CrmContact> saveContact(UserProfile user, String customerId,
      {String? contactId,
      required String name,
      String position = '',
      String phone = '',
      String email = '',
      String note = '',
      bool isPrimary = false,
      bool active = true}) async {
    _authorizedCustomer(user, customerId);
    if (!_access(user).manageContacts) throw const AppFailure('没有编辑客户联系人的权限');
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanEmail = email.trim();
    if (cleanName.length < 2 ||
        cleanName.length > 40 ||
        position.trim().length > 60 ||
        cleanPhone.length > 30 ||
        cleanEmail.length > 100 ||
        note.trim().length > 200) {
      throw const AppFailure('请检查联系人姓名、职务、电话、邮箱及备注长度');
    }
    if (cleanEmail.isNotEmpty &&
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(cleanEmail)) {
      throw const AppFailure('邮箱格式不正确');
    }
    final rows = _contacts[customerId] ??= <CrmContact>[];
    final index = contactId == null
        ? -1
        : rows.indexWhere((item) => item.id == contactId);
    if (contactId != null && index < 0) {
      throw const AppFailure('联系人不存在或不属于当前客户');
    }
    if (isPrimary && !active) throw const AppFailure('停用联系人不能设为主要联系人');
    if (isPrimary) {
      for (var i = 0; i < rows.length; i++) {
        final old = rows[i];
        rows[i] = CrmContact(
            id: old.id,
            customerId: old.customerId,
            name: old.name,
            position: old.position,
            phone: old.phone,
            email: old.email,
            note: old.note,
            status: old.status,
            isPrimary: false);
      }
    }
    final previous = index >= 0 ? rows[index] : null;
    final maskedPhone = cleanPhone.contains('*') ||
        cleanPhone.contains('•') ||
        cleanPhone.contains('隐藏') ||
        cleanPhone.contains('已脱敏');
    final maskedEmail = cleanEmail.contains('*') ||
        cleanEmail.contains('•') ||
        cleanEmail.contains('隐藏') ||
        cleanEmail.contains('已脱敏');
    final item = CrmContact(
        id: contactId ?? 'CT-DEMO-${++_contactSequence}',
        customerId: customerId,
        name: cleanName,
        position: position.trim(),
        // Do not replace stored values with a masked value returned by a
        // permission-limited API response when the user edits another field.
        phone: !_access(user).sensitiveCustomers
            ? (previous?.phone ?? '')
            : (previous != null && maskedPhone ? previous.phone : cleanPhone),
        email: !_access(user).sensitiveCustomers
            ? (previous?.email ?? '')
            : (previous != null && maskedEmail ? previous.email : cleanEmail),
        note: note.trim(),
        status: active ? 'ACTIVE' : 'INACTIVE',
        isPrimary: isPrimary && active);
    if (index < 0) {
      rows.add(item);
    } else {
      rows[index] = item;
    }
    // If the primary contact is deactivated or unselected, promote the first
    // remaining active contact so the account does not lose its main contact.
    if (!rows.any((contact) => contact.isPrimary && contact.active)) {
      final first = rows.indexWhere((contact) => contact.active);
      if (first >= 0) {
        final old = rows[first];
        rows[first] = CrmContact(
            id: old.id,
            customerId: old.customerId,
            name: old.name,
            position: old.position,
            phone: old.phone,
            email: old.email,
            note: old.note,
            status: old.status,
            isPrimary: true);
      }
    }
    _record(user, customerId, contactId == null ? '新增联系人' : '更新联系人',
        '${item.name}${item.isPrimary ? '（主要联系人）' : ''}${item.active ? '' : '（已停用）'}');
    return crmContactForUser(user, item);
  }

  @override
  Future<List<CrmDuplicateMatch>> findPotentialDuplicates(UserProfile user,
      {required String name,
      String phone = '',
      String businessCreditCode = ''}) async {
    if (!_access(user).createCustomers) throw const AppFailure('没有客户查重权限');
    final normalizedName =
        name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final normalizedPhone = phone.replaceAll(RegExp(r'\D'), '');
    final normalizedCode = businessCreditCode.trim().toUpperCase();
    final matches = <CrmDuplicateMatch>[];
    for (final customer in _visible(user)) {
      final fields = <String>[];
      if (normalizedName.isNotEmpty &&
          customer.name.toLowerCase().replaceAll(RegExp(r'\s+'), '') ==
              normalizedName) {
        fields.add('客户名称相同');
      }
      if (_access(user).sensitiveCustomers &&
          normalizedCode.isNotEmpty &&
          customer.businessCreditCode.toUpperCase() == normalizedCode) {
        fields.add('统一社会信用代码相同');
      }
      if (normalizedPhone.length >= 7) {
        for (final contact
            in (_contacts[customer.id] ?? const <CrmContact>[])) {
          final matchLabel = _phoneMatchLabel(contact.phone, phone);
          if (matchLabel != null) {
            fields.add(matchLabel);
            break;
          }
        }
      }
      if (fields.isNotEmpty) {
        matches.add(CrmDuplicateMatch(
          customer: _customerForUser(user, customer),
          matchedFields: fields,
        ));
      }
    }
    return matches;
  }

  @override
  Future<List<CrmFollowUpReminder>> followUpReminders(UserProfile user) async {
    final visible = _visible(user);
    final customerMap = {for (final customer in visible) customer.id: customer};
    final rows = <CrmFollowUpReminder>[];
    for (final activity in _activities.where((item) =>
        item.kind == 'FOLLOW_UP' &&
        !const {'COMPLETED', 'CANCELLED'}.contains(item.status))) {
      final customer = customerMap[activity.customerId];
      if (customer == null) continue;
      final note = CrmFollowUpNote.parse(activity.note);
      if (note.nextDate.isEmpty || DateTime.tryParse(note.nextDate) == null) {
        continue;
      }
      rows.add(CrmFollowUpReminder(
          activityId: activity.id,
          customerId: customer.id,
          customerName: customer.name,
          title: activity.title,
          dueDate: note.nextDate,
          nextPlan: note.nextPlan,
          status: activity.status,
          ownerName: activity.ownerName));
    }
    final now = chinaNow;
    final cutoff = DateTime(now.year, now.month, now.day)
        .add(const Duration(days: CrmFollowUpReminder.reminderDays));
    rows.removeWhere((item) {
      final due = DateTime.tryParse(item.dueDate);
      return due == null ||
          DateTime(due.year, due.month, due.day).isAfter(cutoff);
    });
    rows.sort((a, b) => a.dueDate.compareTo(b.dueDate));
    return rows;
  }

  @override
  Future<CrmPage<CrmActivity>> searchCustomerFollowUps(
      UserProfile user, String customerId,
      {String search = '', int page = 1, int size = 20}) async {
    _authorizedCustomer(user, customerId);
    final allRows = _activities
        .where((activity) =>
            activity.customerId == customerId && activity.kind == 'FOLLOW_UP')
        .map(_withStaffNames)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final query = search.trim().toLowerCase();
    final filtered = allRows
        .where((activity) =>
            query.isEmpty ||
            '${activity.title} ${activity.date} ${activity.note} ${activity.ownerName} ${activity.status} ${crmStatusLabel(activity.status)}'
                .toLowerCase()
                .contains(query))
        .toList();
    final start = ((page < 1 ? 1 : page) - 1) * size;
    if (start >= filtered.length) {
      return CrmPage(items: const [], total: filtered.length, hasMore: false);
    }
    final items = filtered.skip(start).take(size).toList();
    return CrmPage(
        items: items,
        total: filtered.length,
        hasMore: start + items.length < filtered.length);
  }

  @override
  Future<List<CrmBenefit>> benefits(UserProfile user, String customerId) async {
    _authorizedCustomer(user, customerId);
    return _benefits.where((e) => e.customerId == customerId).toList();
  }

  @override
  Future<CrmBenefit> consumeBenefit(UserProfile user, String benefitId,
      {String activityTitle = '', String note = ''}) async {
    if (!_access(user).redeemBenefits) {
      throw const AppFailure('没有登记权益核销的权限');
    }
    final idx = _benefits.indexWhere((b) => b.id == benefitId);
    if (idx < 0) {
      throw const AppFailure('权益不存在');
    }
    final benefit = _benefits[idx];
    _authorizedCustomer(user, benefit.customerId);
    if (benefit.remaining <= 0) {
      throw const AppFailure('权益已用完，不能重复核销');
    }
    if (benefit.title.contains('年卡')) {
      final customer = _authorizedCustomer(user, benefit.customerId);
      final matches = _ticketPasses.where((p) =>
          p.cardNo == customer.linkedTicketCardId &&
          _ticketSourceOwners[p.cardNo] == customer.id);
      final pass = matches.isEmpty ? null : matches.first;
      if (pass == null ||
          !pass.canRedeemAt(_clock()) ||
          customer.annualCardRemaining <= 0) {
        throw const AppFailure('年卡未核验、已过期或次数不足，请联系负责人');
      }
      // No await between mutation and consistency checks in the demo store.
      if (_benefits[idx].remaining <= 0 ||
          _benefits[idx].used != benefit.used) {
        throw const AppFailure('权益已更新，请刷新后重试');
      }
    }
    final updated = benefit.useOne();
    _benefits[idx] = updated;
    _redemptions.insert(
        0,
        CrmBenefitRedemption(
            id: 'BR-${100 + _redemptions.length + 1}',
            benefitId: benefit.id,
            benefitTitle: benefit.title,
            redeemedAt: DateTime.now().toIso8601String(),
            operatorName: user.name,
            activityTitle:
                activityTitle.trim().isEmpty ? '会员权益核销' : activityTitle.trim(),
            note: note.trim()));
    // Annual-pass counters and entitlement consumption must stay consistent.
    if (benefit.title.contains('年卡')) {
      final cIndex = _customers.indexWhere((c) => c.id == benefit.customerId);
      if (cIndex >= 0) {
        final customer = _customers[cIndex];
        _customers[cIndex] = CrmCustomer.fromJson({
          ...customer.toJson(),
          'annualCardUsed': customer.annualCardUsed + 1,
        });
        final passIndex = _ticketPasses.indexWhere((pass) =>
            pass.cardNo == customer.linkedTicketCardId &&
            _ticketSourceOwners[pass.cardNo] == customer.id);
        if (passIndex >= 0) {
          final pass = _ticketPasses[passIndex];
          final now = DateTime.now();
          final usage = CrmTicketUsage(
              id: 'TU-${now.microsecondsSinceEpoch}',
              eventTitle: activityTitle.trim().isEmpty
                  ? '会员年卡权益核销'
                  : activityTitle.trim(),
              usedAt:
                  '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
              venue: '',
              status: 'USED');
          _ticketPasses[passIndex] = CrmTicketPass(
              id: pass.id,
              cardNo: pass.cardNo,
              tier: pass.tier,
              status: pass.status,
              validFrom: pass.validFrom,
              validUntil: pass.validUntil,
              usedCount: pass.usedCount + 1,
              totalCount: pass.totalCount,
              usages: [usage, ...pass.usages]);
        }
      }
    }
    _record(user, benefit.customerId, '权益核销', benefit.title);
    return updated;
  }

  CrmActivity _withStaffNames(CrmActivity a) => CrmActivity(
        id: a.id,
        customerId: a.customerId,
        kind: a.kind,
        title: a.title,
        status: a.status,
        date: a.date,
        ownerName: a.ownerName,
        note: a.note,
        participantIds: a.participantIds,
        participantNames: a.participantIds.map((id) {
          for (final employee in _employees) {
            if (employee.id == id) {
              return employee.name;
            }
          }
          return '员工#$id';
        }).toList(),
      );
  @override
  Future<List<CrmBenefitRedemption>> benefitRedemptions(
      UserProfile user, String customerId) async {
    _authorizedCustomer(user, customerId);
    return _redemptions
        .where((item) => _benefits.any((benefit) =>
            benefit.id == item.benefitId && benefit.customerId == customerId))
        .toList()
      ..sort((a, b) => b.redeemedAt.compareTo(a.redeemedAt));
  }

  @override
  Future<List<CrmMallOrder>> mallOrders(
      UserProfile user, String customerId) async {
    if (!_access(user).mallOrders) {
      throw const AppFailure('当前账号没有商城订单查看权限');
    }
    final customer = _authorizedCustomer(user, customerId);
    if (_mallSourceOwners[customer.linkedMallMemberId] != customer.id) {
      return const [];
    }
    return _mallOrders.where((order) => order.customerId == customerId).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<CrmTicketPass?> ticketPass(UserProfile user, String customerId) async {
    final customer = _authorizedCustomer(user, customerId);
    if (_ticketSourceOwners[customer.linkedTicketCardId] != customer.id) {
      return null;
    }
    for (final pass in _ticketPasses) {
      if (pass.cardNo == customer.linkedTicketCardId) {
        return pass;
      }
    }
    return null;
  }

  @override
  Future<List<CrmActivity>> customerActivities(
      UserProfile user, String customerId) async {
    _authorizedCustomer(user, customerId);
    return _activities
        .where((e) => e.customerId == customerId)
        .map(_withStaffNames)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  @override
  Future<List<CrmActivity>> customerFollowUps(
      UserProfile user, String customerId) async {
    final rows = await customerActivities(user, customerId);
    return rows.where((a) => a.kind == 'FOLLOW_UP').take(20).toList();
  }

  @override
  Future<CrmActivity> addActivity(UserProfile user,
      {required String customerId,
      required String kind,
      required String title,
      required String date,
      required String status,
      required List<int> participantIds,
      String note = ''}) async {
    if (!_access(user).writeActivities) {
      throw const AppFailure('没有新增业务记录的权限');
    }
    final customer = _authorizedCustomer(user, customerId);
    _validateParticipants(user, customer, participantIds);
    if (!const {
          'PERFORMANCE',
          'BANQUET',
          'VISIT',
          'SALON',
          'SERVICE',
          'FOLLOW_UP'
        }.contains(kind) ||
        !const {'PLANNED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED'}
            .contains(status)) {
      throw const AppFailure('不支持该业务类型或状态');
    }
    if (title.trim().length < 2 ||
        title.trim().length > 100 ||
        DateTime.tryParse(date) == null) {
      throw const AppFailure('请填写业务名称（2–100 字）及有效日期');
    }
    final record = CrmActivity(
        id: 'A-${100 + _activities.length + 1}',
        customerId: customerId,
        kind: kind,
        title: title.trim(),
        date: date,
        status: status,
        ownerName: user.name,
        note: note.trim(),
        participantIds: participantIds.toSet().toList());
    _activities.add(record);
    _record(user, customerId, '新增业务记录', record.title);
    return _withStaffNames(record);
  }

  int _demoTeam(int id) => const {8: 8, 12: 8, 13: 8, 21: 5, 22: 5}[id] ?? 0;
  bool _eligibleOwner(CrmCustomer customer, EmployeeArchive employee) {
    return employee.active &&
        !disabledUserIds.contains(employee.id) &&
        employee.departmentId == customer.departmentId &&
        const {'EMPLOYEE', 'TEAM_LEADER', 'DEPT_MANAGER', 'FOUNDER'}
            .contains(employee.role);
  }

  void _validateParticipants(
      UserProfile user, CrmCustomer customer, List<int> ids,
      {List<int> historical = const []}) {
    for (final id in ids) {
      if (historical.contains(id)) {
        continue;
      }
      if (!_employees.any((e) =>
          e.id == id &&
          e.active &&
          !disabledUserIds.contains(e.id) &&
          (id == user.id ||
              (_eligibleOwner(customer, e) &&
                  (!const {'TEAM_LEADER', 'EMPLOYEE'}.contains(user.role) ||
                      (user.teamId != null &&
                          user.teamId == _demoTeam(e.id))))))) {
        throw const AppFailure('参与人员必须是在职且属于授权协作范围');
      }
    }
  }

  @override
  Future<List<CrmCandidate>> candidates(
      UserProfile user, String customerId, String type,
      {String search = ''}) async {
    final c = _authorizedCustomer(user, customerId);
    final access = _access(user);
    final List<CrmCandidate> rows;
    if (type == 'OWNER') {
      if (!access.assignOwners) {
        throw const AppFailure('没有分配负责人的权限');
      }
      rows = _employees
          .where((e) => _eligibleOwner(c, e))
          .map((e) =>
              CrmCandidate(id: '${e.id}', label: e.name, detail: e.department))
          .toList();
    } else if (type == 'MALL' || type == 'TICKET') {
      if (!access.linkSources) {
        throw const AppFailure('没有关联业务来源的权限');
      }
      final owners = type == 'MALL' ? _mallSourceOwners : _ticketSourceOwners;
      rows = owners.entries
          .where((e) =>
              e.value == customerId &&
              !_customers.any((other) =>
                  other.id != customerId &&
                  (type == 'MALL'
                          ? other.linkedMallMemberId
                          : other.linkedTicketCardId) ==
                      e.key))
          .map((e) => CrmCandidate(
              id: e.key, label: e.key, detail: '已核验归属 · ${c.name}'))
          .toList();
    } else {
      throw const AppFailure('不支持的候选类型');
    }
    final q = search.trim().toLowerCase();
    return rows
        .where((e) => '${e.label} ${e.id}'.toLowerCase().contains(q))
        .take(20)
        .toList();
  }

  @override
  Future<CrmCustomer> linkSource(
      UserProfile user, String customerId, String type, String sourceId) async {
    if (!_access(user).linkSources ||
        !const {'MALL', 'TICKET'}.contains(type)) {
      throw const AppFailure('没有关联权限或来源类型错误');
    }
    final c = _authorizedCustomer(user, customerId);
    final owners = type == 'MALL' ? _mallSourceOwners : _ticketSourceOwners;
    if (owners[sourceId] != c.id ||
        _customers.any((other) =>
            other.id != c.id &&
            (type == 'MALL'
                    ? other.linkedMallMemberId
                    : other.linkedTicketCardId) ==
                sourceId)) {
      throw const AppFailure('来源不存在、归属不符或已关联其他客户');
    }
    final previous =
        type == 'MALL' ? c.linkedMallMemberId : c.linkedTicketCardId;
    if (previous.isNotEmpty && previous != sourceId) {
      throw const AppFailure('已有来源关联，请由管理员核验后处理更正');
    }
    var updated = c.copyWith(
        linkedMallMemberId: type == 'MALL' ? sourceId : null,
        linkedTicketCardId: type == 'TICKET' ? sourceId : null);
    if (type == 'TICKET') {
      final pass = _ticketPasses.firstWhere((p) => p.cardNo == sourceId);
      updated = CrmCustomer.fromJson({
        ...updated.toJson(),
        'annualCardLimit': pass.totalCount,
        'annualCardUsed': pass.usedCount
      });
      if (!_benefits
          .any((b) => b.customerId == c.id && b.title.contains('年卡'))) {
        _benefits.add(CrmBenefit(
            id: 'B-PASS-${pass.id}',
            customerId: c.id,
            title: '年卡观演次数',
            total: pass.totalCount,
            used: pass.usedCount,
            serviceStatus: pass.remaining == 0 ? 'COMPLETED' : 'IN_PROGRESS'));
      }
    }
    _customers[_customers.indexWhere((e) => e.id == c.id)] = updated;
    _record(user, c.id, type == 'MALL' ? '关联商城会员' : '关联演出年卡', sourceId);
    return _customerForUser(user, updated);
  }

  @override
  Future<CrmCustomer> assignOwner(
          UserProfile user, String customerId, int ownerId) =>
      assignOwners(user, customerId, [ownerId]);

  @override
  Future<CrmCustomer> assignOwners(
      UserProfile user, String customerId, List<int> ownerIds,
      {String handoverNote = ''}) async {
    if (!_access(user).assignOwners) {
      throw const AppFailure('没有分配负责人的权限');
    }
    final c = _authorizedCustomer(user, customerId);
    final ids = ownerIds.toSet().toList();
    if (handoverNote.trim().length > 200) {
      throw const AppFailure('交接说明不能超过 200 字');
    }
    if (ids.isEmpty || ids.any((id) => id <= 0)) {
      throw const AppFailure('请至少选择一位负责人');
    }
    final names = <String>[];
    for (final id in ids) {
      final match = _employees.where((e) => e.id == id && _eligibleOwner(c, e));
      if (match.isEmpty) {
        throw const AppFailure('负责人不在授权范围或已停用，请重新选择');
      }
      names.add(match.first.name);
    }
    // Keep the legacy primary-owner/team fields for older consumers.
    final updated = CrmCustomer.fromJson({
      ...c.toJson(),
      'ownerId': ids.first,
      'ownerName': names.first,
      'ownerIds': ids,
      'ownerNames': names,
      'teamId': _demoTeam(ids.first)
    });
    _customers[_customers.indexWhere((e) => e.id == c.id)] = updated;
    _record(user, c.id, '分配负责人',
        '${c.ownersLabel} → ${updated.ownersLabel}${handoverNote.trim().isEmpty ? '' : '；交接说明：${handoverNote.trim()}'}');
    return _customerForUser(user, updated);
  }

  @override
  Future<CrmActivity> updateActivity(
      UserProfile user, String customerId, String activityId,
      {required String title,
      required String date,
      required String status,
      required List<int> participantIds,
      required String note}) async {
    if (!_access(user).writeActivities) {
      throw const AppFailure('没有编辑业务记录的权限');
    }
    final c = _authorizedCustomer(user, customerId);
    final index = _activities
        .indexWhere((a) => a.id == activityId && a.customerId == c.id);
    if (index < 0) {
      throw const AppFailure('业务记录不存在');
    }
    final old = _activities[index];
    if (!const {'FOUNDER', 'DEPT_MANAGER', 'OPERATIONS_PARTNER'}
            .contains(user.role) &&
        !user.permissions.contains('CRM_ACTIVITY_MANAGE') &&
        !old.participantIds.contains(user.id)) {
      throw const AppFailure('仅业务参与人员或授权主管可修改该业务记录');
    }
    if (old.kind == 'MALL' ||
        const {'COMPLETED', 'CANCELLED'}.contains(old.status)) {
      throw const AppFailure('外部订单或已结束记录不可直接修改');
    }
    if (title.trim().length < 2 ||
        title.trim().length > 100 ||
        DateTime.tryParse(date) == null ||
        !const {'PLANNED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED'}
            .contains(status) ||
        (old.status == 'IN_PROGRESS' && status == 'PLANNED')) {
      throw const AppFailure('业务信息或进度不合法');
    }
    _validateParticipants(user, c, participantIds,
        historical: old.participantIds);
    final updated = CrmActivity(
        id: old.id,
        customerId: c.id,
        kind: old.kind,
        title: title.trim(),
        status: status,
        date: date,
        ownerName: old.ownerName,
        note: note.trim(),
        participantIds: participantIds.toSet().toList());
    _activities[index] = updated;
    _record(user, c.id, '更新业务记录',
        '${old.title}：${crmStatusLabel(old.status)} → ${crmStatusLabel(status)}');
    return _withStaffNames(updated);
  }

  @override
  Future<List<CrmAuditEntry>> audit(UserProfile user, String customerId) async {
    _authorizedCustomer(user, customerId);
    if (!_access(user).auditRead) {
      throw const AppFailure('没有查看修改历史的权限');
    }
    return List<CrmAuditEntry>.unmodifiable(
        (_audit[customerId] ?? []).take(20));
  }

  @override
  Future<List<CrmOfflineOrder>> offlineOrders(
      UserProfile user, String customerId) async {
    _authorizedCustomer(user, customerId);
    if (!_access(user).offlineOrderRead) {
      throw const AppFailure('没有线下订单查看权限');
    }
    return List<CrmOfflineOrder>.unmodifiable(
        (_offlineOrders[customerId] ?? []).take(20));
  }

  @override
  Future<CrmOfflineOrder> saveOfflineOrder(UserProfile user, String customerId,
      {String? orderId,
      required String referenceNo,
      required String summary,
      required String date,
      required int amountFen,
      required String note}) async {
    _authorizedCustomer(user, customerId);
    if (!_access(user).offlineOrderWrite) {
      throw const AppFailure('没有线下订单登记权限');
    }
    final reference = referenceNo.trim();
    if (reference.isEmpty ||
        reference.length > 60 ||
        summary.trim().length < 2 ||
        summary.trim().length > 100 ||
        amountFen <= 0 ||
        amountFen > 9999999999 ||
        DateTime.tryParse(date) == null ||
        note.length > 200) {
      throw const AppFailure('请核对单据编号、项目、日期及金额');
    }
    if (_offlineOrders.values.expand((rows) => rows).any((o) =>
        o.id != orderId &&
        o.referenceNo.toUpperCase() == reference.toUpperCase())) {
      throw const AppFailure('该线下单据编号已登记，不可重复录入');
    }
    final rows = _offlineOrders[customerId] ??= [];
    final index =
        orderId == null ? -1 : rows.indexWhere((o) => o.id == orderId);
    if (orderId != null &&
        (index < 0 ||
            rows[index].status != 'PENDING' ||
            (rows[index].operatorId != user.id && !_access(user).auditRead))) {
      throw const AppFailure('仅允许原登记人或授权主管修改尚未审核的线下单据');
    }
    final old = index < 0 ? null : rows[index];
    final item = CrmOfflineOrder(
        id: old?.id ?? 'OFF-${DateTime.now().microsecondsSinceEpoch}',
        referenceNo: reference,
        summary: summary.trim(),
        date: date,
        note: note.trim(),
        status: 'PENDING',
        operatorName: old?.operatorName ?? user.name,
        operatorId: old?.operatorId ?? user.id,
        amountFen: amountFen);
    if (index < 0) {
      rows.insert(0, item);
    } else {
      rows[index] = item;
    }
    _record(user, customerId, index < 0 ? '登记线下订单' : '更正待审核线下订单', reference);
    return item;
  }

  @override
  Future<List<CrmServiceRequest>> serviceRequests(
      UserProfile user, String customerId) async {
    _authorizedCustomer(user, customerId);
    final access = _access(user);
    if (!access.requestBenefitChanges &&
        !access.requestReversal &&
        !access.requestRenewal &&
        !access.auditRead) {
      throw const AppFailure('没有业务申请查看权限');
    }
    return List<CrmServiceRequest>.unmodifiable((_requests[customerId] ?? [])
        .where((r) =>
            access.auditRead ||
            r.operatorId == user.id &&
                ((r.type == 'BENEFIT_CONFIG' && access.requestBenefitChanges) ||
                    (r.type == 'REDEMPTION_REVERSAL' &&
                        access.requestReversal) ||
                    (r.type == 'TICKET_RENEWAL' && access.requestRenewal)))
        .take(20));
  }

  @override
  Future<CrmServiceRequest> submitServiceRequest(UserProfile user,
      String customerId, String type, String targetId, String reason) async {
    final c = _authorizedCustomer(user, customerId);
    final access = _access(user);
    if (reason.trim().length < 4 || reason.trim().length > 200) {
      throw const AppFailure('请填写 4–200 字申请说明');
    }
    switch (type) {
      case 'BENEFIT_CONFIG':
        if (!access.requestBenefitChanges ||
            targetId.isNotEmpty &&
                !_benefits
                    .any((b) => b.id == targetId && b.customerId == c.id)) {
          throw const AppFailure('没有配置申请权限或权益归属不符');
        }
        break;
      case 'REDEMPTION_REVERSAL':
        if (!access.requestReversal ||
            !_redemptions.any((r) =>
                r.id == targetId &&
                _benefits
                    .any((b) => b.id == r.benefitId && b.customerId == c.id))) {
          throw const AppFailure('没有纠错权限或流水归属不符');
        }
        break;
      case 'TICKET_RENEWAL':
        if (!access.requestRenewal ||
            c.linkedTicketCardId.isEmpty ||
            !_ticketPasses.any((p) =>
                p.id == targetId &&
                p.cardNo == c.linkedTicketCardId &&
                _ticketSourceOwners[p.cardNo] == c.id)) {
          throw const AppFailure('没有续期申请权限或年卡归属不符');
        }
        break;
      default:
        throw const AppFailure('不支持该申请类型');
    }
    final rows = _requests[c.id] ??= [];
    if (rows.any((r) =>
        r.type == type && r.targetId == targetId && r.status == 'PENDING')) {
      throw const AppFailure('已有待审核申请，请勿重复提交');
    }
    final record = CrmServiceRequest(
        id: 'REQ-${DateTime.now().microsecondsSinceEpoch}',
        type: type,
        targetId: targetId,
        reason: reason.trim(),
        status: 'PENDING',
        operatorName: user.name,
        operatorId: user.id,
        createdAt: _clock().toIso8601String(),
        source: 'DEMO');
    rows.insert(0, record);
    _record(user, c.id, crmRequestLabel(type), '已提交申请，等待审核');
    return record;
  }

  bool _employeeVisible(UserProfile user, EmployeeArchive e) {
    final access = _access(user);
    if (!access.employees) {
      return false;
    }
    if (user.role == 'FOUNDER' ||
        user.role == 'HR_ADMIN' ||
        user.permissions.contains('HR_ALL_READ')) {
      return true;
    }
    return e.departmentId == user.departmentId;
  }

  @override
  Future<CrmPage<EmployeeArchive>> employees(UserProfile user,
      {String search = '',
      bool expiringOnly = false,
      int page = 1,
      int size = 20}) async {
    if (!_access(user).employees) {
      throw const AppFailure('没有人员档案访问权限');
    }
    final query = search.trim().toLowerCase();
    final now = DateTime.now();
    final list = _employees
        .where((e) =>
            _employeeVisible(user, e) &&
            (!expiringOnly || e.contractExpiring(now)) &&
            (query.isEmpty ||
                '${e.name} ${e.department} ${e.duty}'
                    .toLowerCase()
                    .contains(query)))
        .toList();
    final start = ((page < 1 ? 1 : page) - 1) * size;
    if (start >= list.length) {
      return CrmPage(items: const [], total: list.length, hasMore: false);
    }
    final result = list.skip(start).take(size).toList();
    return CrmPage(
        items: result,
        total: list.length,
        hasMore: start + result.length < list.length);
  }

  @override
  Future<EmployeeArchive> createEmployee(UserProfile user,
      {required String name,
      required String department,
      required String duty,
      required String contractEnd}) async {
    if (!_access(user).editEmployees) {
      throw const AppFailure('没有新增员工档案的权限');
    }
    if (name.trim().length < 2 ||
        department.trim().isEmpty ||
        duty.trim().isEmpty ||
        (contractEnd.isNotEmpty && DateTime.tryParse(contractEnd) == null)) {
      throw const AppFailure('请填写完整姓名、部门、岗位职责及正确的合同日期');
    }
    final next =
        _employees.map((e) => e.id).reduce((a, b) => a > b ? a : b) + 1;
    final record = EmployeeArchive(
        id: next,
        departmentId: user.departmentId ?? 0,
        name: name.trim(),
        department: department.trim(),
        duty: duty.trim(),
        role: 'EMPLOYEE',
        accountStatus: 'ACTIVE',
        contractEnd: contractEnd,
        contractArchiveStatus: 'MISSING');
    _employees.add(record);
    return record;
  }

  @override
  Future<List<CrmContractDocument>> contractDocuments(
      UserProfile user, int employeeId) async {
    if (!_access(user).contracts) {
      throw const AppFailure('没有查看劳动合同材料的权限');
    }
    final exists = _employees.any((employee) =>
        employee.id == employeeId && _employeeVisible(user, employee));
    if (!exists) {
      throw const AppFailure('无权查看该员工的合同材料');
    }
    return List<CrmContractDocument>.unmodifiable(
        _contractDocs[employeeId] ?? const []);
  }

  @override
  Future<CrmContractDocument> uploadContractDocument(
      UserProfile user, int employeeId,
      {required String filePath, required String fileName}) async {
    if (!_access(user).editEmployees || !_access(user).contracts) {
      throw const AppFailure('没有上传劳动合同材料的权限');
    }
    final index = _employees.indexWhere((employee) =>
        employee.id == employeeId && _employeeVisible(user, employee));
    if (index < 0) {
      throw const AppFailure('无权修改该员工档案');
    }
    final extension = fileName.split('.').last.toUpperCase();
    if (!const {'PDF', 'DOC', 'DOCX', 'JPG', 'JPEG', 'PNG'}
        .contains(extension)) {
      throw const AppFailure('仅支持 PDF、Word 或图片格式的合同文件');
    }
    final document = CrmContractDocument(
        id: 'DOC-$employeeId-${DateTime.now().microsecondsSinceEpoch}',
        employeeId: '$employeeId',
        fileName: fileName,
        fileType: extension,
        uploadedAt: DateTime.now().toIso8601String(),
        status: 'ARCHIVED');
    _contractDocs
        .putIfAbsent(employeeId, () => <CrmContractDocument>[])
        .insert(0, document);
    _employees[index] =
        _employees[index].copyWith(contractArchiveStatus: 'ARCHIVED');
    return document;
  }

  @override
  Future<List<CrmActivity>> employeeActivities(
      UserProfile user, int employeeId) async {
    final exists =
        _employees.any((e) => e.id == employeeId && _employeeVisible(user, e));
    if (!exists) {
      throw const AppFailure('无权查看该员工的业务参与记录');
    }
    final accessibleCustomers = _access(user).customers
        ? _visible(user).map((e) => e.id).toSet()
        : <String>{};
    return _activities
        .where((a) =>
            a.participantIds.contains(employeeId) &&
            accessibleCustomers.contains(a.customerId))
        .map(_withStaffNames)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }
}

/// Proposed V2 endpoints. They are NOT implemented in the existing backend.
/// Errors are surfaced; production mode never falls back to demo records.
class ApiCrmGateway implements CrmGateway {
  final String baseUrl;
  final http.Client client;
  final FlutterSecureStorage store;
  ApiCrmGateway(
      {required this.baseUrl, http.Client? client, FlutterSecureStorage? store})
      : client = client ?? http.Client(),
        store = store ?? const FlutterSecureStorage();

  Future<dynamic> _request(String method, String path,
      {Map<String, String>? query, Object? data, String? notFoundMessage}) async {
    final token = await store.read(key: 'pandora_access_token');
    if (token == null || token.isEmpty) {
      throw const AppFailure('登录已失效，请重新登录');
    }
    final url = '${baseUrl.replaceFirst(RegExp(r'/$'), '')}$path';
    final uri = Uri.parse(url).replace(queryParameters: query);
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json; charset=utf-8'
    };
    try {
      late http.Response response;
      switch (method) {
        case 'POST':
          response = await client
              .post(uri, headers: headers, body: jsonEncode(data))
              .timeout(const Duration(seconds: 15));
          break;
        case 'PUT':
          response = await client
              .put(uri, headers: headers, body: jsonEncode(data))
              .timeout(const Duration(seconds: 15));
          break;
        default:
          response = await client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 15));
      }
      if (response.statusCode == 401) {
        throw const AppFailure('登录已失效，请重新登录');
      }
      if (response.statusCode == 403) {
        throw const AppFailure('服务器拒绝访问：没有对应数据权限');
      }
      if (response.statusCode == 404) {
        throw AppFailure(notFoundMessage ?? '二期接口尚未部署，请联系后端联调');
      }
      final envelope = mapOf(jsonDecode(utf8.decode(response.bodyBytes)));
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          intOf(envelope['code'], -1) != 0) {
        throw AppFailure(
            textOf(envelope['message'], '请求失败（HTTP ${response.statusCode}）'));
      }
      return envelope['data'];
    } on AppFailure {
      rethrow;
    } on TimeoutException {
      throw const AppFailure('CRM 请求超时，请检查网络');
    } on FormatException {
      throw const AppFailure('CRM 接口响应格式不正确');
    } on http.ClientException {
      throw const AppFailure('无法连接 CRM 服务');
    }
  }

  Future<dynamic> _uploadFile(
      String path, String filePath, String fileName) async {
    final token = await store.read(key: 'pandora_access_token');
    if (token == null || token.isEmpty) {
      throw const AppFailure('登录已失效，请重新登录');
    }
    final uri = Uri.parse('${baseUrl.replaceFirst(RegExp(r'/$'), '')}$path');
    final request = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..files.add(await http.MultipartFile.fromPath('file', filePath,
          filename: fileName));
    try {
      final streamed =
          await client.send(request).timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode == 401) {
        throw const AppFailure('登录已失效，请重新登录');
      }
      if (response.statusCode == 403) {
        throw const AppFailure('服务器拒绝上传：没有跟进附件上传权限');
      }
      if (response.statusCode == 404) {
        throw const AppFailure('跟进附件接口尚未部署，请联系后端联调');
      }
      final envelope = mapOf(jsonDecode(utf8.decode(response.bodyBytes)));
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          intOf(envelope['code'], -1) != 0) {
        throw AppFailure(textOf(
            envelope['message'], '跟进附件上传失败（HTTP ${response.statusCode}）'));
      }
      return envelope['data'];
    } on AppFailure {
      rethrow;
    } on TimeoutException {
      throw const AppFailure('跟进附件上传超时，请检查网络');
    } on FormatException {
      throw const AppFailure('跟进附件上传响应格式不正确');
    } on http.ClientException {
      throw const AppFailure('无法连接跟进附件服务');
    }
  }

  Future<List<Map<String, dynamic>>> pendingChanges(int page) async {
    final data = mapOf(await _request('GET', '/crm/change-requests',
        query: {'status': 'PENDING', 'page': '$page', 'size': '20'}));
    if (data['items'] is! List) throw const AppFailure('申请列表格式错误');
    return listOf(data['items']).map((row) => mapOf(row)).toList();
  }

  Future<CrmCustomer> changeCustomer(String id) async {
    if (id.trim().isEmpty) throw const AppFailure('客户编号缺失，请刷新后重试');
    final data = await _request('GET', _customerPath(id),
        notFoundMessage: '客户不存在或已无权查看，请刷新后重试');
    final customer = CrmCustomer.fromJson(data);
    if (customer.id != id || customer.name.trim().isEmpty) {
      throw const AppFailure('客户档案与请求不符或信息不完整，请刷新后重试');
    }
    return customer;
  }

  @override
  Future<CrmCustomer> customerById(UserProfile user, String customerId) async =>
      _customerForUser(user, await changeCustomer(customerId));

  Future<void> decideChange(String id, bool approve) async {
    final response = mapOf(await _request('POST',
        '/crm/change-requests/${Uri.encodeComponent(id)}/review',
        data: {'decision': approve ? 'APPROVE' : 'REJECT'}));
    if (textOf(response['id']) != id ||
        response['status'] != (approve ? 'APPROVED' : 'REJECTED')) {
      throw const AppFailure('未收到审核结果，请刷新核对');
    }
  }

  Map<String, dynamic> _followUpFields(String note) {
    final plan = CrmFollowUpNote.parse(note);
    if (plan.method.isEmpty) return {};
    return {
      'nextPlan': plan.nextPlan,
      'nextFollowUpDate': plan.nextDate.isEmpty ? null : plan.nextDate,
    };
  }

  String _customerPath(String id) =>
      '/crm/customers/${Uri.encodeComponent(id)}';
  CrmCustomer _customerForUser(UserProfile user, CrmCustomer customer) =>
      CrmAccess.forUser(user).sensitiveCustomers
          ? customer
          : customer.copyWith(businessCreditCode: '');
  @override
  Future<List<CrmOfflineOrder>> offlineOrders(
      UserProfile user, String customerId) async {
    final result = await _request(
        'GET', '${_customerPath(customerId)}/offline-orders',
        query: {'page': '1', 'size': '20'});
    if (result == null) {
      throw const AppFailure('服务器未返回线下订单列表');
    }
    return (result is List ? result : listOf(mapOf(result)['items']))
        .map(CrmOfflineOrder.fromJson)
        .toList();
  }

  @override
  Future<CrmOfflineOrder> saveOfflineOrder(UserProfile user, String customerId,
      {String? orderId,
      required String referenceNo,
      required String summary,
      required String date,
      required int amountFen,
      required String note}) async {
    final base = '${_customerPath(customerId)}/offline-orders';
    final result = await _request(orderId == null ? 'POST' : 'PUT',
        orderId == null ? base : '$base/${Uri.encodeComponent(orderId)}',
        data: {
          'referenceNo': referenceNo,
          'summary': summary,
          'date': date,
          'amountFen': amountFen,
          'note': note,
        });
    final record = CrmOfflineOrder.fromJson(result);
    if (record.id.isEmpty ||
        record.status.isEmpty ||
        (orderId != null && record.id != orderId)) {
      throw const AppFailure('未返回有效登记凭证，不确认保存成功');
    }
    return record;
  }

  @override
  Future<List<CrmServiceRequest>> serviceRequests(
      UserProfile user, String customerId) async {
    final result = await _request(
        'GET', '${_customerPath(customerId)}/service-requests',
        query: {'page': '1', 'size': '20'});
    final rows = result is List ? result : mapOf(result)['items'];
    if (rows is! List) {
      throw const AppFailure('服务器未返回有效申请列表');
    }
    final entries = rows.map(CrmServiceRequest.fromJson).toList();
    if (entries.any((entry) =>
        entry.id.isEmpty || entry.type.isEmpty || entry.status.isEmpty)) {
      throw const AppFailure('申请记录格式不完整');
    }
    return entries;
  }

  @override
  Future<CrmServiceRequest> submitServiceRequest(UserProfile user,
      String customerId, String type, String targetId, String reason) async {
    final result = await _request(
        'POST', '${_customerPath(customerId)}/service-requests',
        data: {'type': type, 'targetId': targetId, 'reason': reason});
    final record = CrmServiceRequest.fromJson(result);
    if (record.id.isEmpty || record.status.isEmpty) {
      throw const AppFailure('未返回申请凭证，不确认提交成功');
    }
    return record;
  }

  @override
  Future<List<CrmCandidate>> candidates(
      UserProfile user, String customerId, String type,
      {String search = ''}) async {
    final result = await _request(
        'GET', '${_customerPath(customerId)}/candidates',
        query: {'type': type, 'keyword': search, 'page': '1', 'size': '20'});
    if (result == null) {
      throw const AppFailure('服务器未返回候选列表');
    }
    return (result is List ? result : listOf(mapOf(result)['items']))
        .map(CrmCandidate.fromJson)
        .where((c) => c.id.isNotEmpty)
        .toList();
  }

  @override
  Future<CrmCustomer> linkSource(
      UserProfile user, String customerId, String type, String sourceId) async {
    if (!CrmAccess.forUser(user).linkSources) {
      throw const AppFailure('当前账号无此操作权限');
    }
    final result = await _request('POST', '${_customerPath(customerId)}/links',
        data: {'type': type, 'sourceId': sourceId});
    if (textOf(mapOf(result)['id']) != customerId) {
      throw const AppFailure('未返回关联后的客户档案');
    }
    return _customerForUser(user, CrmCustomer.fromJson(result));
  }

  @override
  Future<CrmCustomer> assignOwner(
      UserProfile user, String customerId, int ownerId) async {
    if (!CrmAccess.forUser(user).assignOwners) {
      throw const AppFailure('当前账号无此操作权限');
    }
    final result = await _request('PUT', '${_customerPath(customerId)}/owner',
        data: {'ownerId': ownerId});
    if (textOf(mapOf(result)['id']) != customerId) {
      throw const AppFailure('未返回分配后的客户档案');
    }
    return _customerForUser(user, CrmCustomer.fromJson(result));
  }

  @override
  Future<CrmCustomer> assignOwners(
      UserProfile user, String customerId, List<int> ownerIds,
      {String handoverNote = ''}) async {
    if (!CrmAccess.forUser(user).assignOwners) {
      throw const AppFailure('当前账号无此操作权限');
    }
    final ids = ownerIds.toSet().toList();
    if (ids.isEmpty || ids.any((id) => id <= 0)) {
      throw const AppFailure('请至少选择一位负责人');
    }
    if (handoverNote.trim().length > 200) {
      throw const AppFailure('交接说明不能超过 200 字');
    }
    final result =
        await _request('PUT', '${_customerPath(customerId)}/owner', data: {
      'ownerIds': ids,
      if (handoverNote.trim().isNotEmpty) 'handoverNote': handoverNote.trim(),
    });
    final json = mapOf(result);
    final customer = _customerForUser(user, CrmCustomer.fromJson(json));
    if (customer.id != customerId ||
        json['ownerIds'] is! List ||
        customer.ownerIds.length != ids.length ||
        !customer.ownerIds.toSet().containsAll(ids) ||
        customer.ownerId != ids.first) {
      throw const AppFailure('服务器未确认完整的负责人列表，请刷新核实并联系后端联调');
    }
    return customer;
  }

  @override
  Future<CrmActivity> updateActivity(
      UserProfile user, String customerId, String activityId,
      {required String title,
      required String date,
      required String status,
      required List<int> participantIds,
      required String note}) async {
    final result = await _request(
        'PUT', '/crm/activities/${Uri.encodeComponent(activityId)}',
        data: {
          'customerId': customerId,
          'title': title,
          'date': date,
          'status': status,
          'participantIds': participantIds,
          'note': note,
          ..._followUpFields(note),
        });
    if (textOf(mapOf(result)['id']) != activityId) {
      throw const AppFailure('未返回更新后的业务记录');
    }
    return CrmActivity.fromJson(result);
  }

  @override
  Future<List<CrmAuditEntry>> audit(UserProfile user, String customerId) async {
    final result = await _request('GET', '${_customerPath(customerId)}/audit',
        query: {'page': '1', 'size': '20'});
    final rows = result is List ? result : mapOf(result)['items'];
    if (rows is! List) {
      throw const AppFailure('服务器未返回有效操作记录列表');
    }
    final entries = rows.map(CrmAuditEntry.fromJson).toList();
    if (entries.any((entry) => entry.action.isEmpty)) {
      throw const AppFailure('操作记录格式不完整');
    }
    return entries;
  }

  @override
  Future<CrmRevenueSummary> revenueSummary(UserProfile user) async {
    final now = DateTime.now();
    final month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final result =
        await _request('GET', '/crm/revenue/summary', query: {'month': month});
    if (mapOf(result)['totalAmountFen'] == null) {
      throw const AppFailure('营收汇总接口没有返回金额，拒绝显示伪造的 0');
    }
    return CrmRevenueSummary.fromJson(result);
  }

  CrmPage<T> _page<T>(
      dynamic raw, T Function(dynamic) convert, int page, int size) {
    if (raw == null) {
      throw const AppFailure('CRM 接口未返回 data，不确认有记录');
    }
    final m = mapOf(raw);
    final records = raw is List ? raw : listOf(m['items']);
    final total = intOf(m['total'], records.length);
    // A legacy plain array is a single page; do not fetch it forever.
    final more = raw is List ? false : page * size < total;
    return CrmPage(
        items: records.map(convert).toList(), total: total, hasMore: more);
  }

  @override
  Future<CrmPage<CrmCustomer>> customers(UserProfile user,
      {String search = '',
      String category = '',
      String business = '',
      int? ownerId,
      String memberStatus = '',
      int? followedWithinDays,
      bool withoutFollowUp = false,
      int page = 1,
      int size = 20}) async {
    final data = await _request('GET', '/crm/customers', query: {
      'page': '$page',
      'size': '$size',
      if (search.isNotEmpty) 'keyword': search,
      if (category.isNotEmpty) 'category': category,
      if (business.isNotEmpty) 'business': business,
      if (ownerId != null) 'ownerId': '$ownerId',
      if (memberStatus.isNotEmpty) 'memberStatus': memberStatus,
      if (followedWithinDays != null)
        'followedWithinDays': '$followedWithinDays',
      if (withoutFollowUp) 'withoutFollowUp': 'true',
    });
    final result = _page(data, CrmCustomer.fromJson, page, size);
    return CrmPage(
      items: result.items
          .where((item) =>
              user.role.toUpperCase() == 'FOUNDER' ||
              item.ownerIds.contains(user.id))
          .map((item) => _customerForUser(user, item))
          .toList(),
      total: result.total,
      hasMore: result.hasMore,
    );
  }

  @override
  Future<CrmCustomer> createCustomer(UserProfile user,
      {required String name,
      required String category,
      required String business,
      required String tier,
      String remark = '',
      String memberExpiresAt = '',
      String linkedMallMemberId = '',
      String linkedTicketCardId = '',
      String businessCreditCode = '',
      String duplicateOverrideReason = '',
      String duplicateCheckPhone = ''}) async {
    if (linkedMallMemberId.isNotEmpty || linkedTicketCardId.isNotEmpty) {
      throw const AppFailure('请通过核验候选列表关联业务来源');
    }
    final data = <String, dynamic>{
      'name': name,
      'category': category,
      'business': business,
      'memberTier': tier,
      'memberExpiresAt': memberExpiresAt.isEmpty ? null : memberExpiresAt,
      'linkedMallMemberId': linkedMallMemberId,
      'linkedTicketCardId': linkedTicketCardId,
      'remark': remark,
      if (duplicateOverrideReason.trim().isNotEmpty)
        'duplicateOverrideReason': duplicateOverrideReason.trim(),
      if (duplicateCheckPhone.trim().isNotEmpty)
        'duplicateCheckPhone': duplicateCheckPhone.trim(),
    };
    if (CrmAccess.forUser(user).sensitiveCustomers) {
      data['businessCreditCode'] = businessCreditCode.trim().toUpperCase();
    }
    final result = await _request('POST', '/crm/customers', data: data);
    if (mapOf(result)['id'] == null) {
      throw const AppFailure('服务器未返回已创建的客户，不确认保存成功');
    }
    return _customerForUser(user, CrmCustomer.fromJson(result));
  }

  @override
  Future<void> requestCustomerChange(UserProfile user, String customerId,
      {required String name,
      required String business,
      required String remark}) async {
    final result = await _request(
        'POST', '${_customerPath(customerId)}/change-requests',
        data: {'name': name, 'business': business, 'remark': remark});
    if (textOf(mapOf(result)['id']).isEmpty) {
      throw const AppFailure('服务器未确认审批申请，请联系后端核实');
    }
  }

  @override
  Future<CrmCustomer> updateCustomer(UserProfile user, String customerId,
      {required String name,
      required String category,
      required String business,
      required String tier,
      required String memberExpiresAt,
      required String linkedMallMemberId,
      required String linkedTicketCardId,
      required String remark,
      String businessCreditCode = ''}) async {
    if (!CrmAccess.forUser(user).editCustomers) {
      throw const AppFailure('只有创始人可以直接修改客户资料');
    }
    final data = <String, dynamic>{
      'name': name,
      'category': category,
      'business': business,
      'remark': remark,
    };
    if (CrmAccess.forUser(user).sensitiveCustomers) {
      data['businessCreditCode'] = businessCreditCode.trim().toUpperCase();
    }
    final result = await _request(
        'PUT', '/crm/customers/${Uri.encodeComponent(customerId)}',
        data: data);
    if (mapOf(result)['id'] == null) {
      throw const AppFailure('服务器未返回更新后的客户档案');
    }
    return _customerForUser(user, CrmCustomer.fromJson(result));
  }

  @override
  Future<List<CrmCandidate>> ownerOptions(UserProfile user) async {
    final result =
        await _request('GET', '/crm/owners', query: {'active': 'true'});
    final rows = result is List ? result : mapOf(result)['items'];
    if (rows is! List) throw const AppFailure('服务器未返回负责人筛选列表');
    return rows
        .map(CrmCandidate.fromJson)
        .where((item) => item.id.isNotEmpty)
        .toList();
  }

  @override
  Future<List<CrmContact>> contacts(UserProfile user, String customerId) async {
    final result =
        await _request('GET', '${_customerPath(customerId)}/contacts');
    final rows = result is List ? result : mapOf(result)['items'];
    if (rows is! List) throw const AppFailure('服务器未返回联系人列表');
    final items = rows.map(CrmContact.fromJson).toList();
    if (items.any((item) => item.id.isEmpty || item.customerId != customerId)) {
      throw const AppFailure('联系人记录格式或客户归属异常');
    }
    return items.map((item) => crmContactForUser(user, item)).toList();
  }

  @override
  Future<CrmContact> saveContact(UserProfile user, String customerId,
      {String? contactId,
      required String name,
      String position = '',
      String phone = '',
      String email = '',
      String note = '',
      bool isPrimary = false,
      bool active = true}) async {
    final base = '${_customerPath(customerId)}/contacts';
    final data = <String, dynamic>{
      'name': name.trim(),
      'position': position.trim(),
      'note': note.trim(),
      'isPrimary': isPrimary,
      'status': active ? 'ACTIVE' : 'INACTIVE',
    };
    // A masked value is display-only. Omitting it on PUT means "preserve the
    // existing sensitive value"; an explicit empty string still clears it.
    final canEditSensitive = CrmAccess.forUser(user).sensitiveCustomers;
    final maskedPhone = phone.contains('*') ||
        phone.contains('•') ||
        phone.contains('隐藏') ||
        phone.contains('已脱敏');
    final maskedEmail = email.contains('*') ||
        email.contains('•') ||
        email.contains('隐藏') ||
        email.contains('已脱敏');
    if (canEditSensitive && (contactId == null || !maskedPhone)) {
      data['phone'] = phone.trim();
    }
    if (canEditSensitive && (contactId == null || !maskedEmail)) {
      data['email'] = email.trim();
    }
    final result = await _request(contactId == null ? 'POST' : 'PUT',
        contactId == null ? base : '$base/${Uri.encodeComponent(contactId)}',
        data: data);
    final item = CrmContact.fromJson(result);
    if (item.id.isEmpty || item.customerId != customerId) {
      throw const AppFailure('服务器未返回有效联系人凭证，不确认保存成功');
    }
    return crmContactForUser(user, item);
  }

  @override
  Future<List<CrmDuplicateMatch>> findPotentialDuplicates(UserProfile user,
      {required String name,
      String phone = '',
      String businessCreditCode = ''}) async {
    final data = <String, dynamic>{'name': name.trim(), 'phone': phone.trim()};
    if (CrmAccess.forUser(user).sensitiveCustomers) {
      data['businessCreditCode'] = businessCreditCode.trim().toUpperCase();
    }
    final result =
        await _request('POST', '/crm/customers/duplicate-check', data: data);
    final rows = result is List ? result : mapOf(result)['items'];
    if (rows is! List) throw const AppFailure('服务器未返回客户查重结果');
    return rows.map((raw) {
      final match = CrmDuplicateMatch.fromJson(raw);
      return CrmDuplicateMatch(
        customer: _customerForUser(user, match.customer),
        matchedFields: match.matchedFields,
      );
    }).toList();
  }

  @override
  Future<List<CrmFollowUpReminder>> followUpReminders(UserProfile user) async {
    try {
      final result = await _request('GET', '/crm/follow-ups/reminders', query: {
        'scope': 'authorized',
        'days': '${CrmFollowUpReminder.reminderDays}'
      });
      final rows = result is List ? result : mapOf(result)['items'];
      if (rows is! List) throw const AppFailure('服务器未返回跟进提醒');
      final items = rows.map(CrmFollowUpReminder.fromJson).toList();
      if (items.any((item) =>
          item.activityId.isEmpty ||
          item.customerId.isEmpty ||
          item.dueDate.isEmpty ||
          DateTime.tryParse(item.dueDate) == null)) {
        throw const AppFailure('跟进提醒数据格式不完整');
      }
      return items.where((item) => item.isDueSoon).toList();
    } on AppFailure catch (error) {
      if (!error.message.contains('二期接口尚未部署')) rethrow;
      final reminders = <CrmFollowUpReminder>[];
      for (var page = 1;; page++) {
        final customersPage = await customers(user, page: page, size: 50);
        for (final customer in customersPage.items) {
          for (var followPage = 1;; followPage++) {
            final followUps = await searchCustomerFollowUps(user, customer.id,
                page: followPage, size: 50);
            for (final activity in followUps.items.where((item) =>
                !const {'COMPLETED', 'CANCELLED'}.contains(item.status))) {
              final note = CrmFollowUpNote.parse(activity.note);
              if (note.nextDate.isEmpty ||
                  DateTime.tryParse(note.nextDate) == null) {
                continue;
              }
              reminders.add(CrmFollowUpReminder(
                  activityId: activity.id,
                  customerId: customer.id,
                  customerName: customer.name,
                  title: activity.title,
                  dueDate: note.nextDate,
                  nextPlan: note.nextPlan,
                  status: activity.status,
                  ownerName: activity.ownerName));
            }
            if (!followUps.hasMore) break;
          }
        }
        if (!customersPage.hasMore) break;
      }
      reminders.sort((a, b) => a.dueDate.compareTo(b.dueDate));
      return reminders.where((item) => item.isDueSoon).toList();
    }
  }

  @override
  Future<CrmPage<CrmActivity>> searchCustomerFollowUps(
      UserProfile user, String customerId,
      {String search = '', int page = 1, int size = 20}) async {
    try {
      final result = await _request(
          'GET', '${_customerPath(customerId)}/follow-ups',
          query: {
            'keyword': search.trim(),
            'page': '$page',
            'size': '$size',
          });
      return _page(result, CrmActivity.fromJson, page, size);
    } on AppFailure catch (error) {
      if (!error.message.contains('二期接口尚未部署')) rethrow;
      const legacySize = 20;
      final legacy = <CrmActivity>[];
      final seen = <String>{};
      for (var legacyPage = 1;; legacyPage++) {
        final legacyResult = await _request(
            'GET', '${_customerPath(customerId)}/activities',
            query: {'page': '$legacyPage', 'size': '$legacySize'});
        final envelope = mapOf(legacyResult);
        final rawRows = legacyResult is List ? legacyResult : envelope['items'];
        if (rawRows is! List) throw const AppFailure('旧版客户跟进列表格式不正确');
        for (final raw in rawRows) {
          final item = CrmActivity.fromJson(raw);
          if (item.kind == 'FOLLOW_UP' &&
              item.id.isNotEmpty &&
              seen.add(item.id)) {
            legacy.add(item);
          }
        }
        final total = intOf(envelope['total'], -1);
        if (legacyResult is List ||
            total < 0 ||
            legacyPage * legacySize >= total) {
          break;
        }
        if (rawRows.isEmpty) break;
      }
      legacy.sort((a, b) => b.date.compareTo(a.date));
      final query = search.trim().toLowerCase();
      final filtered = legacy
          .where((item) =>
              query.isEmpty ||
              '${item.title} ${item.date} ${item.note} ${item.ownerName} ${item.status} ${crmStatusLabel(item.status)}'
                  .toLowerCase()
                  .contains(query))
          .toList();
      final start = ((page < 1 ? 1 : page) - 1) * size;
      if (start >= filtered.length) {
        return CrmPage(items: const [], total: filtered.length, hasMore: false);
      }
      final items = filtered.skip(start).take(size).toList();
      return CrmPage(
          items: items,
          total: filtered.length,
          hasMore: start + items.length < filtered.length);
    }
  }

  @override
  Future<List<CrmBenefit>> benefits(UserProfile user, String customerId) async {
    final result = await _request(
        'GET', '/crm/customers/${Uri.encodeComponent(customerId)}/benefits');
    if (result == null) {
      throw const AppFailure('服务器未返回权益列表');
    }
    return (result is List ? result : listOf(mapOf(result)['items']))
        .map(CrmBenefit.fromJson)
        .toList();
  }

  @override
  Future<CrmBenefit> consumeBenefit(UserProfile user, String benefitId,
      {String activityTitle = '', String note = ''}) async {
    if (!CrmAccess.forUser(user).redeemBenefits) {
      throw const AppFailure('当前账号无此操作权限');
    }
    final result = await _request(
        'POST', '/crm/benefits/${Uri.encodeComponent(benefitId)}/redeem',
        data: {'activityTitle': activityTitle, 'note': note});
    if (mapOf(result)['id'] == null) {
      throw const AppFailure('服务器未返回核销结果，不确认成功');
    }
    return CrmBenefit.fromJson(result);
  }

  @override
  Future<List<CrmBenefitRedemption>> benefitRedemptions(
      UserProfile user, String customerId) async {
    final result = await _request('GET',
        '/crm/customers/${Uri.encodeComponent(customerId)}/benefit-redemptions',
        query: {'page': '1', 'size': '20'});
    if (result == null) {
      throw const AppFailure('服务器未返回权益核销流水');
    }
    return (result is List ? result : listOf(mapOf(result)['items']))
        .map(CrmBenefitRedemption.fromJson)
        .toList();
  }

  @override
  Future<List<CrmMallOrder>> mallOrders(
      UserProfile user, String customerId) async {
    final result = await _request(
        'GET', '/crm/customers/${Uri.encodeComponent(customerId)}/mall-orders',
        query: {'page': '1', 'size': '20'});
    if (result == null) {
      throw const AppFailure('服务器未返回商城订单');
    }
    return (result is List ? result : listOf(mapOf(result)['items']))
        .map(CrmMallOrder.fromJson)
        .toList();
  }

  @override
  Future<CrmTicketPass?> ticketPass(UserProfile user, String customerId) async {
    final result = await _request(
        'GET', '/crm/customers/${Uri.encodeComponent(customerId)}/ticket-pass');
    return result == null ? null : CrmTicketPass.fromJson(result);
  }

  @override
  Future<List<CrmActivity>> customerActivities(
      UserProfile user, String customerId) async {
    final result = await _request(
        'GET', '/crm/customers/${Uri.encodeComponent(customerId)}/activities',
        query: {'page': '1', 'size': '20'});
    if (result == null) {
      throw const AppFailure('服务器未返回客户业务记录');
    }
    return (result is List ? result : listOf(mapOf(result)['items']))
        .map(CrmActivity.fromJson)
        .toList();
  }

  @override
  Future<List<CrmActivity>> customerFollowUps(
      UserProfile user, String customerId) async {
    // The existing activity endpoint may mix business records and follow-ups.
    // Walk its advertised pages rather than losing follow-ups behind page one.
    const size = 20;
    final seen = <String>{};
    final followUps = <CrmActivity>[];
    for (var page = 1;; page++) {
      final result = await _request(
          'GET', '${_customerPath(customerId)}/activities',
          query: {'page': '$page', 'size': '$size'});
      final envelope = mapOf(result);
      final rows = result is List ? result : envelope['items'];
      if (rows is! List) throw const AppFailure('服务器未返回有效客户跟进记录');
      var newCount = 0;
      for (final raw in rows) {
        final record = CrmActivity.fromJson(raw);
        if (record.id.isEmpty ||
            (record.customerId.isNotEmpty && record.customerId != customerId)) {
          throw const AppFailure('客户跟进记录格式或归属异常');
        }
        if (!seen.add(record.id)) continue;
        newCount++;
        if (record.kind == 'FOLLOW_UP') followUps.add(record);
      }
      // Legacy plain arrays or objects without a total have no known next page.
      final total = intOf(envelope['total'], -1);
      if (result is List || total < 0 || page * size >= total) break;
      if (rows.isEmpty || newCount == 0) {
        throw const AppFailure('客户跟进分页异常，请刷新重试');
      }
    }
    followUps.sort((a, b) => b.date.compareTo(a.date));
    return followUps.take(20).toList();
  }

  @override
  Future<CrmActivity> addActivity(UserProfile user,
      {required String customerId,
      required String kind,
      required String title,
      required String date,
      required String status,
      required List<int> participantIds,
      String note = ''}) async {
    final result = await _request('POST', '/crm/activities', data: {
      'customerId': customerId,
      'kind': kind,
      'title': title,
      'date': date,
      'status': status,
      'participantIds': participantIds,
      'note': note,
      if (kind == 'FOLLOW_UP') ..._followUpFields(note),
    });
    if (mapOf(result)['id'] == null) {
      throw const AppFailure('服务器未返回业务记录，不确认保存成功');
    }
    return CrmActivity.fromJson(result);
  }

  @override
  Future<CrmPage<EmployeeArchive>> employees(UserProfile user,
      {String search = '',
      bool expiringOnly = false,
      int page = 1,
      int size = 20}) async {
    final data = await _request('GET', '/hr/employees', query: {
      'page': '$page',
      'size': '$size',
      'keyword': search,
      if (expiringOnly) 'contractExpiringDays': '30',
    });
    return _page(data, EmployeeArchive.fromJson, page, size);
  }

  @override
  Future<EmployeeArchive> createEmployee(UserProfile user,
      {required String name,
      required String department,
      required String duty,
      required String contractEnd}) async {
    final result = await _request('POST', '/hr/employees', data: {
      'name': name,
      'department': department,
      'duty': duty,
      'contractEnd': contractEnd.isEmpty ? null : contractEnd
    });
    if (mapOf(result)['id'] == null) {
      throw const AppFailure('服务器未返回已创建的员工档案');
    }
    return EmployeeArchive.fromJson(result);
  }

  @override
  Future<List<CrmContractDocument>> contractDocuments(
      UserProfile user, int employeeId) async {
    final result = await _request('GET', '/hr/employees/$employeeId/contracts',
        query: {'page': '1', 'size': '20'});
    if (result == null) {
      throw const AppFailure('服务器未返回合同归档列表');
    }
    return (result is List ? result : listOf(mapOf(result)['items']))
        .map(CrmContractDocument.fromJson)
        .toList();
  }

  @override
  Future<CrmContractDocument> uploadContractDocument(
      UserProfile user, int employeeId,
      {required String filePath, required String fileName}) async {
    final extension = fileName.split('.').last.toLowerCase();
    if (!const {'pdf', 'doc', 'docx', 'jpg', 'jpeg', 'png'}
        .contains(extension)) {
      throw const AppFailure('仅支持 PDF、Word 或图片格式的合同文件');
    }
    final result = await _uploadFile(
        '/hr/employees/$employeeId/contracts', filePath, fileName);
    if (mapOf(result)['id'] == null) {
      throw const AppFailure('服务器未返回归档凭证，不能确认上传成功');
    }
    return CrmContractDocument.fromJson(result);
  }

  @override
  Future<List<CrmActivity>> employeeActivities(
      UserProfile user, int employeeId) async {
    final result = await _request('GET', '/hr/employees/$employeeId/activities',
        query: {'page': '1', 'size': '20'});
    if (result == null) {
      throw const AppFailure('服务器未返回员工业务记录');
    }
    return (result is List ? result : listOf(mapOf(result)['items']))
        .map(CrmActivity.fromJson)
        .toList();
  }
}
