import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';
import 'crm_customer_form_page.dart';
import '../crm/crm_follow_up_note.dart';
import 'crm_follow_up_form_page.dart';
import 'crm_owner_picker_page.dart';
import 'crm_contacts_page.dart';
import 'crm_follow_up_list_page.dart';

class CrmCustomerDetailPage extends StatefulWidget {
  final AppState app;
  final CrmCustomer customer;
  const CrmCustomerDetailPage(
      {super.key, required this.app, required this.customer});

  @override
  State<CrmCustomerDetailPage> createState() => _CrmCustomerDetailPageState();
}

class _LoadResult<T> {
  final T? value;
  final Object? error;
  const _LoadResult.success(this.value) : error = null;
  const _LoadResult.failure(this.error) : value = null;
}

class _CustomerDetailData {
  final _LoadResult<List<CrmBenefit>> benefits;
  final _LoadResult<List<CrmBenefitRedemption>> redemptions;
  final _LoadResult<List<CrmActivity>> activities;
  final _LoadResult<List<CrmMallOrder>> orders;
  final _LoadResult<CrmTicketPass?> ticketPass;
  final _LoadResult<List<CrmContact>> contacts;
  const _CustomerDetailData(
      {required this.benefits,
      required this.redemptions,
      required this.activities,
      required this.orders,
      required this.ticketPass,
      required this.contacts});
}

class _CrmCustomerDetailPageState extends State<CrmCustomerDetailPage> {
  late CrmCustomer _customer;
  late Future<_CustomerDetailData> _future;
  bool _writing = false;

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _reload();
  }

  Future<_LoadResult<T>> _safe<T>(Future<T> Function() load) async {
    try {
      return _LoadResult<T>.success(await load());
    } catch (error) {
      return _LoadResult<T>.failure(error);
    }
  }

  void _reload() {
    final user = widget.app.user!;
    final gateway = widget.app.crmGateway;
    final access = CrmAccess.forUser(user);
    _future = Future.wait<Object>([
      _safe(() => gateway.benefits(user, _customer.id)),
      _safe(() => gateway.benefitRedemptions(user, _customer.id)),
      _safe(() => gateway.customerFollowUps(user, _customer.id)),
      access.mallOrders
          ? _safe(() => gateway.mallOrders(user, _customer.id))
          : Future.value(const _LoadResult<List<CrmMallOrder>>.success([])),
      _safe(() => gateway.ticketPass(user, _customer.id)),
      access.contacts
          ? _safe(() => gateway.contacts(user, _customer.id))
          : Future.value(const _LoadResult<List<CrmContact>>.success([])),
    ]).then((values) => _CustomerDetailData(
          benefits: values[0] as _LoadResult<List<CrmBenefit>>,
          redemptions: values[1] as _LoadResult<List<CrmBenefitRedemption>>,
          activities: values[2] as _LoadResult<List<CrmActivity>>,
          orders: values[3] as _LoadResult<List<CrmMallOrder>>,
          ticketPass: values[4] as _LoadResult<CrmTicketPass?>,
          contacts: values[5] as _LoadResult<List<CrmContact>>,
        ));
  }

  Future<void> _refresh() async {
    setState(_reload);
    await _future;
  }

  Future<void> _editCustomer() async {
    if (_writing) {
      return;
    }
    final values =
        await Navigator.of(context).push<Map<String, String>>(MaterialPageRoute(
      builder: (_) => CrmCustomerFormPage(
          initial: _customer,
          editMembership: CrmAccess.forUser(widget.app.user).editMembership,
          editBasic: CrmAccess.forUser(widget.app.user).editCustomers,
          editSensitiveFields:
              CrmAccess.forUser(widget.app.user).sensitiveCustomers),
    ));
    if (values == null || !mounted) {
      return;
    }
    setState(() => _writing = true);
    try {
      final updated = await widget.app.crmGateway.updateCustomer(
        widget.app.user!,
        _customer.id,
        name: values['name']!,
        category: values['category']!,
        business: values['business']!,
        tier: values['tier']!,
        memberExpiresAt: values['memberExpiresAt']!,
        linkedMallMemberId: values['linkedMallMemberId']!,
        linkedTicketCardId: values['linkedTicketCardId']!,
        remark: values['remark']!,
        businessCreditCode:
            CrmAccess.forUser(widget.app.user).sensitiveCustomers
                ? (values['businessCreditCode'] ?? '')
                : _customer.businessCreditCode,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _customer = updated;
        _reload();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('客户档案已更新')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('更新失败：$error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _writing = false);
      }
    }
  }

  Future<void> _openContacts() async {
    final user = widget.app.user!;
    final access = CrmAccess.forUser(user);
    if (!access.contacts) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CrmContactsPage(
              customer: _customer,
              canManage: access.manageContacts,
              canEditSensitive: access.sensitiveCustomers,
              load: () => widget.app.crmGateway.contacts(user, _customer.id),
              save: (
                      {String? contactId,
                      required String name,
                      required String position,
                      required String phone,
                      required String email,
                      required String note,
                      required bool isPrimary,
                      required bool active}) =>
                  widget.app.crmGateway.saveContact(user, _customer.id,
                      contactId: contactId,
                      name: name,
                      position: position,
                      phone: phone,
                      email: email,
                      note: note,
                      isPrimary: isPrimary,
                      active: active),
            )));
  }

  Future<void> _openAllFollowUps() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CrmFollowUpListPage(
            app: widget.app,
            customer: _customer,
            canEdit: _canEditActivity,
            onEdit: (activity) => _editFollowUp(initial: activity))));
    if (mounted) await _refresh();
  }

  Future<void> _editFollowUp({CrmActivity? initial}) async {
    if (_writing) return;
    final user = widget.app.user!;
    if (!CrmAccess.forUser(user).writeActivities ||
        (initial != null && !_canEditActivity(initial))) {
      return;
    }
    final draft = await Navigator.of(context).push<CrmFollowUpDraft>(
      MaterialPageRoute(
        builder: (_) => CrmFollowUpFormPage(
          app: widget.app,
          customer: _customer,
          initial: initial,
        ),
      ),
    );
    if (draft == null || !mounted || _writing) return;
    setState(() => _writing = true);
    try {
      final gateway = widget.app.crmGateway;
      if (initial == null) {
        await gateway.addActivity(
          user,
          customerId: _customer.id,
          kind: 'FOLLOW_UP',
          title: draft.title,
          date: draft.date,
          status: draft.status,
          participantIds: draft.participantIds,
          note: draft.note,
        );
      } else {
        await gateway.updateActivity(
          user,
          _customer.id,
          initial.id,
          title: draft.title,
          date: draft.date,
          status: draft.status,
          participantIds: draft.participantIds,
          note: draft.note,
        );
      }
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('客户跟进已保存')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  String _followUpStatus(String status) =>
      const {
        'PLANNED': '待跟进',
        'IN_PROGRESS': '跟进中',
        'COMPLETED': '已完成',
        'CANCELLED': '已取消',
      }[status] ??
      crmStatusLabel(status);

  Widget _section(String title, Widget content, {String? subtitle, Key? key}) =>
      Card(
        key: key,
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Palette.deep)),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(subtitle,
                  style: const TextStyle(fontSize: 11, color: Palette.muted)),
            ],
            const SizedBox(height: 9),
            content,
          ]),
        ),
      );

  Widget _loadError(Object? error, String section) => Text(
        error == null ? '暂时没有记录' : '$section暂不可用：$error',
        style: const TextStyle(fontSize: 12, color: Palette.muted),
      );

  Widget _buildMallOrders(_LoadResult<List<CrmMallOrder>> result) {
    final orders = result.value ?? const <CrmMallOrder>[];
    final access = CrmAccess.forUser(widget.app.user);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('来源：线上商城 · 支付及退款状态由原系统维护',
          style: TextStyle(fontSize: 12, color: Palette.muted)),
      if (access.linkSources && _customer.linkedMallMemberId.isEmpty)
        TextButton.icon(
            key: const Key('crm_link_mall'),
            onPressed: _writing ? null : () => _chooseSource('MALL'),
            icon: const Icon(Icons.link),
            label: const Text('关联商城会员')),
      if (!access.mallOrders)
        const Text('当前账号无订单明细权限', style: TextStyle(color: Palette.muted))
      else if (result.error != null)
        _loadError(result.error, '商城订单')
      else if (orders.isEmpty)
        const Text('暂无已关联的商城订单', style: TextStyle(color: Palette.muted)),
      for (final order in orders)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading:
              const Icon(Icons.shopping_bag_outlined, color: Palette.primary),
          title: Text(order.orderNo,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
              '${order.itemSummary}\n${order.createdAt} · ${crmOrderStatusLabel(order.status)}'),
          isThreeLine: true,
          onTap: () => _showOrder(order),
          trailing:
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(CrmRevenueSummary.amountLabel(order.amountFen),
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: Palette.deep)),
            const Icon(Icons.chevron_right, size: 16),
          ]),
        ),
    ]);
  }

  Widget _buildTicketPass(_LoadResult<CrmTicketPass?> result) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (CrmAccess.forUser(widget.app.user).linkSources &&
            _customer.linkedTicketCardId.isEmpty)
          TextButton.icon(
              key: const Key('crm_link_ticket'),
              onPressed: _writing ? null : () => _chooseSource('TICKET'),
              icon: const Icon(Icons.link),
              label: const Text('关联演出年卡')),
        _ticketContents(result),
        if (result.value != null)
          const Text('年卡使用、续期由管理端及票务系统维护。',
              style: TextStyle(fontSize: 12, color: Palette.muted)),
      ]);

  Widget _ticketContents(_LoadResult<CrmTicketPass?> result) {
    if (result.error != null) {
      return _loadError(result.error, '演出年卡');
    }
    final pass = result.value;
    if (pass == null) {
      if (_customer.annualCardLimit <= 0) {
        return const Text('暂无关联的演出年卡', style: TextStyle(color: Palette.muted));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            '已使用 ${_customer.annualCardUsed} / ${_customer.annualCardLimit} 次'),
        const SizedBox(height: 6),
        LinearProgressIndicator(
            value: _customer.annualCardLimit == 0
                ? 0
                : (_customer.annualCardUsed / _customer.annualCardLimit)
                    .clamp(0.0, 1.0)
                    .toDouble()),
        const SizedBox(height: 5),
        const Text('年卡关联详情尚未返回',
            style: TextStyle(fontSize: 11, color: Palette.muted)),
      ]);
    }
    final progress = pass.totalCount <= 0
        ? 0.0
        : (pass.usedCount / pass.totalCount).clamp(0.0, 1.0).toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(pass.tier, style: const TextStyle(fontWeight: FontWeight.w800)),
      Text('年卡编号：${pass.cardNo}'),
      Text('状态：${crmPassStatusLabel(pass.status)}'),
      Text('有效期：${pass.validFrom} 至 ${pass.validUntil}'),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: LinearProgressIndicator(value: progress, minHeight: 7)),
        const SizedBox(width: 10),
        Text('已用 ${pass.usedCount}/${pass.totalCount} 次'),
      ]),
      Text('剩余 ${pass.remaining} 次',
          style: const TextStyle(color: Palette.primary)),
      if (pass.usages.isNotEmpty) ...[
        const Divider(height: 20),
        const Text('历史核销场次', style: TextStyle(fontWeight: FontWeight.w700)),
        for (final usage in pass.usages)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.confirmation_number_outlined, size: 20),
            title: Text(usage.eventTitle),
            subtitle: Text(
                '${usage.usedAt} · ${usage.venue} · ${crmPassStatusLabel(usage.status)}'),
          ),
      ],
    ]);
  }

  Widget _buildBenefits(_LoadResult<List<CrmBenefit>> result) {
    if (result.error != null) return _loadError(result.error, '会员权益');
    final benefits = result.value ?? const <CrmBenefit>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('权益由管理端配置及维护，移动端仅供查看。',
          style: TextStyle(fontSize: 12, color: Palette.muted)),
      if (benefits.isEmpty)
        const Text('暂未配置会员权益', style: TextStyle(color: Palette.muted)),
      for (final benefit in benefits)
        ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(benefit.title),
            subtitle: Text(
                '已用 ${benefit.used}/${benefit.total} · ${crmStatusLabel(benefit.serviceStatus)}'),
            trailing: Text('剩余 ${benefit.remaining}',
                style: const TextStyle(color: Palette.muted))),
    ]);
  }

  Widget _buildRedemptions(_LoadResult<List<CrmBenefitRedemption>> result) {
    if (result.error != null) {
      return _loadError(result.error, '权益履约流水');
    }
    final items = result.value ?? const <CrmBenefitRedemption>[];
    if (items.isEmpty) {
      return const Text('暂无权益核销记录', style: TextStyle(color: Palette.muted));
    }
    return Column(children: [
      for (final item in items)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.verified_outlined, color: Palette.sage),
          title: Text(item.benefitTitle),
          subtitle: Text([
            '${item.redeemedAt} · ${item.operatorName}',
            [item.activityTitle, if (item.note.isNotEmpty) item.note]
                .join(' · ')
          ].join('\n')),
          isThreeLine: true,
        ),
    ]);
  }

  String _participantLabel(CrmActivity activity) =>
      activity.participantNames.isEmpty
          ? '${activity.participantIds.length} 人'
          : activity.participantNames.join('、');

  bool _canEditActivity(CrmActivity activity) {
    final user = widget.app.user!;
    return CrmAccess.forUser(user).writeActivities &&
        activity.kind != 'MALL' &&
        const {'PLANNED', 'IN_PROGRESS'}.contains(activity.status) &&
        (const {'FOUNDER', 'DEPT_MANAGER', 'OPERATIONS_PARTNER'}
                .contains(user.role) ||
            user.permissions.contains('CRM_ACTIVITY_MANAGE') ||
            activity.participantIds.contains(user.id));
  }

  Widget _buildContacts(_LoadResult<List<CrmContact>> result) {
    final canManage = CrmAccess.forUser(widget.app.user).manageContacts;
    if (result.error != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _loadError(result.error, '客户联系人'),
        _recordEntry(
          key: const Key('crm_customer_contacts_entry'),
          icon: Icons.contacts_outlined,
          title: canManage ? '打开联系人管理' : '查看联系人',
          subtitle: canManage ? '查看或维护客户联系人' : '查看当前账号获授权的联系人信息',
          onTap: _openContacts,
        ),
      ]);
    }
    final contacts = result.value ?? const <CrmContact>[];
    final active = contacts.where((item) => item.active).toList();
    CrmContact? primary;
    for (final item in active) {
      if (item.isPrimary) {
        primary = item;
        break;
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (primary != null)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(child: Icon(Icons.star_outline)),
          title: Text(primary.name,
              style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text([
            if (primary.position.isNotEmpty) primary.position,
            if (primary.phone.isNotEmpty) '电话：${primary.phone}',
            if (primary.email.isNotEmpty) '邮箱：${primary.email}',
          ].join(' · ')),
        )
      else
        const Text('暂无有效主要联系人', style: TextStyle(color: Palette.muted)),
      _recordEntry(
        key: const Key('crm_customer_contacts_entry'),
        icon: Icons.contacts_outlined,
        title: canManage ? '联系人管理' : '查看联系人',
        subtitle: canManage
            ? '共 ${active.length} 位有效联系人 · 管理职务、电话和邮箱'
            : '共 ${active.length} 位有效联系人 · 联系方式按权限脱敏',
        onTap: _openContacts,
      ),
    ]);
  }

  Widget _buildFollowUps(_LoadResult<List<CrmActivity>> result) {
    final rows = (result.value ?? const <CrmActivity>[])
        .where((a) => a.kind == 'FOLLOW_UP')
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final access = CrmAccess.forUser(widget.app.user);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        if (access.writeActivities)
          Expanded(
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                      key: const Key('crm_add_followup'),
                      onPressed: _writing ? null : () => _editFollowUp(),
                      icon: const Icon(Icons.add),
                      label: const Text('新增跟进')))),
        const Spacer(),
        TextButton.icon(
            onPressed: _openAllFollowUps,
            icon: const Icon(Icons.list_alt_outlined),
            label: const Text('查看全部')),
      ]),
      if (result.error != null)
        _loadError(result.error, '客户跟进记录')
      else if (rows.isEmpty)
        const Text('暂无跟进记录', style: TextStyle(color: Palette.muted)),
      for (final a in rows) ...[
        const Divider(height: 20),
        _followUpCard(a),
      ],
    ]);
  }

  Widget _followUpCard(CrmActivity activity) {
    final note = CrmFollowUpNote.parse(activity.note);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Text(activity.title,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: Palette.deep))),
        Text(_followUpStatus(activity.status),
            style: const TextStyle(
                color: Palette.primary, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 6),
      Text('跟进日期：${activity.date}'),
      Text('记录人：${activity.ownerName.isEmpty ? '未提供' : activity.ownerName}'),
      Text('参与人员：${_participantLabel(activity)}'),
      Text('跟进方式：${note.method.isEmpty ? '未记录' : note.method}'),
      const SizedBox(height: 6),
      Text('沟通内容：${note.content.isEmpty ? '未填写' : note.content}'),
      if (note.feedback.isNotEmpty) Text('客户反馈：${note.feedback}'),
      if (note.nextPlan.isNotEmpty) Text('下次计划：${note.nextPlan}'),
      if (note.nextDate.isNotEmpty)
        Text('下次跟进日期：${note.nextDate}',
            style: const TextStyle(color: Palette.primary)),
      if (_canEditActivity(activity))
        Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
                onPressed:
                    _writing ? null : () => _editFollowUp(initial: activity),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('编辑跟进记录'))),
    ]);
  }

  Future<void> _showOrder(CrmMallOrder order) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _CrmMallOrderDetailPage(order: order),
      ),
    );
  }

  Future<void> _chooseSource(String type) async {
    if (_writing) {
      return;
    }
    final gateway = widget.app.crmGateway;
    final user = widget.app.user!;
    final id = _customer.id;
    final label = type == 'MALL' ? '关联商城会员' : '关联演出年卡';
    final candidate = await Navigator.of(context).push<CrmCandidate>(
        MaterialPageRoute(
            builder: (_) => _CrmCandidatePage(
                title: label,
                load: (search) =>
                    gateway.candidates(user, id, type, search: search))));
    if (candidate == null || !mounted || _writing) {
      return;
    }
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _CrmCandidateConfirmPage(
        title: label,
        customer: _customer,
        candidate: candidate,
      ),
    ));
    if (ok != true || !mounted || _writing) {
      return;
    }
    setState(() => _writing = true);
    try {
      final updated = await gateway.linkSource(user, id, type, candidate.id);
      if (!mounted) {
        return;
      }
      setState(() {
        _customer = updated;
        _reload();
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$label成功')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$label失败：$error')));
      }
    } finally {
      if (mounted) {
        setState(() => _writing = false);
      }
    }
  }

  Future<void> _assignOwners() async {
    if (_writing || !CrmAccess.forUser(widget.app.user).assignOwners) return;
    final gateway = widget.app.crmGateway;
    final user = widget.app.user!;
    final id = _customer.id;
    final selected = await Navigator.of(context).push<CrmOwnerAssignmentDraft>(
        MaterialPageRoute(
            builder: (_) => CrmOwnerPickerPage(
                customer: _customer,
                load: (search) =>
                    gateway.candidates(user, id, 'OWNER', search: search))));
    if (selected == null || selected.ownerIds.isEmpty || !mounted || _writing) {
      return;
    }
    setState(() => _writing = true);
    try {
      final updated = await gateway.assignOwners(user, id, selected.ownerIds,
          handoverNote: selected.handoverNote);
      if (!mounted) return;
      setState(() {
        _customer = updated;
        _reload();
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('负责人分配成功')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('负责人分配失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  Future<void> _showAudit() async {
    final user = widget.app.user;
    if (user == null || !CrmAccess.forUser(user).auditRead) {
      return;
    }
    final customer = _customer;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _CustomerRecordsPage<CrmAuditEntry>(
              title: '客户操作记录',
              customer: customer,
              description: '查看该客户的资料变更、负责人分配、业务关联、权益核销等操作。正式模式显示后端统一返回的记录。',
              emptyLabel: '暂无客户操作记录',
              load: () => widget.app.crmGateway.audit(user, customer.id),
              row: (context, entry) => Card(
                  child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(entry.action,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(
                          '操作人：${entry.operatorName.isEmpty ? '未提供' : entry.operatorName}'),
                      Text(
                          '时间：${entry.createdAt.isEmpty ? '未提供' : entry.createdAt}'),
                      Text('来源：${crmRecordSourceLabel(entry.source)}'),
                      if (entry.summary.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(entry.summary),
                      ],
                    ]),
              )),
            )));
  }

  Future<void> _showOwnerHistory() async {
    final user = widget.app.user;
    if (user == null || !CrmAccess.forUser(user).auditRead) return;
    final customer = _customer;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _CustomerRecordsPage<CrmAuditEntry>(
              title: '负责人变更历史',
              customer: customer,
              description: '记录客户主要负责人及协作负责人的调整。正式模式以服务端审计记录为准。',
              emptyLabel: '暂无负责人变更记录',
              load: () async =>
                  (await widget.app.crmGateway.audit(user, customer.id))
                      .where((entry) =>
                          entry.action.contains('负责人') ||
                          entry.action.toUpperCase().contains('OWNER'))
                      .toList(),
              row: (context, entry) => Card(
                  child: ListTile(
                leading: const Icon(Icons.swap_horiz, color: Palette.primary),
                title: Text(
                    entry.summary.isEmpty ? entry.action : entry.summary,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${entry.operatorName} · ${entry.createdAt} · ${crmRecordSourceLabel(entry.source)}'),
              )),
            )));
  }

  Widget _recordEntry(
          {required Key key,
          required IconData icon,
          required String title,
          required String subtitle,
          required VoidCallback onTap}) =>
      ListTile(
        key: key,
        contentPadding: EdgeInsets.zero,
        isThreeLine: true,
        leading: Icon(icon, color: Palette.primary),
        title: Text(title,
            style: const TextStyle(
                fontWeight: FontWeight.w700, color: Palette.deep)),
        subtitle: Text(subtitle,
            style: const TextStyle(fontSize: 12, color: Palette.muted)),
        trailing: const Icon(Icons.chevron_right, color: Palette.muted),
        onTap: onTap,
      );

  Widget _recordsSection() => _section(
      '业务与操作记录',
      Column(children: [
        _recordEntry(
            key: const Key('crm_customer_audit_entry'),
            icon: Icons.history,
            title: '客户操作记录',
            subtitle: '查看资料变更、业务关联及权益记录',
            onTap: _showAudit),
        const Divider(height: 1),
        _recordEntry(
            key: const Key('crm_owner_history_entry'),
            icon: Icons.swap_horiz,
            title: '负责人变更历史',
            subtitle: '查看主要负责人及协作负责人调整记录',
            onTap: _showOwnerHistory),
      ]),
      key: const Key('crm_records_section'));

  @override
  Widget build(BuildContext context) {
    final access = CrmAccess.forUser(widget.app.user);
    final customer = _customer;
    return Scaffold(
      appBar: AppBar(
        title: const SizedBox.shrink(),
        actions: [
          if (access.editCustomers || access.editMembership)
            IconButton(
              key: const Key('crm_edit_customer'),
              tooltip: '编辑客户档案',
              onPressed: _writing ? null : _editCustomer,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<_CustomerDetailData>(
          future: _future,
          builder: (context, snapshot) {
            final data = snapshot.data;
            return ListView(
              key: const Key('crm_customer_detail'),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              children: [
                Text(customer.name,
                    style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                        color: Palette.deep)),
                const SizedBox(height: 4),
                Text(
                    '${customer.id} · ${customer.isCompany ? '企业客户' : '个人客户'} · ${customer.business}',
                    style: const TextStyle(color: Palette.muted)),
                const SizedBox(height: 14),
                _section(
                    '客户基础信息',
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!customer.isCompany) ...[
                            Text('会员级别：${customer.memberTier}'),
                            Text(
                                '会员状态：${crmMemberStatusLabel(customer.effectiveMemberStatus)}'),
                            Text(
                                '会员到期：${customer.memberExpiresAt.isEmpty ? '未设置' : customer.memberExpiresAt}'),
                          ],
                          if (customer.memberJoinedAt.isNotEmpty)
                            Text('入会时间：${customer.memberJoinedAt}'),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text.rich(
                                  TextSpan(children: [
                                    const TextSpan(
                                      text: '服务负责人：',
                                      style: TextStyle(color: Palette.muted),
                                    ),
                                    TextSpan(
                                      text: customer.ownerNames.isEmpty
                                          ? (customer.ownerIds.isEmpty
                                              ? '暂未分配'
                                              : customer.ownersLabel)
                                          : '主要：${customer.ownerNames.first}${customer.ownerNames.length > 1 ? '  ·  协作：${customer.ownerNames.skip(1).join('、')}' : ''}',
                                      style: const TextStyle(
                                          color: Palette.deep,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ]),
                                  key: const Key('crm_owner_names'),
                                ),
                              ),
                              if (access.assignOwners)
                                IconButton(
                                  key: const Key('crm_assign_owner'),
                                  tooltip: '修改负责人分配',
                                  onPressed: _writing ? null : _assignOwners,
                                  icon: const Icon(Icons.edit_outlined,
                                      color: Palette.primary),
                                ),
                            ],
                          ),
                          if (customer.isCompany &&
                              (access.sensitiveCustomers
                                  ? customer.businessCreditCode.isNotEmpty
                                  : true))
                            Text(access.sensitiveCustomers
                                ? '统一社会信用代码：${customer.businessCreditCode}'
                                : '统一社会信用代码：仅授权人员可查看（如已录入）'),
                          if (customer.linkedMallMemberId.isNotEmpty)
                            Text('商城会员编号：${customer.linkedMallMemberId}'),
                          if (customer.linkedTicketCardId.isNotEmpty)
                            Text('演出年卡编号：${customer.linkedTicketCardId}'),
                          Text(
                              '联系方式：${customer.maskedContact.isEmpty ? '未提供' : customer.maskedContact}'),
                          Text(
                              '备注：${customer.remark.isEmpty ? '暂无' : customer.remark}'),
                        ])),
                if (snapshot.connectionState != ConnectionState.done)
                  const Center(
                      child: Padding(
                          padding: EdgeInsets.all(20),
                          child: CircularProgressIndicator())),
                if (data != null &&
                    snapshot.connectionState == ConnectionState.done) ...[
                  if (access.contacts)
                    _section('客户联系人', _buildContacts(data.contacts),
                        key: const Key('crm_contacts_section')),
                  _section('客户跟进记录', _buildFollowUps(data.activities),
                      key: const Key('crm_followups_section'),
                      subtitle: '最近 20 条跟进 · 按日期倒序展示沟通情况及后续安排'),
                  if (access.mallOrders || access.linkSources)
                    _section('商城订单', _buildMallOrders(data.orders),
                        key: const Key('crm_mall_orders_section'),
                        subtitle: '最近 20 笔订单 · 仅展示当前账号获授权的记录'),
                  if ((!customer.isCompany && access.linkSources) ||
                      customer.linkedTicketCardId.isNotEmpty ||
                      customer.annualCardLimit > 0)
                    _section('演出年卡与使用记录', _buildTicketPass(data.ticketPass),
                        key: const Key('crm_ticket_pass_section')),
                  _section(
                    '会员权益与服务履约',
                    _buildBenefits(data.benefits),
                    key: const Key('crm_benefits_section'),
                  ),
                  _section(
                    '权益核销历史',
                    _buildRedemptions(data.redemptions),
                    key: const Key('crm_redemptions_section'),
                  ),
                  if (access.auditRead) _recordsSection(),
                ],
                const SizedBox(height: 8),
                const Text(
                  '订单、联系方式及合同原件等敏感信息由后端按岗位权限返回；演示模式数据为虚构样例。',
                  style: TextStyle(color: Palette.muted, fontSize: 11),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A separate, refreshable customer-scoped record page. No local approvals.
class _CustomerRecordsPage<T> extends StatefulWidget {
  final String title, description, emptyLabel;
  final CrmCustomer customer;
  final Future<List<T>> Function() load;
  final Widget Function(BuildContext, T) row;
  const _CustomerRecordsPage(
      {required this.title,
      required this.description,
      required this.emptyLabel,
      required this.customer,
      required this.load,
      required this.row});

  @override
  State<_CustomerRecordsPage<T>> createState() =>
      _CustomerRecordsPageState<T>();
}

class _CustomerRecordsPageState<T> extends State<_CustomerRecordsPage<T>> {
  late Future<List<T>> _future;

  @override
  void initState() {
    super.initState();
    _future = Future<List<T>>.sync(widget.load);
  }

  Future<void> _refresh() async {
    final next = Future<List<T>>.sync(widget.load);
    setState(() {
      _future = next;
    });
    try {
      await next;
    } catch (_) {
      // FutureBuilder displays the error, including a retry action.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title), actions: [
          IconButton(
              key: const Key('crm_records_refresh'),
              tooltip: '刷新记录',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh)),
        ]),
        body: SafeArea(
            child: FutureBuilder<List<T>>(
          future: _future,
          builder: (context, snapshot) {
            final entries = snapshot.data ?? <T>[];
            return RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  key: const Key('crm_records_list'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(widget.customer.name,
                        style: const TextStyle(
                            fontSize: 20,
                            color: Palette.deep,
                            fontWeight: FontWeight.w800)),
                    Text('客户编号：${widget.customer.id}',
                        style: const TextStyle(color: Palette.muted)),
                    const SizedBox(height: 8),
                    Text(widget.description,
                        style: const TextStyle(
                            fontSize: 12, color: Palette.muted)),
                    const SizedBox(height: 12),
                    if (snapshot.connectionState != ConnectionState.done)
                      const Center(child: CircularProgressIndicator())
                    else if (snapshot.hasError) ...[
                      const Text('记录暂不可用，请刷新后重试。',
                          style: TextStyle(color: Palette.muted)),
                      TextButton(onPressed: _refresh, child: const Text('重试')),
                    ] else if (entries.isEmpty)
                      Padding(
                          padding: const EdgeInsets.all(24),
                          child: Center(child: Text(widget.emptyLabel)))
                    else ...[
                      const Text('最近 20 条授权记录',
                          style: TextStyle(fontSize: 12, color: Palette.muted)),
                      for (final entry in entries) widget.row(context, entry),
                    ],
                  ],
                ));
          },
        )),
      );
}

class _CrmCandidatePage extends StatefulWidget {
  final String title;
  final Future<List<CrmCandidate>> Function(String) load;
  const _CrmCandidatePage({required this.title, required this.load});
  @override
  State<_CrmCandidatePage> createState() => _CrmCandidatePageState();
}

class _CrmCandidatePageState extends State<_CrmCandidatePage> {
  late Future<List<CrmCandidate>> _future;
  final _search = TextEditingController();
  @override
  void initState() {
    super.initState();
    _future = widget.load('');
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _query() {
    setState(() {
      _future = widget.load(_search.text.trim());
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
          child: Column(children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
                controller: _search,
                onSubmitted: (_) => _query(),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                    hintText: '搜索已核验的候选记录',
                    suffixIcon: IconButton(
                        tooltip: '搜索',
                        onPressed: _query,
                        icon: const Icon(Icons.search))))),
        Expanded(
            child: FutureBuilder<List<CrmCandidate>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) {
                    return Center(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('候选记录暂不可用：${snap.error}'),
                      TextButton(onPressed: _query, child: const Text('重试'))
                    ]));
                  }
                  final rows = snap.data ?? const <CrmCandidate>[];
                  if (rows.isEmpty) {
                    return const Center(child: Text('没有匹配的授权候选记录'));
                  }
                  return ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) => ListTile(
                          title: Text(rows[i].label),
                          subtitle: Text(rows[i].detail),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.pop(context, rows[i])));
                })),
      ])));
}

class _CrmMallOrderDetailPage extends StatelessWidget {
  final CrmMallOrder order;
  const _CrmMallOrderDetailPage({required this.order});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('商城订单详情')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(order.orderNo,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Palette.deep)),
                    const Divider(height: 24),
                    _detailRow('商品', order.itemSummary),
                    _detailRow('下单时间', order.createdAt),
                    _detailRow(
                        '订单金额', CrmRevenueSummary.amountLabel(order.amountFen)),
                    _detailRow('订单状态', crmOrderStatusLabel(order.status)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '商城原始订单仅供查询。支付、退款和取消请在原订单系统操作。',
              style: TextStyle(color: Palette.muted, fontSize: 12),
            ),
          ],
        ),
      );

  Widget _detailRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 88,
              child: Text(label, style: const TextStyle(color: Palette.muted))),
          Expanded(
              child: Text(value.isEmpty ? '未提供' : value,
                  style: const TextStyle(color: Palette.deep))),
        ]),
      );
}

class _CrmCandidateConfirmPage extends StatelessWidget {
  final String title;
  final CrmCustomer customer;
  final CrmCandidate candidate;
  const _CrmCandidateConfirmPage({
    required this.title,
    required this.customer,
    required this.candidate,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('请核对关联信息',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Palette.deep)),
                      const SizedBox(height: 16),
                      const Text('客户档案',
                          style: TextStyle(color: Palette.muted, fontSize: 12)),
                      Text(customer.name,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('客户编号：${customer.id}',
                          style: const TextStyle(
                              color: Palette.muted, fontSize: 12)),
                      const Divider(height: 24),
                      const Text('待关联记录',
                          style: TextStyle(color: Palette.muted, fontSize: 12)),
                      Text(candidate.label,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (candidate.detail.isNotEmpty)
                        Text(candidate.detail,
                            style: const TextStyle(
                                color: Palette.muted, fontSize: 12)),
                    ]),
              ),
            ),
            const SizedBox(height: 12),
            const Text('确认后将建立客户与业务来源的关联，并写入客户操作记录。请确认该记录确实属于此客户。',
                style: TextStyle(color: Palette.muted, fontSize: 12)),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                  child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('返回'))),
              const SizedBox(width: 12),
              Expanded(
                  flex: 2,
                  child: FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('确认关联'))),
            ]),
          ),
        ),
      );
}
