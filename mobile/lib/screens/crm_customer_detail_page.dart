import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';
import 'crm_customer_form_dialog.dart';
import 'crm_offline_orders_page.dart';

class CrmCustomerDetailPage extends StatefulWidget {
  final AppState app;
  final CrmCustomer customer;
  const CrmCustomerDetailPage({super.key, required this.app, required this.customer});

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
  const _CustomerDetailData({required this.benefits, required this.redemptions,
    required this.activities, required this.orders, required this.ticketPass});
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
      _safe(() => gateway.customerActivities(user, _customer.id)),
      access.mallOrders
        ? _safe(() => gateway.mallOrders(user, _customer.id))
        : Future.value(const _LoadResult<List<CrmMallOrder>>.success([])),
      _safe(() => gateway.ticketPass(user, _customer.id)),
    ]).then((values) => _CustomerDetailData(
      benefits: values[0] as _LoadResult<List<CrmBenefit>>,
      redemptions: values[1] as _LoadResult<List<CrmBenefitRedemption>>,
      activities: values[2] as _LoadResult<List<CrmActivity>>,
      orders: values[3] as _LoadResult<List<CrmMallOrder>>,
      ticketPass: values[4] as _LoadResult<CrmTicketPass?>,
    ));
  }

  Future<void> _refresh() async {
    setState(_reload);
    await _future;
  }

  Future<void> _editCustomer() async {
    if (_writing) { return; }
    final values = await Navigator.of(context).push<Map<String, String>>(MaterialPageRoute(
      builder: (_) => CrmCustomerFormDialog(initial: _customer, fullPage: true,
        editMembership: CrmAccess.forUser(widget.app.user).editMembership,
        editBasic: CrmAccess.forUser(widget.app.user).editCustomers),
    ));
    if (values == null || !mounted) {
      return;
    }
    setState(() => _writing = true);
    try {
      final updated = await widget.app.crmGateway.updateCustomer(
        widget.app.user!, _customer.id,
        name: values['name']!, category: values['category']!,
        business: values['business']!, tier: values['tier']!,
        memberExpiresAt: values['memberExpiresAt']!,
        linkedMallMemberId: values['linkedMallMemberId']!,
        linkedTicketCardId: values['linkedTicketCardId']!,
        remark: values['remark']!,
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
      if (mounted) { setState(() => _writing = false); }
    }
  }

  Future<void> _redeem(CrmBenefit benefit) async {
    if (benefit.remaining <= 0 || _writing) { return; }
    final form = GlobalKey<FormState>();
    String activity = '', note = '';
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('登记权益使用'),
      content: SingleChildScrollView(child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('客户：${_customer.name}\n权益：${benefit.title} · 本次扣减 1 次'),
        TextFormField(maxLength: 100, decoration: const InputDecoration(labelText: '对应活动或服务 *'),
          onChanged: (v) => activity = v, validator: (v) => (v ?? '').trim().isEmpty ? '请填写实际服务' : null),
        TextFormField(maxLength: 200, maxLines: 2, decoration: const InputDecoration(labelText: '履约备注'), onChanged: (v) => note = v),
        const Text('提交后形成核销流水，不能直接删除。', style: TextStyle(fontSize: 12)),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(onPressed: () { if (form.currentState?.validate() == true) { Navigator.pop(ctx, true); } }, child: const Text('确认核销'))],
    ));
    if (confirmed != true || !mounted || _writing) { return; }
    setState(() => _writing = true);
    try {
      await widget.app.crmGateway.consumeBenefit(widget.app.user!, benefit.id,
        activityTitle: activity.trim(), note: note.trim());
      if (!mounted) { return; }
      await _refresh();
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('权益核销成功，已记录履约流水'))); }
    } catch (error) {
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('核销失败：$error'))); }
    } finally { if (mounted) { setState(() => _writing = false); } }
  }

  Future<void> _addActivity({CrmActivity? initial, String initialKind = 'SERVICE'}) async {
    if (_writing) { return; }
    String title = initial?.title ?? '';
    String note = initial?.note ?? '';
    final form = GlobalKey<FormState>();
    String kind = initial?.kind ?? initialKind;
    String status = initial?.status ?? 'PLANNED';
    DateTime day = DateTime.tryParse(initial?.date ?? '') ?? DateTime.now();
    final selected = <int>{...(initial?.participantIds ?? const <int>[])};
    if (initial == null) { selected.add(widget.app.user!.id); }
    var staff = <UserProfile>[];
    setState(() => _writing = true);
    try {
      final user = widget.app.user!;
      final members = await widget.app.repo.companyMembers();
      staff = members.where((employee) => employee.isActive &&
        employee.id != user.id && employee.departmentId == _customer.departmentId &&
        (!const {'TEAM_LEADER','EMPLOYEE'}.contains(user.role) ||
          (user.teamId != null && employee.teamId == user.teamId))).toList();
    } catch (_) {
      // Keep existing participation and allow the current operator; never fetch HR contracts.
    }
    if (!mounted) { return; }
    setState(() => _writing = false);
    try {
      final data = await showDialog<Map<String, dynamic>>( 
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: Text(initial != null ? '编辑业务记录' : initialKind == 'FOLLOW_UP' ? '新增客户跟进' : '新增业务参与记录'),
            content: SizedBox(
              width: (MediaQuery.sizeOf(context).width - 64).clamp(220.0, 440.0),
              child: SingleChildScrollView(
                child: Form(
                  key: form,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextFormField(
                      initialValue: title, onChanged: (value) => title = value,
                      maxLength: 100,
                      decoration: const InputDecoration(labelText: '业务名称 *'),
                      validator: (value) => (value?.trim().length ?? 0) < 2 ? '请填写业务名称' : null,
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: kind,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: '业务类型'),
                      items: <String>{'PERFORMANCE', 'BANQUET', 'VISIT', 'SALON', 'SERVICE', 'FOLLOW_UP', if (initial != null) initial.kind}
                        .map((value) => DropdownMenuItem(
                          value: value, child: Text(crmActivityKindLabel(value)),
                        )).toList(),
                      onChanged: initial != null || initialKind == 'FOLLOW_UP' ? null : (value) => update(() => kind = value ?? kind),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: '服务进度'),
                      items: ['PLANNED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED'].where((v) => initial?.status != 'IN_PROGRESS' || v != 'PLANNED')
                        .map((value) => DropdownMenuItem(
                          value: value, child: Text(crmStatusLabel(value)),
                        )).toList(),
                      onChanged: (value) => update(() => status = value ?? status),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx, initialDate: day,
                          firstDate: DateTime(2020), lastDate: DateTime(2100),
                        );
                        if (picked != null && ctx.mounted) {
                          update(() => day = picked);
                        }
                      },
                      icon: const Icon(Icons.event_outlined),
                      label: Text(_dateLabel(day)),
                    ),
                    if (initial != null && initial.participantIds.any((id) => id != widget.app.user!.id && !staff.any((e) => e.id == id)))
                      const Text('历史参与人员仍保留；本次仅可调整授权范围内的人员。', style: TextStyle(fontSize: 12)),
                    if (staff.isNotEmpty) ...[
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('参与人员（可多选）', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      for (final employee in staff)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(employee.name,
                            style: const TextStyle(fontSize: 12)),
                          value: selected.contains(employee.id),
                          onChanged: (value) => update(() {
                            if (value == true) {
                              selected.add(employee.id);
                            } else {
                              selected.remove(employee.id);
                            }
                          }),
                        ),
                    ],
                    TextFormField(
                      initialValue: note, onChanged: (value) => note = value, maxLength: 200, maxLines: 2,
                      decoration: const InputDecoration(labelText: '服务备注（选填）'),
                    ),
                  ]),
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
              FilledButton(
                onPressed: () {
                  if (form.currentState?.validate() != true) {
                    return;
                  }
                  Navigator.pop(ctx, <String, dynamic>{
                    'title': title.trim(), 'kind': kind, 'status': status,
                    'date': _dateLabel(day), 'note': note.trim(),
                    'participants': selected.toList(),
                  });
                },
                child: const Text('保存记录'),
              ),
            ],
          ),
        ),
      );
      if (data == null || !mounted) {
        return;
      }
      if (_writing) { return; }
      setState(() => _writing = true);
      final gateway = widget.app.crmGateway;
      final user = widget.app.user!;
      if (initial == null) {
        await gateway.addActivity(user, customerId: _customer.id, kind: data['kind'] as String,
          title: data['title'] as String, date: data['date'] as String, status: data['status'] as String,
          participantIds: data['participants'] as List<int>, note: data['note'] as String);
      } else {
        await gateway.updateActivity(user, _customer.id, initial.id, title: data['title'] as String,
          date: data['date'] as String, status: data['status'] as String,
          participantIds: data['participants'] as List<int>, note: data['note'] as String);
      }
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('业务记录已保存')),
      );
      await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败：$error')),
        );
      }
    } finally {
      if (mounted && _writing) { setState(() => _writing = false); }
    }
  }

  String _dateLabel(DateTime day) =>
    '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  Widget _section(String title, Widget content, {String? subtitle, Key? key}) => Card(
    key: key,
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 16,
          fontWeight: FontWeight.w800, color: Palette.deep)),
        if (subtitle != null) ...[
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(fontSize: 11, color: Palette.muted)),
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
      const Text('来源：线上商城 · 支付及退款状态由原系统维护', style: TextStyle(fontSize: 12, color: Palette.muted)),
      if (access.linkSources && _customer.linkedMallMemberId.isEmpty)
        TextButton.icon(key: const Key('crm_link_mall'), onPressed: _writing ? null : () => _chooseSource('MALL'), icon: const Icon(Icons.link), label: const Text('关联商城会员')),
      if (!access.mallOrders) const Text('当前账号无订单明细权限', style: TextStyle(color: Palette.muted))
      else if (result.error != null) _loadError(result.error, '商城订单')
      else if (orders.isEmpty) const Text('暂无已关联的商城订单', style: TextStyle(color: Palette.muted)),
      for (final order in orders)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.shopping_bag_outlined, color: Palette.primary),
          title: Text(order.orderNo, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${order.itemSummary}\n${order.createdAt} · ${crmOrderStatusLabel(order.status)}'),
          isThreeLine: true,
          onTap: () => _showOrder(order),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(CrmRevenueSummary.amountLabel(order.amountFen), style: const TextStyle(fontWeight: FontWeight.w800, color: Palette.deep)),
            const Icon(Icons.chevron_right, size: 16),
          ]),
        ),
    ]);
  }

  Widget _buildTicketPass(_LoadResult<CrmTicketPass?> result) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    if (CrmAccess.forUser(widget.app.user).linkSources && _customer.linkedTicketCardId.isEmpty)
      TextButton.icon(key: const Key('crm_link_ticket'), onPressed: _writing ? null : () => _chooseSource('TICKET'), icon: const Icon(Icons.link), label: const Text('关联演出年卡')),
    _ticketContents(result),
    if (result.value != null) ...[
      const Text('年卡使用请在下方对应权益登记；续期需审核及票务系统确认。', style: TextStyle(fontSize: 12, color: Palette.muted)),
      if (CrmAccess.forUser(widget.app.user).requestRenewal) TextButton(onPressed: _writing ? null : () => _submitRequest('TICKET_RENEWAL', result.value!.id), child: const Text('申请续期')),
    ],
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
        Text('已使用 ${_customer.annualCardUsed} / ${_customer.annualCardLimit} 次'),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: _customer.annualCardLimit == 0 ? 0 :
          (_customer.annualCardUsed / _customer.annualCardLimit).clamp(0.0, 1.0).toDouble()),
        const SizedBox(height: 5),
        const Text('年卡关联详情尚未返回', style: TextStyle(fontSize: 11, color: Palette.muted)),
      ]);
    }
    final progress = pass.totalCount <= 0 ? 0.0 :
      (pass.usedCount / pass.totalCount).clamp(0.0, 1.0).toDouble();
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
      Text('剩余 ${pass.remaining} 次', style: const TextStyle(color: Palette.primary)),
      if (pass.usages.isNotEmpty) ...[
        const Divider(height: 20),
        const Text('历史核销场次', style: TextStyle(fontWeight: FontWeight.w700)),
        for (final usage in pass.usages)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.confirmation_number_outlined, size: 20),
            title: Text(usage.eventTitle),
            subtitle: Text('${usage.usedAt} · ${usage.venue} · ${crmPassStatusLabel(usage.status)}'),
          ),
      ],
    ]);
  }

  Widget _buildBenefits(_LoadResult<List<CrmBenefit>> result, CrmTicketPass? pass) {
    if (result.error != null) {
      return _loadError(result.error, '会员权益');
    }
    final benefits = result.value ?? const <CrmBenefit>[];
    final access = CrmAccess.forUser(widget.app.user);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (access.requestBenefitChanges) TextButton.icon(onPressed: _writing ? null : () => _submitRequest('BENEFIT_CONFIG', ''), icon: const Icon(Icons.add), label: const Text('申请配置或补发权益')),
      if (benefits.isEmpty) const Text('暂未配置会员权益', style: TextStyle(color: Palette.muted)),
      for (final benefit in benefits)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(benefit.title),
          subtitle: Text('已用 ${benefit.used}/${benefit.total} · ${crmStatusLabel(benefit.serviceStatus)}'),
          trailing: access.redeemBenefits && benefit.remaining > 0 &&
              (!benefit.title.contains('年卡') || (pass?.canRedeemAt(DateTime.now()) ?? false))
            ? TextButton(onPressed: _writing ? null : () => _redeem(benefit), child: const Text('登记使用'))
            : Text('剩余 ${benefit.remaining}', style: const TextStyle(color: Palette.muted)),
        ),
    ]);
  }

  Widget _buildRedemptions(_LoadResult<List<CrmBenefitRedemption>> result) {
    if (result.error != null) {
      return _loadError(result.error, '权益履约流水');
    }
    final items = result.value ?? const <CrmBenefitRedemption>[];
    if (items.isEmpty) {
      return const Text('暂无权益核销记录',
        style: TextStyle(color: Palette.muted));
    }
    return Column(children: [
      for (final item in items)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.verified_outlined, color: Palette.sage),
          title: Text(item.benefitTitle),
          subtitle: Text([ '${item.redeemedAt} · ${item.operatorName}', [item.activityTitle, if (item.note.isNotEmpty) item.note].join(' · ') ].join('\n')),
          isThreeLine: true,
          trailing: CrmAccess.forUser(widget.app.user).requestReversal ? IconButton(tooltip: '申请核销纠错', onPressed: _writing ? null : () => _submitRequest('REDEMPTION_REVERSAL', item.id), icon: const Icon(Icons.flag_outlined)) : null,
        ),
    ]);
  }

  String _participantLabel(CrmActivity activity) => activity.participantNames.isEmpty
      ? '${activity.participantIds.length} 人' : activity.participantNames.join('、');

  bool _canEditActivity(CrmActivity activity) {
    final user = widget.app.user!;
    return CrmAccess.forUser(user).writeActivities && activity.kind != 'MALL' &&
      const {'PLANNED','IN_PROGRESS'}.contains(activity.status) &&
      (const {'FOUNDER','DEPT_MANAGER','OPERATIONS_PARTNER'}.contains(user.role) ||
        user.permissions.contains('CRM_ACTIVITY_MANAGE') || activity.participantIds.contains(user.id));
  }

  Widget _buildActivities(_LoadResult<List<CrmActivity>> result) {
    if (result.error != null) {
      return _loadError(result.error, '业务参与记录');
    }
    final activities = (result.value ?? const <CrmActivity>[]).where((a) => a.kind != 'FOLLOW_UP').toList();
    return Column(children: [
      if (CrmAccess.forUser(widget.app.user).writeActivities)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const Key('crm_add_activity'),
            onPressed: _writing ? null : () => _addActivity(),
            icon: const Icon(Icons.add),
            label: const Text('新增业务记录'),
          ),
        ),
      if (activities.isEmpty)
        const Text('暂无跨业务服务或参与记录', style: TextStyle(color: Palette.muted)),
      for (final activity in activities)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.history, color: Palette.primary),
          title: Text(activity.title),
          subtitle: Text([
            '${crmActivityKindLabel(activity.kind)} · ${activity.date}',
            '${crmStatusLabel(activity.status)} · 负责人 ${activity.ownerName}',
            '参与人员：${_participantLabel(activity)}',
            if (activity.note.isNotEmpty) activity.note,
          ].join('\n')),
          isThreeLine: true,
          trailing: _canEditActivity(activity)
            ? IconButton(tooltip: '编辑业务记录', onPressed: _writing ? null : () => _addActivity(initial: activity), icon: const Icon(Icons.edit_outlined)) : null,
        ),
    ]);
  }

  Widget _buildFollowUps(_LoadResult<List<CrmActivity>> result) {
    if (result.error != null) { return _loadError(result.error, '客户跟进记录'); }
    final rows = (result.value ?? const <CrmActivity>[]).where((a) => a.kind == 'FOLLOW_UP').toList();
    final access = CrmAccess.forUser(widget.app.user);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (access.writeActivities) TextButton.icon(key: const Key('crm_add_followup'),
        onPressed: _writing ? null : () => _addActivity(initialKind: 'FOLLOW_UP'), icon: const Icon(Icons.add), label: const Text('新增跟进')),
      if (rows.isEmpty) const Text('暂无跟进记录', style: TextStyle(color: Palette.muted)),
      for (final a in rows) ListTile(contentPadding: EdgeInsets.zero, title: Text(a.title),
        subtitle: Text('${a.date} · ${crmStatusLabel(a.status)} · ${a.ownerName}\n${a.note}'),
        trailing: _canEditActivity(a)
          ? IconButton(tooltip: '编辑跟进记录', onPressed: _writing ? null : () => _addActivity(initial: a), icon: const Icon(Icons.edit_outlined)) : null),
    ]);
  }

  Future<void> _showOrder(CrmMallOrder order) async {
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(title: const Text('商城订单详情'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('订单编号：${order.orderNo}'), Text('商品：${order.itemSummary}'), Text('下单时间：${order.createdAt}'),
        Text('金额：${CrmRevenueSummary.amountLabel(order.amountFen)}'), Text('状态：${crmOrderStatusLabel(order.status)}'),
        const SizedBox(height: 12), const Text('商城原始订单仅供查询。支付、退款和取消请在原订单系统操作。'),
      ])), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭'))]));
  }

  Future<void> _chooseSource(String type) async {
    if (_writing) { return; }
    final gateway = widget.app.crmGateway;
    final user = widget.app.user!;
    final id = _customer.id;
    final label = type == 'OWNER' ? '分配负责人' : type == 'MALL' ? '关联商城会员' : '关联演出年卡';
    final candidate = await Navigator.of(context).push<CrmCandidate>(MaterialPageRoute(builder: (_) => _CrmCandidatePage(
      title: label, load: (search) => gateway.candidates(user, id, type, search: search))));
    if (candidate == null || !mounted || _writing) { return; }
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(label), content: Text('确认对「${_customer.name}」使用「${candidate.label}」？此操作将写入客户操作记录。'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认'))]));
    if (ok != true || !mounted || _writing) { return; }
    setState(() => _writing = true);
    try {
      final updated = type == 'OWNER' ? await gateway.assignOwner(user, id, int.parse(candidate.id))
        : await gateway.linkSource(user, id, type, candidate.id);
      if (!mounted) { return; }
      setState(() { _customer = updated; _reload(); });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label成功')));
    } catch (error) {
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label失败：$error'))); }
    } finally { if (mounted) { setState(() => _writing = false); } }
  }

  Future<void> _submitRequest(String type, String targetId) async {
    if (_writing) { return; }
    final form = GlobalKey<FormState>();
    String reason = '';
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(crmRequestLabel(type)), content: SingleChildScrollView(child: Form(key: form,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('提交后进入待审核队列，不会立即更改权益次数、年卡期限或历史记录。'),
          TextFormField(maxLength: 200, maxLines: 3, onChanged: (v) => reason = v,
            decoration: InputDecoration(labelText: type == 'BENEFIT_CONFIG' ? '权益名称、拟调整次数及原因 *' : '申请原因及处理要求 *'),
            validator: (v) => (v ?? '').trim().length < 4 ? '请填写至少 4 字说明' : null),
        ]))), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(onPressed: () { if (form.currentState?.validate() == true) { Navigator.pop(ctx, true); } }, child: const Text('提交申请'))]));
    if (confirmed != true || !mounted || _writing) { return; }
    setState(() => _writing = true);
    try {
      final result = await widget.app.crmGateway.submitServiceRequest(widget.app.user!, _customer.id, type, targetId, reason.trim());
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('申请已提交：${crmRequestStatusLabel(result.status)}'))); }
    } catch (error) {
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('提交失败：$error'))); }
    } finally { if (mounted) { setState(() => _writing = false); } }
  }
  bool _canReadRequests(CrmAccess access) => access.requestBenefitChanges ||
      access.requestReversal || access.requestRenewal || access.auditRead;

  Future<void> _showRequests() async {
    final user = widget.app.user;
    if (user == null || !_canReadRequests(CrmAccess.forUser(user))) {
      return;
    }
    final customer = _customer;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
      _CustomerRecordsPage<CrmServiceRequest>(
        title: '客户服务申请', customer: customer,
        description: '仅显示该客户获授权的权益补发、核销纠错及年卡续期申请。审核和处理结果以服务端为准。',
        emptyLabel: '暂无客户服务申请',
        load: () => widget.app.crmGateway.serviceRequests(user, customer.id),
        row: (context, entry) => Card(child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(crmRequestLabel(entry.type), style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('状态：${crmRequestStatusLabel(entry.status)}', style: TextStyle(
              color: entry.status == 'PENDING' ? Palette.coral : Palette.deep,
              fontWeight: FontWeight.w700)),
            Text('申请编号：${entry.id}'),
            if (entry.targetId.isNotEmpty) Text('关联业务编号：${entry.targetId}'),
            Text('申请人：${entry.operatorName.isEmpty ? '未提供' : entry.operatorName}'),
            Text('提交时间：${entry.createdAt.isEmpty ? '未提供' : entry.createdAt}'),
            Text('来源：${crmRecordSourceLabel(entry.source)}'),
            const SizedBox(height: 6),
            Text('申请说明：${entry.reason}'),
            if (entry.reviewerName.isNotEmpty) Text('审核人：${entry.reviewerName}'),
            if (entry.reviewedAt.isNotEmpty) Text('审核时间：${entry.reviewedAt}'),
            if (entry.reviewNote.isNotEmpty) Text('审核意见：${entry.reviewNote}'),
          ]),
        )),
      )));
  }

  Future<void> _showAudit() async {
    final user = widget.app.user;
    if (user == null || !CrmAccess.forUser(user).auditRead) {
      return;
    }
    final customer = _customer;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
      _CustomerRecordsPage<CrmAuditEntry>(
        title: '客户操作记录', customer: customer,
        description: '查看该客户的资料变更、负责人分配、业务关联、权益核销等操作。正式模式显示后端统一返回的记录。',
        emptyLabel: '暂无客户操作记录',
        load: () => widget.app.crmGateway.audit(user, customer.id),
        row: (context, entry) => Card(child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.action, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('操作人：${entry.operatorName.isEmpty ? '未提供' : entry.operatorName}'),
            Text('时间：${entry.createdAt.isEmpty ? '未提供' : entry.createdAt}'),
            Text('来源：${crmRecordSourceLabel(entry.source)}'),
            if (entry.summary.isNotEmpty) ...[
              const SizedBox(height: 6), Text(entry.summary),
            ],
          ]),
        )),
      )));
  }

  Widget _recordEntry({required Key key, required IconData icon,
      required String title, required String subtitle, required VoidCallback onTap}) =>
    ListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
      isThreeLine: true,
      leading: Icon(icon, color: Palette.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: Palette.deep)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: Palette.muted)),
      trailing: const Icon(Icons.chevron_right, color: Palette.muted),
      onTap: onTap,
    );

  Widget _recordsSection(CrmAccess access) => _section('业务与操作记录', Column(children: [
    if (_canReadRequests(access)) _recordEntry(
      key: const Key('crm_service_requests_entry'), icon: Icons.assignment_outlined,
      title: '客户服务申请', subtitle: '权益补发、核销纠错、年卡续期及审核状态',
      onTap: _showRequests),
    if (_canReadRequests(access) && access.auditRead) const Divider(height: 1),
    if (access.auditRead) _recordEntry(
      key: const Key('crm_customer_audit_entry'), icon: Icons.history,
      title: '客户操作记录', subtitle: '查看该客户的资料及业务变更', onTap: _showAudit),
  ]), key: const Key('crm_records_section'));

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
                Text(customer.name, style: const TextStyle(fontSize: 23,
                  fontWeight: FontWeight.w900, color: Palette.deep)),
                const SizedBox(height: 4),
                Text('${customer.id} · ${customer.isCompany ? '企业客户' : '个人客户'} · ${customer.business}',
                  style: const TextStyle(color: Palette.muted)),
                const SizedBox(height: 14),
                _section('客户基础信息', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (!customer.isCompany) ...[
                    Text('会员级别：${customer.memberTier}'),
                    Text('会员状态：${crmMemberStatusLabel(customer.effectiveMemberStatus)}'),
                    Text('会员到期：${customer.memberExpiresAt.isEmpty ? '未设置' : customer.memberExpiresAt}'),
                  ],
                  if (customer.memberJoinedAt.isNotEmpty) Text('入会时间：${customer.memberJoinedAt}'),
                  Text('服务负责人：${customer.ownerName}'),
                  if (access.assignOwners) TextButton.icon(key: const Key('crm_assign_owner'), onPressed: _writing ? null : () => _chooseSource('OWNER'), icon: const Icon(Icons.person_outline), label: const Text('分配负责人')), 
                  if (customer.linkedMallMemberId.isNotEmpty) Text('商城会员编号：${customer.linkedMallMemberId}'),
                  if (customer.linkedTicketCardId.isNotEmpty) Text('演出年卡编号：${customer.linkedTicketCardId}'),
                  Text('联系方式：${customer.maskedContact.isEmpty ? '未提供' : customer.maskedContact}'),
                  Text('备注：${customer.remark.isEmpty ? '暂无' : customer.remark}'),
                ])),
                if (snapshot.connectionState != ConnectionState.done)
                  const Center(child: Padding(padding: EdgeInsets.all(20),
                    child: CircularProgressIndicator())),
                if (data != null && snapshot.connectionState == ConnectionState.done) ...[
                  if (access.mallOrders || access.linkSources)
                    _section('商城订单', _buildMallOrders(data.orders),
                      key: const Key('crm_mall_orders_section'),
                      subtitle: '最近 20 笔订单 · 仅展示当前账号获授权的记录'),
                  if (access.offlineOrderRead) _section('线下订单登记', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('线下业务单据独立登记，待财务审核；不修改商城原订单。', style: TextStyle(fontSize: 12, color: Palette.muted)),
                    TextButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CrmOfflineOrdersPage(app: widget.app, customer: customer))), icon: const Icon(Icons.receipt_long_outlined), label: const Text('查看或登记线下订单')),
                  ])),
                  if ((!customer.isCompany && access.linkSources) || customer.linkedTicketCardId.isNotEmpty || customer.annualCardLimit > 0)
                    _section('演出年卡与使用记录', _buildTicketPass(data.ticketPass),
                      key: const Key('crm_ticket_pass_section')),
                  _section(
                    '会员权益与服务履约',
                    _buildBenefits(data.benefits, data.ticketPass.value),
                    key: const Key('crm_benefits_section'),
                  ),
                  _section(
                    '权益核销历史',
                    _buildRedemptions(data.redemptions),
                    key: const Key('crm_redemptions_section'),
                  ),
                  _section('客户跟进记录', _buildFollowUps(data.activities), key: const Key('crm_followups_section')),
                  _section('跨业务服务与参与记录', _buildActivities(data.activities)),
                  if (_canReadRequests(access) || access.auditRead) _recordsSection(access),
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
  const _CustomerRecordsPage({required this.title, required this.description,
    required this.emptyLabel, required this.customer, required this.load, required this.row});

  @override
  State<_CustomerRecordsPage<T>> createState() => _CustomerRecordsPageState<T>();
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
    setState(() { _future = next; });
    try { await next; } catch (_) {
      // FutureBuilder displays the error, including a retry action.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title), actions: [
      IconButton(key: const Key('crm_records_refresh'), tooltip: '刷新记录',
        onPressed: _refresh, icon: const Icon(Icons.refresh)),
    ]),
    body: SafeArea(child: FutureBuilder<List<T>>(future: _future,
      builder: (context, snapshot) {
        final entries = snapshot.data ?? <T>[];
        return RefreshIndicator(onRefresh: _refresh, child: ListView(
          key: const Key('crm_records_list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16), children: [
            Text(widget.customer.name, style: const TextStyle(fontSize: 20,
              color: Palette.deep, fontWeight: FontWeight.w800)),
            Text('客户编号：${widget.customer.id}', style: const TextStyle(color: Palette.muted)),
            const SizedBox(height: 8),
            Text(widget.description, style: const TextStyle(fontSize: 12, color: Palette.muted)),
            const SizedBox(height: 12),
            if (snapshot.connectionState != ConnectionState.done)
              const Center(child: CircularProgressIndicator())
            else if (snapshot.hasError) ...[
              const Text('记录暂不可用，请刷新后重试。', style: TextStyle(color: Palette.muted)),
              TextButton(onPressed: _refresh, child: const Text('重试')),
            ] else if (entries.isEmpty)
              Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(widget.emptyLabel)))
            else ...[
              const Text('最近 20 条授权记录', style: TextStyle(fontSize: 12, color: Palette.muted)),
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
  @override State<_CrmCandidatePage> createState() => _CrmCandidatePageState();
}
class _CrmCandidatePageState extends State<_CrmCandidatePage> {
  late Future<List<CrmCandidate>> _future;
  final _search = TextEditingController();
  @override void initState() { super.initState(); _future = widget.load(''); }
  @override void dispose() { _search.dispose(); super.dispose(); }
  void _query() { setState(() { _future = widget.load(_search.text.trim()); }); }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(child: Column(children: [
      Padding(padding: const EdgeInsets.all(16), child: TextField(controller: _search,
        onSubmitted: (_) => _query(), textInputAction: TextInputAction.search,
        decoration: InputDecoration(hintText: '搜索已核验的候选记录', suffixIcon: IconButton(tooltip: '搜索', onPressed: _query, icon: const Icon(Icons.search))))),
      Expanded(child: FutureBuilder<List<CrmCandidate>>(future: _future, builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) { return const Center(child: CircularProgressIndicator()); }
        if (snap.hasError) { return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('候选记录暂不可用：${snap.error}'), TextButton(onPressed: _query, child: const Text('重试'))])); }
        final rows = snap.data ?? const <CrmCandidate>[];
        if (rows.isEmpty) { return const Center(child: Text('没有匹配的授权候选记录')); }
        return ListView.builder(itemCount: rows.length, itemBuilder: (_, i) => ListTile(
          title: Text(rows[i].label), subtitle: Text(rows[i].detail), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.pop(context, rows[i])));
      })),
    ])));
}
