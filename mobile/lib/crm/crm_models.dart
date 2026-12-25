import '../core/models.dart';

/// Front-end affordances only. API permission/scope checks MUST be server-side.
class CrmAccess {
  final bool customers, editCustomers, sensitiveCustomers, revenue;
  final bool employees, contractAlerts, contracts, editEmployees, mallOrders;
  final bool createCustomers,
      editMembership,
      linkSources,
      redeemBenefits,
      writeActivities,
      assignOwners,
      auditRead,
      requestBenefitChanges,
      requestReversal,
      requestRenewal,
      offlineOrderRead,
      offlineOrderWrite;
  final bool contacts, manageContacts;
  const CrmAccess(
      {this.customers = false,
      this.editCustomers = false,
      this.sensitiveCustomers = false,
      this.revenue = false,
      this.employees = false,
      this.contractAlerts = false,
      this.contracts = false,
      this.editEmployees = false,
      this.mallOrders = false,
      this.createCustomers = false,
      this.editMembership = false,
      this.linkSources = false,
      this.redeemBenefits = false,
      this.writeActivities = false,
      this.assignOwners = false,
      this.auditRead = false,
      this.requestBenefitChanges = false,
      this.requestReversal = false,
      this.requestRenewal = false,
      this.offlineOrderRead = false,
      this.offlineOrderWrite = false,
      this.contacts = false,
      this.manageContacts = false});

  factory CrmAccess.forUser(UserProfile? user) {
    if (user == null || !user.isActive) {
      return const CrmAccess();
    }
    final role = user.role.toUpperCase();
    // These are UI visibility hints, not authorization decisions.
    final founder = role == 'FOUNDER';
    final manager = role == 'DEPT_MANAGER';
    final lead = role == 'TEAM_LEADER';
    final staff = role == 'EMPLOYEE';
    final operations = role == 'OPERATIONS_PARTNER';
    final finance = role == 'FINANCE';
    final hr = role == 'HR_ADMIN';
    final resource = role == 'RESOURCE_PARTNER';
    final p = user.permissions.toSet();
    final canRead = founder ||
        manager ||
        lead ||
        staff ||
        operations ||
        finance ||
        resource ||
        p.contains('CRM_READ');
    return CrmAccess(
      customers: canRead,
      editCustomers: founder,
      createCustomers: founder,
      editMembership: false,
      linkSources: false,
      redeemBenefits: false,
      writeActivities: founder ||
          manager ||
          lead ||
          staff ||
          operations ||
          resource ||
          p.contains('CRM_ACTIVITY_WRITE'),
      assignOwners: founder,
      auditRead: founder,
      requestBenefitChanges: false,
      requestReversal: false,
      requestRenewal: false,
      offlineOrderRead: founder ||
          manager ||
          operations ||
          finance ||
          p.contains('CRM_OFFLINE_ORDER_READ') ||
          p.contains('CRM_OFFLINE_ORDER_WRITE'),
      offlineOrderWrite: founder ||
          manager ||
          operations ||
          p.contains('CRM_OFFLINE_ORDER_WRITE'),
      sensitiveCustomers: founder,
      revenue: founder,
      employees: founder || manager || hr || p.contains('HR_READ'),
      contractAlerts:
          founder || manager || hr || p.contains('HR_CONTRACT_ALERT_READ'),
      contracts: founder || hr || p.contains('HR_CONTRACT_READ'),
      editEmployees: founder || hr || p.contains('HR_WRITE'),
      mallOrders: canRead,
      contacts: founder,
      manageContacts: founder,
    );
  }
}

class CrmPage<T> {
  final List<T> items;
  final int total;
  final bool hasMore;
  const CrmPage(
      {required this.items, required this.total, required this.hasMore});
}

class CrmCustomer {
  final String id, name, category, business, memberTier, memberExpiresAt;
  final String maskedContact,
      ownerName,
      remark,
      linkedMallMemberId,
      linkedTicketCardId;
  final String memberStatus, memberJoinedAt, businessCreditCode, lastFollowUpAt;
  final int ownerId, departmentId, teamId, annualCardUsed, annualCardLimit;
  final int? savedAmountFen, activityCount, nonWinningCount;
  final bool sensitive;
  final List<int>? _ownerIds;
  final List<String>? _ownerNames;
  List<int> get ownerIds => _ownerIds ?? (ownerId > 0 ? [ownerId] : const []);
  List<String> get ownerNames =>
      _ownerNames ?? (ownerName.isNotEmpty ? [ownerName] : const []);
  String get ownersLabel => ownerNames.isNotEmpty
      ? ownerNames.join('、')
      : (ownerIds.isEmpty ? '未分配' : ownerIds.map((id) => '员工#$id').join('、'));
  const CrmCustomer(
      {required this.id,
      required this.name,
      required this.category,
      required this.business,
      required this.memberTier,
      required this.memberExpiresAt,
      required this.maskedContact,
      required this.ownerName,
      required this.remark,
      this.linkedMallMemberId = '',
      this.linkedTicketCardId = '',
      this.memberStatus = 'ACTIVE',
      this.memberJoinedAt = '',
      this.businessCreditCode = '',
      this.lastFollowUpAt = '',
      required this.ownerId,
      required this.departmentId,
      this.teamId = 0,
      this.savedAmountFen,
      this.activityCount,
      this.nonWinningCount,
      this.annualCardUsed = 0,
      this.annualCardLimit = 0,
      this.sensitive = false,
      List<int>? ownerIds,
      List<String>? ownerNames})
      : _ownerIds = ownerIds,
        _ownerNames = ownerNames;
  factory CrmCustomer.fromJson(dynamic raw) {
    final j = mapOf(raw);
    final rawIds = j['ownerIds'];
    final rawNames = listOf(j['ownerNames']);
    final owners = <int, String>{};
    if (rawIds is List) {
      for (var i = 0; i < rawIds.length; i++) {
        final id = intOf(rawIds[i]);
        if (id <= 0 || owners.containsKey(id)) continue;
        final name = i < rawNames.length ? textOf(rawNames[i]).trim() : '';
        final legacyName =
            id == intOf(j['ownerId']) ? textOf(j['ownerName']).trim() : '';
        owners[id] = name.isNotEmpty
            ? name
            : legacyName.isNotEmpty
                ? legacyName
                : '员工#$id';
      }
      // A legacy server may emit ownerIds: [] as a default field while still
      // returning the old single-owner fields. Preserve that owner unless the
      // legacy ownerId is also empty.
      final legacyPrimaryId = intOf(j['ownerId']);
      if (owners.isEmpty && legacyPrimaryId > 0) {
        final legacyPrimaryName = textOf(j['ownerName']).trim();
        owners[legacyPrimaryId] = legacyPrimaryName.isEmpty
            ? '员工#$legacyPrimaryId'
            : legacyPrimaryName;
      }
      // Legacy ownerId is the primary owner. Keep it first even if a server
      // returns ownerIds in a different order; remaining IDs are collaborators.
      final primaryId = intOf(j['ownerId']);
      if (primaryId > 0 && owners.containsKey(primaryId)) {
        final primaryName = owners.remove(primaryId)!;
        final ordered = <int, String>{primaryId: primaryName, ...owners};
        owners
          ..clear()
          ..addAll(ordered);
      }
    }
    final ids = rawIds is List ? List<int>.unmodifiable(owners.keys) : null;
    final resolvedNames =
        rawIds is List ? List<String>.unmodifiable(owners.values) : null;
    return CrmCustomer(
      ownerIds: ids,
      ownerNames: resolvedNames,
      id: textOf(j['id']),
      name: textOf(j['name']),
      category: textOf(j['category'], 'PERSON'),
      business: textOf(j['business'], '会员服务'),
      memberTier: textOf(j['memberTier'], '普通客户'),
      memberExpiresAt: textOf(j['memberExpiresAt']),
      maskedContact: textOf(j['maskedContact']),
      linkedMallMemberId: textOf(j['linkedMallMemberId']),
      linkedTicketCardId: textOf(j['linkedTicketCardId']),
      memberStatus: textOf(j['memberStatus'], 'ACTIVE'),
      memberJoinedAt: textOf(j['memberJoinedAt']),
      businessCreditCode: textOf(j['businessCreditCode']),
      lastFollowUpAt: textOf(j['lastFollowUpAt']),
      ownerName: resolvedNames != null
          ? (resolvedNames.isEmpty ? '' : resolvedNames.first)
          : textOf(j['ownerName']),
      remark: textOf(j['remark']),
      ownerId:
          ids != null ? (ids.isEmpty ? 0 : ids.first) : intOf(j['ownerId']),
      departmentId: intOf(j['departmentId']),
      teamId: intOf(j['teamId']),
      savedAmountFen: int.tryParse(textOf(j['savedAmountFen'])),
      activityCount: int.tryParse(textOf(j['activityCount'])),
      nonWinningCount: int.tryParse(textOf(j['nonWinningCount'])),
      annualCardUsed: intOf(j['annualCardUsed']),
      annualCardLimit: intOf(j['annualCardLimit']),
      sensitive: j['sensitive'] == true,
    );
  }
  bool get isCompany => category == 'COMPANY';
  String get effectiveMemberStatus {
    // Ordinary customers are not members, even if an older API defaults the
    // missing memberStatus field to ACTIVE.
    if (isCompany || memberTier.trim().isEmpty || memberTier == '普通客户') {
      return 'INACTIVE';
    }
    if (memberStatus.toUpperCase() != 'ACTIVE') {
      return memberStatus;
    }
    final expiry = DateTime.tryParse(memberExpiresAt);
    if (expiry == null) {
      return memberStatus;
    }
    // Membership validity follows the business timezone (China), not the
    // handset timezone. Staff may travel or use devices configured overseas.
    final today = chinaNow;
    if (DateTime(expiry.year, expiry.month, expiry.day)
        .isBefore(DateTime(today.year, today.month, today.day))) {
      return 'EXPIRED';
    }
    return memberStatus;
  }

  int get annualCardRemaining =>
      (annualCardLimit - annualCardUsed).clamp(0, 999999).toInt();
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'business': business,
        'memberTier': memberTier,
        'memberExpiresAt': memberExpiresAt,
        'maskedContact': maskedContact,
        'ownerName': ownerName,
        'remark': remark,
        'linkedMallMemberId': linkedMallMemberId,
        'linkedTicketCardId': linkedTicketCardId,
        'memberStatus': memberStatus,
        'memberJoinedAt': memberJoinedAt,
        'businessCreditCode': businessCreditCode,
        'lastFollowUpAt': lastFollowUpAt,
        'ownerId': ownerId,
        'ownerIds': ownerIds,
        'ownerNames': ownerNames,
        'departmentId': departmentId,
        'teamId': teamId,
        'savedAmountFen': savedAmountFen,
        'activityCount': activityCount,
        'nonWinningCount': nonWinningCount,
        'annualCardUsed': annualCardUsed,
        'annualCardLimit': annualCardLimit,
        'sensitive': sensitive,
      };
  CrmCustomer copyWith(
          {String? name,
          String? category,
          String? business,
          String? memberTier,
          String? memberExpiresAt,
          String? remark,
          String? linkedMallMemberId,
          String? linkedTicketCardId,
          String? memberStatus,
          String? memberJoinedAt,
          String? businessCreditCode,
          String? lastFollowUpAt}) =>
      CrmCustomer.fromJson({
        ...toJson(),
        if (name != null) 'name': name,
        if (category != null) 'category': category,
        if (business != null) 'business': business,
        if (memberTier != null) 'memberTier': memberTier,
        if (memberExpiresAt != null) 'memberExpiresAt': memberExpiresAt,
        if (remark != null) 'remark': remark,
        if (linkedMallMemberId != null)
          'linkedMallMemberId': linkedMallMemberId,
        if (linkedTicketCardId != null)
          'linkedTicketCardId': linkedTicketCardId,
        if (memberStatus != null) 'memberStatus': memberStatus,
        if (memberJoinedAt != null) 'memberJoinedAt': memberJoinedAt,
        if (businessCreditCode != null)
          'businessCreditCode': businessCreditCode,
        if (lastFollowUpAt != null) 'lastFollowUpAt': lastFollowUpAt,
      });
}

class CrmContact {
  final String id, customerId, name, position, phone, email, note, status;
  final bool isPrimary;
  const CrmContact(
      {required this.id,
      required this.customerId,
      required this.name,
      this.position = '',
      this.phone = '',
      this.email = '',
      this.note = '',
      this.status = 'ACTIVE',
      this.isPrimary = false});
  factory CrmContact.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmContact(
        id: textOf(j['id']),
        customerId: textOf(j['customerId']),
        name: textOf(j['name']),
        position: textOf(j['position']),
        phone: textOf(j['phone'], textOf(j['maskedPhone'])),
        email: textOf(j['email'], textOf(j['maskedEmail'])),
        note: textOf(j['note']),
        status: textOf(j['status'], 'ACTIVE'),
        isPrimary: j['isPrimary'] == true || j['primary'] == true);
  }
  bool get active => status.toUpperCase() == 'ACTIVE';
}

String _maskCrmPhone(String value) {
  if (value.isEmpty ||
      value.contains('*') ||
      value.contains('•') ||
      value.contains('隐藏')) {
    return value;
  }
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 7) return '已脱敏';
  return '${digits.substring(0, 3)}****${digits.substring(digits.length - 4)}';
}

String _maskCrmEmail(String value) {
  if (value.isEmpty ||
      value.contains('*') ||
      value.contains('•') ||
      value.contains('隐藏')) {
    return value;
  }
  final at = value.indexOf('@');
  if (at <= 0) return '已脱敏';
  final local = value.substring(0, at);
  final domain = value.substring(at);
  return '${local.substring(0, 1)}***$domain';
}

/// Defense-in-depth redaction for client-side views. The server must enforce
/// the same permission and must never rely on this UI helper as authorization.
CrmContact crmContactForUser(UserProfile user, CrmContact contact) {
  if (CrmAccess.forUser(user).sensitiveCustomers) return contact;
  return CrmContact(
    id: contact.id,
    customerId: contact.customerId,
    name: contact.name,
    position: contact.position,
    phone: _maskCrmPhone(contact.phone),
    email: _maskCrmEmail(contact.email),
    note: contact.note,
    status: contact.status,
    isPrimary: contact.isPrimary,
  );
}

class CrmDuplicateMatch {
  final CrmCustomer customer;
  final List<String> matchedFields;
  const CrmDuplicateMatch(
      {required this.customer, this.matchedFields = const []});
  factory CrmDuplicateMatch.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmDuplicateMatch(
        customer: CrmCustomer.fromJson(j['customer'] ?? j),
        matchedFields:
            listOf(j['matchedFields']).map((e) => textOf(e)).toList());
  }
}

class CrmFollowUpReminder {
  final String activityId,
      customerId,
      customerName,
      title,
      dueDate,
      nextPlan,
      status,
      ownerName;
  const CrmFollowUpReminder(
      {required this.activityId,
      required this.customerId,
      required this.customerName,
      required this.title,
      required this.dueDate,
      this.nextPlan = '',
      this.status = 'IN_PROGRESS',
      this.ownerName = ''});
  factory CrmFollowUpReminder.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmFollowUpReminder(
        activityId: textOf(j['activityId'], textOf(j['id'])),
        customerId: textOf(j['customerId']),
        customerName: textOf(j['customerName']),
        title: textOf(j['title']),
        dueDate: textOf(j['dueDate'], textOf(j['nextDate'])),
        nextPlan: textOf(j['nextPlan']),
        status: textOf(j['status'], 'IN_PROGRESS'),
        ownerName: textOf(j['ownerName']));
  }
  static const reminderDays = 3;
  bool get isDueSoon {
    if (const {'COMPLETED', 'CANCELLED'}.contains(status.toUpperCase())) {
      return false;
    }
    final due = DateTime.tryParse(dueDate);
    if (due == null) return false;
    final now = chinaNow;
    final cutoff = DateTime(now.year, now.month, now.day + reminderDays);
    return !DateTime(due.year, due.month, due.day).isAfter(cutoff);
  }

  String get bucket {
    final due = DateTime.tryParse(dueDate);
    if (due == null) return 'UPCOMING';
    final now = chinaNow;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(due.year, due.month, due.day);
    if (day.isBefore(today)) return 'OVERDUE';
    if (day == today) return 'TODAY';
    return 'UPCOMING';
  }
}

class CrmBenefit {
  final String id, customerId, title, serviceStatus;
  final int total, used;
  const CrmBenefit(
      {required this.id,
      required this.customerId,
      required this.title,
      required this.total,
      required this.used,
      required this.serviceStatus});
  factory CrmBenefit.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmBenefit(
        id: textOf(j['id']),
        customerId: textOf(j['customerId']),
        title: textOf(j['title']),
        total: intOf(j['total']),
        used: intOf(j['used']),
        serviceStatus: textOf(j['serviceStatus'], 'PENDING'));
  }
  int get remaining => (total - used).clamp(0, 999999).toInt();
  CrmBenefit useOne() => CrmBenefit(
      id: id,
      customerId: customerId,
      title: title,
      total: total,
      used: used + 1,
      serviceStatus: used + 1 >= total ? 'COMPLETED' : 'IN_PROGRESS');
}

class CrmActivity {
  final String id, customerId, kind, title, status, date, ownerName, note;
  final List<int> participantIds;
  final List<String> participantNames;
  const CrmActivity(
      {required this.id,
      required this.customerId,
      required this.kind,
      required this.title,
      required this.status,
      required this.date,
      required this.ownerName,
      required this.note,
      this.participantIds = const [],
      this.participantNames = const []});
  factory CrmActivity.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmActivity(
        id: textOf(j['id']),
        customerId: textOf(j['customerId']),
        kind: textOf(j['kind'], 'OTHER'),
        title: textOf(j['title']),
        status: textOf(j['status'], 'PLANNED'),
        date: textOf(j['date']),
        ownerName: textOf(j['ownerName']),
        note: textOf(j['note']),
        participantIds:
            listOf(j['participantIds']).map((e) => intOf(e)).toList(),
        participantNames:
            listOf(j['participantNames']).map((e) => textOf(e)).toList());
  }
}

class EmployeeArchive {
  final int id, departmentId;
  final String name, department, duty, role, accountStatus;
  final String contractEnd, contractArchiveStatus;
  const EmployeeArchive(
      {required this.id,
      required this.departmentId,
      required this.name,
      required this.department,
      required this.duty,
      required this.role,
      required this.accountStatus,
      required this.contractEnd,
      required this.contractArchiveStatus});
  factory EmployeeArchive.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return EmployeeArchive(
        id: intOf(j['id']),
        departmentId: intOf(j['departmentId']),
        name: textOf(j['name']),
        department: textOf(j['department']),
        duty: textOf(j['duty']),
        role: textOf(j['role']),
        accountStatus: textOf(j['accountStatus'], 'ACTIVE'),
        contractEnd: textOf(j['contractEnd']),
        contractArchiveStatus: textOf(j['contractArchiveStatus'], 'MISSING'));
  }
  bool get active => accountStatus.toUpperCase() == 'ACTIVE';
  EmployeeArchive copyWith(
          {String? contractEnd, String? contractArchiveStatus}) =>
      EmployeeArchive(
          id: id,
          departmentId: departmentId,
          name: name,
          department: department,
          duty: duty,
          role: role,
          accountStatus: accountStatus,
          contractEnd: contractEnd ?? this.contractEnd,
          contractArchiveStatus:
              contractArchiveStatus ?? this.contractArchiveStatus);
  int? daysToContractEnd(DateTime now) {
    if (contractEnd.isEmpty) {
      return null;
    }
    final end = DateTime.tryParse(contractEnd);
    if (end == null) {
      return null;
    }
    final today = DateTime(now.year, now.month, now.day);
    return DateTime(end.year, end.month, end.day).difference(today).inDays;
  }

  bool contractExpiring(DateTime now, {int within = 30}) {
    final days = daysToContractEnd(now);
    return active && days != null && days >= 0 && days <= within;
  }
}

String crmStatusLabel(String status) =>
    const {
      'PENDING': '待处理',
      'IN_PROGRESS': '进行中',
      'COMPLETED': '已完成',
      'PLANNED': '待开展',
      'CANCELLED': '已取消',
    }[status] ??
    status;

String crmActivityKindLabel(String kind) =>
    const {
      'MALL': '商城订单',
      'PERFORMANCE': '演出活动',
      'BANQUET': '高端私宴',
      'VISIT': '企业参访',
      'SALON': '线下沙龙',
      'SERVICE': '会员服务',
      'FOLLOW_UP': '客户跟进',
      'OFFLINE_ORDER': '线下业务登记',
    }[kind] ??
    '其他业务';

String crmOrderStatusLabel(String status) =>
    const {
      'PENDING': '待付款',
      'PAID': '已付款',
      'SHIPPED': '已发货',
      'COMPLETED': '已完成',
      'CANCELLED': '已取消',
      'REFUNDED': '已退款',
    }[status.toUpperCase()] ??
    '状态待同步';

String crmPassStatusLabel(String status) =>
    const {
      'ACTIVE': '有效',
      'EXPIRED': '已过期',
      'DISABLED': '已停用',
      'FROZEN': '已冻结',
      'USED_UP': '次数已用完',
      'USED': '已核销',
    }[status.toUpperCase()] ??
    status;

String crmMemberStatusLabel(String status) =>
    const {
      'ACTIVE': '有效',
      'EXPIRED': '已过期',
      'INACTIVE': '非会员/未激活',
      'DISABLED': '已停用',
    }[status.toUpperCase()] ??
    status;

class CrmMallOrder {
  final String id, customerId, orderNo, itemSummary, createdAt, status;
  final int amountFen;
  final String userName,
      memberExpiresAt,
      memberRemark,
      recipientName,
      recipientPhone,
      recipientAddress,
      transactionNo,
      courierCompany,
      trackingNo,
      paymentStatus;
  final int? savedAmountFen, activityCount, notWonCount, paidAmountFen;
  const CrmMallOrder(
      {required this.id,
      this.customerId = '',
      required this.orderNo,
      required this.itemSummary,
      required this.createdAt,
      required this.status,
      required this.amountFen,
      this.userName = '',
      this.memberExpiresAt = '',
      this.memberRemark = '',
      this.recipientName = '',
      this.recipientPhone = '',
      this.recipientAddress = '',
      this.transactionNo = '',
      this.courierCompany = '',
      this.trackingNo = '',
      this.paymentStatus = '',
      this.savedAmountFen,
      this.activityCount,
      this.notWonCount,
      this.paidAmountFen});
  factory CrmMallOrder.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmMallOrder(
        id: textOf(j['id']),
        customerId: textOf(j['customerId']),
        orderNo: textOf(j['orderNo']),
        itemSummary: textOf(j['itemSummary'], textOf(j['productSummary'])),
        createdAt: textOf(j['createdAt'], textOf(j['orderTime'])),
        status: textOf(j['status'], 'UNKNOWN'),
        amountFen: intOf(j['amountFen']),
        userName: textOf(j['userName']),
        memberExpiresAt: textOf(j['memberExpiresAt']),
        memberRemark: textOf((j['memberRemark'] ?? j['memberNote'])),
        recipientName: textOf(j['recipientName']),
        recipientPhone: textOf(j['recipientPhone']),
        recipientAddress: textOf(j['recipientAddress']),
        transactionNo: textOf((j['transactionNo'] ?? j['transactionNumber'])),
        courierCompany: textOf(j['courierCompany']),
        trackingNo: textOf((j['trackingNo'] ?? j['trackingNumber'])),
        paymentStatus: textOf(j['paymentStatus']),
        savedAmountFen: j['savedAmountFen'] == null
            ? null
            : int.tryParse(j['savedAmountFen'].toString()),
        activityCount: j['activityCount'] == null
            ? null
            : int.tryParse(j['activityCount'].toString()),
        notWonCount: (j['notWonCount'] ?? j['nonWinningCount']) == null
            ? null
            : int.tryParse((j['notWonCount'] ?? j['nonWinningCount']).toString()),
        paidAmountFen: j['paidAmountFen'] == null
            ? null
            : int.tryParse(j['paidAmountFen'].toString()));
  }
}

class CrmTicketUsage {
  final String id, eventTitle, usedAt, venue, status;
  const CrmTicketUsage(
      {required this.id,
      required this.eventTitle,
      required this.usedAt,
      required this.venue,
      required this.status});
  factory CrmTicketUsage.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmTicketUsage(
        id: textOf(j['id']),
        eventTitle: textOf(j['eventTitle'], textOf(j['eventName'])),
        usedAt: textOf(j['usedAt']),
        venue: textOf(j['venue']),
        status: textOf(j['status'], 'USED'));
  }
}

class CrmTicketPass {
  final String id, cardNo, tier, status, validFrom, validUntil;
  final int usedCount, totalCount;
  final List<CrmTicketUsage> usages;
  const CrmTicketPass(
      {required this.id,
      required this.cardNo,
      required this.tier,
      required this.status,
      required this.validFrom,
      required this.validUntil,
      required this.usedCount,
      required this.totalCount,
      this.usages = const []});
  factory CrmTicketPass.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmTicketPass(
        id: textOf(j['id']),
        cardNo: textOf(j['cardNo']),
        tier: textOf(j['tier'], '演出年卡'),
        status: textOf(j['status'], 'ACTIVE'),
        validFrom: textOf(j['validFrom']),
        validUntil: textOf(j['validUntil']),
        usedCount: intOf(j['usedCount']),
        totalCount: intOf(j['totalCount']),
        usages: listOf(j['usages']).map(CrmTicketUsage.fromJson).toList());
  }
  int get remaining => (totalCount - usedCount).clamp(0, 999999).toInt();
  bool canRedeemAt(DateTime now) {
    final from = DateTime.tryParse(validFrom);
    final until = DateTime.tryParse(validUntil);
    final day = DateTime(now.year, now.month, now.day);
    return status == 'ACTIVE' &&
        remaining > 0 &&
        from != null &&
        until != null &&
        !day.isBefore(DateTime(from.year, from.month, from.day)) &&
        !day.isAfter(DateTime(until.year, until.month, until.day));
  }
}

class CrmBenefitRedemption {
  final String id,
      benefitId,
      benefitTitle,
      redeemedAt,
      operatorName,
      activityTitle,
      note;
  const CrmBenefitRedemption(
      {required this.id,
      required this.benefitId,
      required this.benefitTitle,
      required this.redeemedAt,
      required this.operatorName,
      required this.activityTitle,
      required this.note});
  factory CrmBenefitRedemption.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmBenefitRedemption(
        id: textOf(j['id']),
        benefitId: textOf(j['benefitId']),
        benefitTitle: textOf(j['benefitTitle']),
        redeemedAt: textOf(j['redeemedAt']),
        operatorName: textOf(j['operatorName']),
        activityTitle: textOf(j['activityTitle']),
        note: textOf(j['note']));
  }
}

class CrmContractDocument {
  final String id,
      employeeId,
      fileName,
      fileType,
      uploadedAt,
      status,
      downloadUrl;
  const CrmContractDocument(
      {required this.id,
      required this.employeeId,
      required this.fileName,
      required this.fileType,
      required this.uploadedAt,
      required this.status,
      this.downloadUrl = ''});
  factory CrmContractDocument.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmContractDocument(
        id: textOf(j['id']),
        employeeId: textOf(j['employeeId']),
        fileName: textOf(j['fileName']),
        fileType: textOf(j['fileType']),
        uploadedAt: textOf(j['uploadedAt']),
        status: textOf(j['status'], 'MISSING'),
        downloadUrl: textOf(j['downloadUrl']));
  }
}

/// Money uses integer cents (fen) to avoid floating point accounting errors.
class CrmRevenueSummary {
  final String month;
  final int totalAmountFen, orderCount;
  final Map<String, int> byBusinessFen;
  const CrmRevenueSummary(
      {required this.month,
      required this.totalAmountFen,
      required this.orderCount,
      required this.byBusinessFen});
  factory CrmRevenueSummary.fromJson(dynamic raw) {
    final j = mapOf(raw);
    final source = mapOf(j['byBusinessFen']);
    return CrmRevenueSummary(
        month: textOf(j['month']),
        totalAmountFen: intOf(j['totalAmountFen']),
        orderCount: intOf(j['orderCount']),
        byBusinessFen: source.map((k, v) => MapEntry(k, intOf(v))));
  }
  static String amountLabel(int fen) {
    final positive = fen.abs();
    return '${fen < 0 ? '-' : ''}¥${positive ~/ 100}.${(positive % 100).toString().padLeft(2, '0')}';
  }
}

/// A server-verified candidate already belonging to the customer (or eligible staff).
class CrmCandidate {
  final String id, label, detail;
  const CrmCandidate({required this.id, required this.label, this.detail = ''});
  factory CrmCandidate.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmCandidate(
        id: textOf(j['id']),
        label: textOf(j['label']),
        detail: textOf(j['detail']));
  }
}

/// Source is optional for backwards compatibility. Never infer a missing source.
String crmRecordSourceLabel(String source) =>
    switch (source.trim().toUpperCase()) {
      'MOBILE' => '移动端',
      'ADMIN' || 'WEB' || 'ADMIN_WEB' => '管理端',
      'SYSTEM' => '系统同步',
      'DEMO' => '演示数据',
      _ => '来源未提供',
    };

class CrmAuditEntry {
  final String action, operatorName, createdAt, summary, source;
  const CrmAuditEntry(
      {required this.action,
      required this.operatorName,
      required this.createdAt,
      required this.summary,
      this.source = ''});
  factory CrmAuditEntry.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmAuditEntry(
        action: textOf(j['action']),
        operatorName: textOf(j['operatorName']),
        createdAt: textOf(j['createdAt']),
        summary: textOf(j['summary']),
        source: textOf(j['source']));
  }
}

/// Requests are not approvals, payments, or changes to entitlements.
class CrmServiceRequest {
  final String id,
      type,
      targetId,
      reason,
      status,
      operatorName,
      createdAt,
      source,
      reviewerName,
      reviewedAt,
      reviewNote;
  final int operatorId;
  const CrmServiceRequest(
      {required this.id,
      required this.type,
      required this.targetId,
      required this.reason,
      required this.status,
      required this.operatorName,
      required this.createdAt,
      this.operatorId = 0,
      this.source = '',
      this.reviewerName = '',
      this.reviewedAt = '',
      this.reviewNote = ''});
  factory CrmServiceRequest.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmServiceRequest(
        id: textOf(j['id']),
        type: textOf(j['type']),
        targetId: textOf(j['targetId']),
        reason: textOf(j['reason']),
        status: textOf(j['status']),
        operatorName: textOf(j['operatorName']),
        createdAt: textOf(j['createdAt']),
        operatorId: intOf(j['operatorId']),
        source: textOf(j['source']),
        reviewerName: textOf(j['reviewerName']),
        reviewedAt: textOf(j['reviewedAt']),
        reviewNote: textOf(j['reviewNote']));
  }
}

String crmRequestLabel(String type) =>
    const {
      'BENEFIT_CONFIG': '权益配置/补发申请',
      'REDEMPTION_REVERSAL': '核销纠错申请',
      'TICKET_RENEWAL': '年卡续期申请',
    }[type] ??
    type;
String crmRequestStatusLabel(String status) =>
    const {
      'PENDING': '待审核',
      'APPROVED': '已批准',
      'REJECTED': '已驳回',
      'COMPLETED': '已处理',
      'CANCELLED': '已取消',
    }[status] ??
    status;

/// A manually registered offline order, not a settled or synced mall transaction.
class CrmOfflineOrder {
  final String id, referenceNo, summary, date, note, status, operatorName;
  final int amountFen, operatorId;
  const CrmOfflineOrder(
      {required this.id,
      required this.referenceNo,
      required this.summary,
      required this.date,
      required this.note,
      required this.status,
      required this.operatorName,
      required this.amountFen,
      this.operatorId = 0});
  factory CrmOfflineOrder.fromJson(dynamic raw) {
    final j = mapOf(raw);
    return CrmOfflineOrder(
        id: textOf(j['id']),
        referenceNo: textOf(j['referenceNo']),
        summary: textOf(j['summary']),
        date: textOf(j['date']),
        note: textOf(j['note']),
        status: textOf(j['status']),
        operatorName: textOf(j['operatorName']),
        amountFen: intOf(j['amountFen']),
        operatorId: intOf(j['operatorId']));
  }
}
