import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';
import 'crm_customer_detail_page.dart';
import 'crm_customer_form_page.dart';
import 'crm_duplicate_review_page.dart';
import 'crm_follow_up_reminders_page.dart';

/// V2 CRM entry. Paged lists, explicit loading/error states, no client-side PII cache.
class CrmCustomersPage extends StatefulWidget {
  final AppState app;
  const CrmCustomersPage({super.key, required this.app});
  @override
  State<CrmCustomersPage> createState() => _CrmCustomersPageState();
}

class _CrmCustomersPageState extends State<CrmCustomersPage> {
  final _search = TextEditingController();
  Future<CrmRevenueSummary>? _revenueFuture;
  Future<List<CrmFollowUpReminder>>? _remindersFuture;
  Future<List<CrmCandidate>>? _ownerOptionsFuture;
  final List<CrmCustomer> _items = [];
  String _keyword = '', _category = '', _business = '';
  int? _ownerFilter;
  String _memberStatusFilter = '', _followUpFilter = '';
  int? get _followedWithinDays => int.tryParse(_followUpFilter);
  bool get _withoutFollowUp => _followUpFilter == 'NONE';
  bool _loading = false, _hasMore = true;
  int _page = 0, _total = 0, _epoch = 0;
  String? _error;
  static const _businesses = [
    '全部业务',
    '会员服务',
    '线上商城',
    '演出活动',
    '高端私宴',
    '企业参访',
    '线下沙龙'
  ];
  @override
  void initState() {
    super.initState();
    final access = CrmAccess.forUser(widget.app.user);
    if (access.customers && access.revenue) {
      _revenueFuture = widget.app.crmGateway.revenueSummary(widget.app.user!);
    }
    if (access.customers) {
      _remindersFuture =
          widget.app.crmGateway.followUpReminders(widget.app.user!);
      _ownerOptionsFuture =
          widget.app.crmGateway.ownerOptions(widget.app.user!);
      _fetch(reset: true);
    }
  }

  @override
  void dispose() {
    _epoch++;
    _search.dispose();
    super.dispose();
  }

  Future<void> _fetch({bool reset = false}) async {
    if (_loading && !reset) {
      return;
    }
    if (!reset && !_hasMore) {
      return;
    }
    final current = reset ? ++_epoch : _epoch;
    final next = reset ? 1 : _page + 1;
    setState(() {
      if (reset) {
        _items.clear();
        _page = 0;
        _total = 0;
        _hasMore = true;
      }
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.app.crmGateway.customers(widget.app.user!,
          search: _keyword,
          category: _category,
          business: _business,
          ownerId: _ownerFilter,
          memberStatus: _memberStatusFilter,
          followedWithinDays: _followedWithinDays,
          withoutFollowUp: _withoutFollowUp,
          page: next,
          size: 20);
      if (!mounted || current != _epoch) {
        return;
      }
      setState(() {
        _items.addAll(data.items);
        _total = data.total;
        _page = next;
        _hasMore = data.hasMore;
      });
    } catch (e) {
      if (mounted && current == _epoch) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted && current == _epoch) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _create() async {
    final values = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
          builder: (_) => CrmCustomerFormPage(
                editMembership:
                    CrmAccess.forUser(widget.app.user).editMembership,
                canManageContacts:
                    CrmAccess.forUser(widget.app.user).manageContacts,
                editSensitiveFields:
                    CrmAccess.forUser(widget.app.user).sensitiveCustomers,
              )),
    );
    if (values == null || !mounted) return;

    var duplicateReason = '';
    var nameOnlyDuplicateCheck = false;
    List<CrmDuplicateMatch> matches = <CrmDuplicateMatch>[];
    try {
      matches = await widget.app.crmGateway.findPotentialDuplicates(
          widget.app.user!,
          name: values['name'] ?? '',
          phone: values['primaryContactPhone'] ?? '',
          businessCreditCode: values['businessCreditCode'] ?? '');
    } catch (error) {
      // Older servers can still perform a name-only fallback through the existing customer search API.
      if (!error.toString().contains('二期接口尚未部署')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('客户查重暂不可用：$error')),
          );
        }
        return;
      }
      nameOnlyDuplicateCheck = true;
      try {
        final foundRows = <CrmCustomer>[];
        for (var page = 1;; page++) {
          final found = await widget.app.crmGateway.customers(widget.app.user!,
              search: values['name'] ?? '', page: page, size: 50);
          foundRows.addAll(found.items);
          if (!found.hasMore) break;
        }
        matches = foundRows
            .where((item) =>
                item.name.trim().toLowerCase() ==
                (values['name'] ?? '').trim().toLowerCase())
            .map((customer) => CrmDuplicateMatch(
                customer: customer,
                matchedFields: const ['客户名称相同；旧版服务仅支持名称核验']))
            .toList();
      } catch (fallbackError) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('无法完成客户查重：$fallbackError')),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    final needsManualCheck = nameOnlyDuplicateCheck &&
        ((values['primaryContactPhone'] ?? '').trim().isNotEmpty ||
            (values['businessCreditCode'] ?? '').trim().isNotEmpty);
    if (matches.isNotEmpty || needsManualCheck) {
      final reason = await Navigator.of(context).push<String>(MaterialPageRoute(
          builder: (_) => CrmDuplicateReviewPage(
                customerName: values['name'] ?? '',
                matches: matches,
                nameOnlyCheck: needsManualCheck,
              )));
      if (reason == null || !mounted) return;
      duplicateReason = reason;
    }

    CrmCustomer created;
    try {
      created = await widget.app.crmGateway.createCustomer(widget.app.user!,
          name: values['name']!,
          category: values['category']!,
          business: values['business']!,
          tier: values['tier']!,
          remark: values['remark']!,
          memberExpiresAt: values['memberExpiresAt']!,
          linkedMallMemberId: values['linkedMallMemberId']!,
          linkedTicketCardId: values['linkedTicketCardId']!,
          businessCreditCode: values['businessCreditCode'] ?? '',
          duplicateOverrideReason: duplicateReason,
          duplicateCheckPhone: values['primaryContactPhone'] ?? '');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存客户档案失败：$error')),
        );
      }
      return;
    }

    String? contactWarning;
    final contactName = (values['primaryContactName'] ?? '').trim();
    final contactPhone = (values['primaryContactPhone'] ?? '').trim();
    final contactEmail = (values['primaryContactEmail'] ?? '').trim();
    final contactPosition = (values['primaryContactPosition'] ?? '').trim();
    final hasContact = contactName.isNotEmpty ||
        contactPhone.isNotEmpty ||
        contactEmail.isNotEmpty ||
        contactPosition.isNotEmpty;
    if (hasContact) {
      if (contactName.length < 2) {
        contactWarning = '联系人未保存，请进入详情补录';
      } else {
        try {
          await widget.app.crmGateway.saveContact(widget.app.user!, created.id,
              name: contactName,
              position: contactPosition,
              phone: contactPhone,
              email: contactEmail,
              isPrimary: true);
        } catch (error) {
          contactWarning = '联系人保存失败，请进入详情补录（$error）';
        }
      }
    }
    if (!mounted) return;
    final followUpWarnings = <String>[
      if (contactWarning != null) contactWarning,
      if (nameOnlyDuplicateCheck &&
          ((values['primaryContactPhone'] ?? '').isNotEmpty ||
              (values['businessCreditCode'] ?? '').isNotEmpty))
        '当前后端仅完成名称查重，电话及统一社会信用代码查重需后端接口升级',
    ];
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('客户档案已保存'),
            Text('客户编号：${created.id}'),
            for (final warning in followUpWarnings) Text(warning),
          ],
        ),
      ),
    );
    await _fetch(reset: true);
  }

  Widget _filterChip(String title, String value) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
            label: Text(title),
            selected: _category == value,
            onSelected: (_) {
              _category = value;
              _fetch(reset: true);
            }),
      );
  Widget _header(CrmAccess access) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 2),
        Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
                color: Palette.lavender,
                borderRadius: BorderRadius.circular(15)),
            child: Row(children: [
              const Icon(Icons.security_outlined, color: Palette.deep),
              const SizedBox(width: 9),
              Expanded(
                  child: Text(
                      pandoraDemo
                          ? '演示数据，仅模拟业务；不会上传客户隐私'
                          : '真实服务模式：仅展示后端授权返回的数据',
                      style:
                          const TextStyle(fontSize: 12, color: Palette.deep))),
            ])),
        const SizedBox(height: 12),
        if (_revenueFuture != null)
          FutureBuilder<CrmRevenueSummary>(
              future: _revenueFuture,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                      padding: EdgeInsets.all(12),
                      child: LinearProgressIndicator());
                }
                if (snap.hasError) {
                  return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('营收汇总暂不可用：${snap.error}',
                          style: const TextStyle(
                              color: Palette.coral, fontSize: 12)));
                }
                final revenue = snap.data!;
                return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                        padding: const EdgeInsets.all(15),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('授权营收概览 · ${revenue.month}',
                                  style: const TextStyle(
                                      color: Palette.deep,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                              const SizedBox(height: 5),
                              Text(
                                  CrmRevenueSummary.amountLabel(
                                      revenue.totalAmountFen),
                                  style: const TextStyle(
                                      color: Palette.primary,
                                      fontSize: 23,
                                      fontWeight: FontWeight.w900)),
                              Text(
                                  '订单/业务 ${revenue.orderCount} 笔 · ${pandoraDemo ? '演示金额' : '服务端数据'}',
                                  style: const TextStyle(
                                      fontSize: 11, color: Palette.muted)),
                              const Divider(),
                              for (final e in revenue.byBusinessFen.entries)
                                Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 3),
                                    child: Row(children: [
                                      Expanded(child: Text(e.key)),
                                      Text(CrmRevenueSummary.amountLabel(
                                          e.value))
                                    ])),
                            ])));
              }),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (text) {
                    _keyword = text.trim();
                    _fetch(reset: true);
                  },
                  decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: '搜索名称、编号或会员等级',
                      suffixIcon: IconButton(
                          tooltip: '查询',
                          icon: const Icon(Icons.arrow_forward),
                          onPressed: () {
                            _keyword = _search.text.trim();
                            _fetch(reset: true);
                          })))),
          if (access.createCustomers) ...[
            const SizedBox(width: 8),
            IconButton.filled(
                key: const Key('crm_add_customer'),
                tooltip: '新增客户',
                onPressed: _create,
                icon: const Icon(Icons.person_add_alt_1_outlined)),
          ],
        ]),
        const SizedBox(height: 9),
        SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              _filterChip('全部', ''),
              _filterChip('个人客户', 'PERSON'),
              _filterChip('企业客户', 'COMPANY'),
            ])),
        Row(children: [
          const Text('业务类型',
              style: TextStyle(fontSize: 12, color: Palette.muted)),
          const SizedBox(width: 8),
          Expanded(
              child: DropdownButton<String>(
                  value: _business,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  items: _businesses
                      .map((v) => DropdownMenuItem(
                          value: v == '全部业务' ? '' : v,
                          child: Text(v, style: const TextStyle(fontSize: 12))))
                      .toList(),
                  onChanged: (v) {
                    _business = v ?? '';
                    _fetch(reset: true);
                  })),
        ]),
        const SizedBox(height: 4),
        FutureBuilder<List<CrmCandidate>>(
            future: _ownerOptionsFuture,
            builder: (context, snapshot) {
              final options = snapshot.data ?? const <CrmCandidate>[];
              final ids = options
                  .map((item) => int.tryParse(item.id))
                  .whereType<int>()
                  .toSet();
              final selected =
                  _ownerFilter != null && ids.contains(_ownerFilter)
                      ? _ownerFilter
                      : null;
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (snapshot.hasError)
                      const Text('负责人筛选列表暂不可用',
                          style: TextStyle(fontSize: 11, color: Palette.coral)),
                    Row(children: [
                      const Text('负责人',
                          style: TextStyle(fontSize: 12, color: Palette.muted)),
                      const SizedBox(width: 8),
                      Expanded(
                          child: DropdownButton<int?>(
                              value: selected,
                              isExpanded: true,
                              underline: const SizedBox.shrink(),
                              items: [
                                const DropdownMenuItem<int?>(
                                    value: null, child: Text('全部负责人')),
                                for (final item in options)
                                  if (int.tryParse(item.id) != null)
                                    DropdownMenuItem<int?>(
                                        value: int.parse(item.id),
                                        child: Text(item.label))
                              ],
                              onChanged: (value) {
                                _ownerFilter = value;
                                _fetch(reset: true);
                              })),
                    ]),
                  ]);
            }),
        Row(children: [
          Expanded(
              child: DropdownButton<String>(
                  value: _memberStatusFilter,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('全部会员/客户状态')),
                    DropdownMenuItem(value: 'ACTIVE', child: Text('有效会员')),
                    DropdownMenuItem(value: 'EXPIRED', child: Text('已过期')),
                    DropdownMenuItem(value: 'INACTIVE', child: Text('非会员/未激活')),
                    DropdownMenuItem(value: 'DISABLED', child: Text('已停用')),
                  ],
                  onChanged: (value) {
                    _memberStatusFilter = value ?? '';
                    _fetch(reset: true);
                  })),
          const SizedBox(width: 12),
          Expanded(
              child: DropdownButton<String>(
                  value: _followUpFilter,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('全部跟进时间')),
                    DropdownMenuItem(value: '7', child: Text('近 7 天跟进')),
                    DropdownMenuItem(value: '30', child: Text('近 30 天跟进')),
                    DropdownMenuItem(value: '90', child: Text('近 90 天跟进')),
                    DropdownMenuItem(value: 'NONE', child: Text('从未跟进')),
                  ],
                  onChanged: (value) {
                    _followUpFilter = value ?? '';
                    _fetch(reset: true);
                  })),
        ]),
        FutureBuilder<List<CrmFollowUpReminder>>(
            future: _remindersFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done &&
                  !snapshot.hasError) {
                return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator());
              }
              if (snapshot.hasError) {
                return Card(
                  margin: const EdgeInsets.only(top: 8),
                  child: ListTile(
                    leading: const Icon(Icons.notifications_off_outlined),
                    title: const Text('跟进提醒暂不可用'),
                    subtitle: const Text('请检查网络或联系后端部署提醒接口'),
                    trailing: IconButton(
                      tooltip: '重试',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => setState(() {
                        _remindersFuture = widget.app.crmGateway
                            .followUpReminders(widget.app.user!);
                      }),
                    ),
                  ),
                );
              }
              final reminders = snapshot.data ?? const <CrmFollowUpReminder>[];
              final overdue =
                  reminders.where((item) => item.bucket == 'OVERDUE').length;
              final today =
                  reminders.where((item) => item.bucket == 'TODAY').length;
              final upcoming =
                  reminders.where((item) => item.bucket == 'UPCOMING').length;
              return Card(
                  margin: const EdgeInsets.only(top: 8),
                  child: ListTile(
                    key: const Key('crm_followup_reminders'),
                    leading: const Icon(Icons.notifications_active_outlined,
                        color: Palette.primary),
                    title: const Text('客户跟进提醒',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text('逾期 $overdue · 今日 $today · 未来 $upcoming'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) =>
                                CrmFollowUpRemindersPage(app: widget.app))),
                  ));
            }),
        Text('符合筛选的客户 $_total 条 · 每次加载 20 条',
            style: const TextStyle(color: Palette.muted, fontSize: 11)),
        const SizedBox(height: 12),
      ]);
  Widget _row(CrmCustomer c) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
            contentPadding: const EdgeInsets.all(13),
            leading: CircleAvatar(
                backgroundColor: c.isCompany ? Palette.lavender : Palette.rose,
                child: Icon(
                    c.isCompany ? Icons.apartment : Icons.person_outline,
                    color: Palette.primary)),
            title: Text(c.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Palette.deep, fontWeight: FontWeight.w800)),
            subtitle:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 5),
              Text(
                  '${c.business} · ${c.memberTier} · ${c.isCompany ? '企业客户' : crmMemberStatusLabel(c.effectiveMemberStatus)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              Text('编号 ${c.id}  ·  负责人 ${c.ownersLabel}',
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(
                  '最近跟进：${c.lastFollowUpAt.isEmpty ? '暂无记录' : c.lastFollowUpAt}',
                  style: const TextStyle(color: Palette.muted, fontSize: 11)),
              if (c.annualCardLimit > 0)
                Text('年卡剩余 ${c.annualCardRemaining} / ${c.annualCardLimit} 次',
                    style:
                        const TextStyle(color: Palette.primary, fontSize: 12)),
            ]),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) =>
                      CrmCustomerDetailPage(app: widget.app, customer: c)));
              if (mounted) {
                _remindersFuture =
                    widget.app.crmGateway.followUpReminders(widget.app.user!);
                _fetch(reset: true);
              }
            }),
      );

  @override
  Widget build(BuildContext context) {
    final access = CrmAccess.forUser(widget.app.user);
    if (!access.customers) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(30), child: Text('当前账号没有客户档案访问权限')));
    }
    return RefreshIndicator(
        onRefresh: () => _fetch(reset: true),
        child: ListView.builder(
          key: const Key('crm_customer_list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
          itemCount: _items.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _header(access);
            }
            if (index <= _items.length) {
              return _row(_items[index - 1]);
            }
            if (_loading) {
              return const Padding(
                  padding: EdgeInsets.all(25),
                  child: Center(child: CircularProgressIndicator()));
            }
            if (_error != null) {
              return Column(children: [
                Text('客户列表暂不可用：$_error',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Palette.coral)),
                TextButton(
                    onPressed: () => _fetch(reset: _page == 0),
                    child: const Text('重试')),
              ]);
            }
            if (_items.isEmpty) {
              return const Center(
                  child: Padding(
                      padding: EdgeInsets.all(28), child: Text('暂无符合条件的客户')));
            }
            if (!_hasMore) {
              return const Center(
                  child: Padding(
                      padding: EdgeInsets.all(16), child: Text('已显示全部结果')));
            }
            return TextButton(
                onPressed: () => _fetch(), child: const Text('加载更多客户'));
          },
        ));
  }
}
