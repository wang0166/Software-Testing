import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';
import 'crm_customer_form_dialog.dart';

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
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => CrmCustomerFormDialog(initial: _customer),
    );
    if (values == null || !mounted) {
      return;
    }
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
    }
  }

  Future<void> _redeem(CrmBenefit benefit) async {
    if (benefit.remaining <= 0) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认核销权益？'),
        content: Text('将为「${_customer.name}」核销一次「${benefit.title}」，并记录核销人员和时间。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认核销')),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await widget.app.crmGateway.consumeBenefit(widget.app.user!, benefit.id,
        activityTitle: '会员权益核销');
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('权益核销成功，已记录履约流水')),
      );
      await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('核销失败：$error')),
        );
      }
    }
  }

  Future<void> _addActivity() async {
    final title = TextEditingController();
    final note = TextEditingController();
    final form = GlobalKey<FormState>();
    String kind = 'SERVICE';
    String status = 'PLANNED';
    DateTime day = DateTime.now();
    final selected = <int>{widget.app.user!.id};
    var staff = <EmployeeArchive>[];
    if (CrmAccess.forUser(widget.app.user).employees) {
      try {
        final page = await widget.app.crmGateway.employees(widget.app.user!, size: 50);
        staff = page.items.where((employee) => employee.active).toList();
      } catch (_) {
        // Participation selection is optional when the employee endpoint is unavailable.
      }
    }
    if (!mounted) {
      title.dispose();
      note.dispose();
      return;
    }
    try {
      final data = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: const Text('新增业务参与记录'),
            content: SizedBox(
              width: (MediaQuery.sizeOf(context).width - 64).clamp(220.0, 440.0),
              child: SingleChildScrollView(
                child: Form(
                  key: form,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextFormField(
                      controller: title,
                      maxLength: 100,
                      decoration: const InputDecoration(labelText: '业务名称 *'),
                      validator: (value) => (value?.trim().length ?? 0) < 2 ? '请填写业务名称' : null,
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: kind,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: '业务类型'),
                      items: ['MALL', 'PERFORMANCE', 'BANQUET', 'VISIT', 'SALON', 'SERVICE']
                        .map((value) => DropdownMenuItem(
                          value: value, child: Text(crmActivityKindLabel(value)),
                        )).toList(),
                      onChanged: (value) => update(() => kind = value ?? kind),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: '服务进度'),
                      items: ['PLANNED', 'IN_PROGRESS', 'COMPLETED']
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
                        if (picked != null) {
                          update(() => day = picked);
                        }
                      },
                      icon: const Icon(Icons.event_outlined),
                      label: Text(_dateLabel(day)),
                    ),
                    if (staff.isNotEmpty) ...[
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('参与人员（可多选）', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      for (final employee in staff)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${employee.name} · ${employee.department}',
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
                      controller: note, maxLength: 200, maxLines: 2,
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
                    'title': title.text.trim(), 'kind': kind, 'status': status,
                    'date': _dateLabel(day), 'note': note.text.trim(),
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
      await widget.app.crmGateway.addActivity(
        widget.app.user!, customerId: _customer.id,
        kind: data['kind'] as String, title: data['title'] as String,
        date: data['date'] as String, status: data['status'] as String,
        participantIds: data['participants'] as List<int>, note: data['note'] as String,
      );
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
      title.dispose();
      note.dispose();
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
    if (result.error != null) {
      return _loadError(result.error, '商城订单');
    }
    if (orders.isEmpty) {
      return const Text('暂无已关联的商城订单',
        style: TextStyle(color: Palette.muted));
    }
    return Column(children: [
      for (final order in orders)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.shopping_bag_outlined, color: Palette.primary),
          title: Text(order.orderNo, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${order.itemSummary}\n${order.createdAt} · ${crmOrderStatusLabel(order.status)}'),
          isThreeLine: true,
          trailing: Text(CrmRevenueSummary.amountLabel(order.amountFen),
            style: const TextStyle(fontWeight: FontWeight.w800, color: Palette.deep)),
        ),
    ]);
  }

  Widget _buildTicketPass(_LoadResult<CrmTicketPass?> result) {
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

  Widget _buildBenefits(_LoadResult<List<CrmBenefit>> result) {
    if (result.error != null) {
      return _loadError(result.error, '会员权益');
    }
    final benefits = result.value ?? const <CrmBenefit>[];
    if (benefits.isEmpty) {
      return const Text('暂未配置会员权益',
        style: TextStyle(color: Palette.muted));
    }
    final access = CrmAccess.forUser(widget.app.user);
    return Column(children: [
      for (final benefit in benefits)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(benefit.title),
          subtitle: Text('已用 ${benefit.used}/${benefit.total} · ${crmStatusLabel(benefit.serviceStatus)}'),
          trailing: access.editCustomers && benefit.remaining > 0
            ? TextButton(onPressed: () => _redeem(benefit), child: const Text('登记使用'))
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
          subtitle: Text('${item.redeemedAt} · ${item.operatorName}\n${item.activityTitle}${item.note.isEmpty ? '' : ' · ${item.note}'}'),
          isThreeLine: true,
        ),
    ]);
  }

  Widget _buildActivities(_LoadResult<List<CrmActivity>> result) {
    if (result.error != null) {
      return _loadError(result.error, '业务参与记录');
    }
    final activities = result.value ?? const <CrmActivity>[];
    return Column(children: [
      if (CrmAccess.forUser(widget.app.user).editCustomers)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const Key('crm_add_activity'),
            onPressed: _addActivity,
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
          subtitle: Text(
            '${crmActivityKindLabel(activity.kind)} · ${activity.date}\n'
            '${crmStatusLabel(activity.status)} · 负责人 ${activity.ownerName}\n'
            '参与人员：${activity.participantNames.isEmpty ? '${activity.participantIds.length} 人' : activity.participantNames.join('、')}'
            '${activity.note.isEmpty ? '' : '\n${activity.note}'}',
          ),
          isThreeLine: true,
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final access = CrmAccess.forUser(widget.app.user);
    final customer = _customer;
    return Scaffold(
      appBar: AppBar(
        title: const SizedBox.shrink(),
        actions: [
          if (access.editCustomers)
            IconButton(
              key: const Key('crm_edit_customer'),
              tooltip: '编辑客户档案',
              onPressed: _editCustomer,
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
                  Text('会员级别：${customer.memberTier}'),
                  Text('会员状态：${crmMemberStatusLabel(customer.effectiveMemberStatus)}'),
                  Text('会员到期：${customer.memberExpiresAt.isEmpty ? '未设置' : customer.memberExpiresAt}'),
                  if (customer.memberJoinedAt.isNotEmpty) Text('入会时间：${customer.memberJoinedAt}'),
                  Text('服务负责人：${customer.ownerName}'),
                  if (customer.linkedMallMemberId.isNotEmpty) Text('商城会员编号：${customer.linkedMallMemberId}'),
                  if (customer.linkedTicketCardId.isNotEmpty) Text('演出年卡编号：${customer.linkedTicketCardId}'),
                  Text('联系方式：${customer.maskedContact.isEmpty ? '未提供' : customer.maskedContact}'),
                  Text('备注：${customer.remark.isEmpty ? '暂无' : customer.remark}'),
                ])),
                if (snapshot.connectionState != ConnectionState.done)
                  const Center(child: Padding(padding: EdgeInsets.all(20),
                    child: CircularProgressIndicator())),
                if (data != null) ...[
                  if (access.mallOrders)
                    _section('商城订单', _buildMallOrders(data.orders),
                      key: const Key('crm_mall_orders_section'),
                      subtitle: '最近 20 笔订单 · 仅展示当前账号获授权的记录'),
                  if (customer.linkedTicketCardId.isNotEmpty || customer.annualCardLimit > 0)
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
                  _section('跨业务服务与参与记录', _buildActivities(data.activities)),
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
