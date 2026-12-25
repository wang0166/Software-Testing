import 'package:flutter/material.dart';
import 'package:lpinyin/lpinyin.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';
import '../crm/crm_gateway.dart';
import '../core/models.dart' show mapOf, textOf;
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
  String _letter = '';
  static const _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ#';
  String _initial(CrmCustomer customer) {
    final name = customer.name.trim();
    if (name.isEmpty) return '#';
    final first = name.substring(0, 1).toUpperCase();
    if (RegExp(r'^[A-Z]$').hasMatch(first)) return first;
    final phonetic = PinyinHelper.getPinyin(name).toUpperCase();
    return phonetic.isNotEmpty && RegExp(r'^[A-Z]').hasMatch(phonetic)
        ? phonetic.substring(0, 1)
        : '#';
  }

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
      if (access.assignOwners) {
        _ownerOptionsFuture =
            widget.app.crmGateway.ownerOptions(widget.app.user!);
      }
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
        _letter = '';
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
    if (values == null || !mounted) {
      return;
    }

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
          if (!found.hasMore) {
            break;
          }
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
    if (!mounted) {
      return;
    }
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
      if (reason == null || !mounted) {
        return;
      }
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
    if (!mounted) {
      return;
    }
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

  Widget _filterMenu(String id, String title, String value,
      Map<String, String> choices, ValueChanged<String> change,
      {Map<String, String> short = const {}, bool failed = false}) {
    final selected = value.isNotEmpty;
    final caption = selected ? (short[value] ?? choices[value] ?? '已选') : title;
    final color = selected ? Palette.primary : Palette.deep;
    return Expanded(
        flex: id == 'owner' ? 12 : 10,
        child: PopupMenuButton<String>(
          key: ValueKey<String>('crm_filter_$id'),
          position: PopupMenuPosition.under,
          tooltip: '$title · ${choices[value] ?? caption}',
          initialValue: value,
          onSelected: (next) {
            if (next == value) {
              return;
            }
            change(next);
            _fetch(reset: true);
          },
          itemBuilder: (_) => [
            if (failed)
              const PopupMenuItem<String>(
                  enabled: false, child: Text('负责人列表加载失败')),
            for (final item in choices.entries)
              CheckedPopupMenuItem<String>(
                  value: item.key,
                  checked: item.key == value,
                  child: Text(item.value)),
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: selected ? Palette.rose : null,
                borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                  child: Text(caption,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: color))),
              Icon(failed ? Icons.error_outline : Icons.arrow_drop_down,
                  size: 16, color: failed ? Palette.coral : color),
            ]),
          ),
        ));
  }

  Widget _filterBar() => FutureBuilder<List<CrmCandidate>>(
        future: _ownerOptionsFuture,
        builder: (context, snapshot) {
          final owners = <String, String>{'': '全部负责人'};
          for (final item in snapshot.data ?? const <CrmCandidate>[]) {
            final id = int.tryParse(item.id);
            if (id != null) {
              owners[id.toString()] = item.label;
            }
          }
          return LayoutBuilder(builder: (context, constraints) {
            final scaled = MediaQuery.textScalerOf(context).scale(13);
            final minimum = (scaled * 16 + 100).ceilToDouble();
            final width =
                constraints.maxWidth < minimum ? minimum : constraints.maxWidth;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                  width: width,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: Palette.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Palette.divider)),
                    child: Row(key: const Key('crm_filters_row'), children: [
                      _filterMenu(
                          'category',
                          '类型',
                          _category,
                          const {
                            '': '全部客户',
                            'PERSON': '个人客户',
                            'COMPANY': '企业客户'
                          },
                          (v) => _category = v,
                          short: const {'PERSON': '个人', 'COMPANY': '企业'}),
                      _filterMenu(
                          'business',
                          '业务',
                          _business,
                          {
                            for (final v in _businesses)
                              (v == '全部业务' ? '' : v): v
                          },
                          (v) => _business = v,
                          short: const {
                            '会员服务': '会员',
                            '线上商城': '商城',
                            '演出活动': '演出',
                            '高端私宴': '私宴',
                            '企业参访': '参访',
                            '线下沙龙': '沙龙'
                          }),
                      _filterMenu(
                          'owner',
                          '负责人',
                          _ownerFilter?.toString() ?? '',
                          owners,
                          (v) => _ownerFilter = int.tryParse(v),
                          failed: snapshot.hasError),
                      _filterMenu(
                          'status',
                          '状态',
                          _memberStatusFilter,
                          const {
                            '': '全部会员/客户状态',
                            'ACTIVE': '有效会员',
                            'EXPIRED': '已过期',
                            'INACTIVE': '非会员/未激活',
                            'DISABLED': '已停用'
                          },
                          (v) => _memberStatusFilter = v,
                          short: const {
                            'ACTIVE': '有效',
                            'EXPIRED': '过期',
                            'INACTIVE': '非会员/未激活',
                            'DISABLED': '停用'
                          }),
                      _filterMenu(
                          'follow',
                          '跟进',
                          _followUpFilter,
                          const {
                            '': '全部跟进时间',
                            '7': '近 7 天跟进',
                            '30': '近 30 天跟进',
                            '90': '近 90 天跟进',
                            'NONE': '从未跟进'
                          },
                          (v) => _followUpFilter = v,
                          short: const {
                            '7': '7天',
                            '30': '30天',
                            '90': '90天',
                            'NONE': '未跟进'
                          }),
                    ]),
                  )),
            );
          });
        },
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
          if (access.editCustomers && widget.app.crmGateway is ApiCrmGateway)
            IconButton(
              tooltip: '客户资料审核',
              icon: const Icon(Icons.fact_check_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => _ChangeReviews(widget.app.crmGateway as ApiCrmGateway)));
                if (mounted) await _fetch(reset: true);
              },
            ),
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
        _filterBar(),
        const SizedBox(height: 8),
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
              final reminders = (snapshot.data ?? const <CrmFollowUpReminder>[])
                  .where((item) => item.isDueSoon)
                  .toList();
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
                    subtitle: Text('逾期 $overdue · 今日 $today · 未来3天 $upcoming'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) =>
                              CrmFollowUpRemindersPage(app: widget.app)));
                      if (!mounted || widget.app.user == null) return;
                      setState(() {
                        _remindersFuture = widget.app.crmGateway
                            .followUpReminders(widget.app.user!);
                      });
                    },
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
    final visible =
        _items.where((c) => _letter.isEmpty || _initial(c) == _letter).toList()
          ..sort((a, b) {
            final group = _alphabet
                .indexOf(_initial(a))
                .compareTo(_alphabet.indexOf(_initial(b)));
            return group != 0
                ? group
                : PinyinHelper.getPinyin(a.name)
                    .compareTo(PinyinHelper.getPinyin(b.name));
          });
    return Row(children: [
      Expanded(
          child: RefreshIndicator(
              onRefresh: () => _fetch(reset: true),
              child: ListView.builder(
                key: const Key('crm_customer_list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
                itemCount: visible.length + 2,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _header(access);
                  }
                  if (index <= visible.length) {
                    return _row(visible[index - 1]);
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
                  if (visible.isEmpty && !_hasMore) {
                    return const Center(
                        child: Padding(
                            padding: EdgeInsets.all(28),
                            child: Text('暂无符合条件的客户')));
                  }
                  if (!_hasMore) {
                    return const Center(
                        child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('已显示全部结果')));
                  }
                  return TextButton(
                      onPressed: () => _fetch(), child: const Text('加载更多客户'));
                },
              ))),
      SizedBox(
          width: 25,
          child: LayoutBuilder(builder: (context, constraints) {
            return SingleChildScrollView(
                child: Column(children: [
              for (final letter in ['全部', ..._alphabet.split('')])
                InkWell(
                    onTap: () async {
                      setState(() => _letter = letter == '全部' ? '' : letter);
                      if (_letter.isNotEmpty) {
                        final epoch = _epoch;
                        while (mounted &&
                            epoch == _epoch &&
                            _letter == letter &&
                            _hasMore &&
                            !_loading &&
                            _error == null) {
                          await _fetch();
                        }
                      }
                    },
                    child: SizedBox(
                        height: (constraints.maxHeight / 28)
                            .clamp(15.0, 24.0)
                            .toDouble(),
                        child: Center(
                            child: Text(letter,
                                style: TextStyle(
                                    fontSize: 10,
                                    color: (_letter == letter ||
                                            (_letter.isEmpty && letter == '全部'))
                                        ? Palette.primary
                                        : Palette.muted))))),
            ]));
          })),
    ]);
  }
}


class _ChangeReviews extends StatefulWidget {
  final ApiCrmGateway gateway;
  const _ChangeReviews(this.gateway);
  @override
  State<_ChangeReviews> createState() => _ChangeReviewsState();
}

class _ChangeReviewsState extends State<_ChangeReviews> {
  int page = 1;
  bool busy = false;
  late Future<List<Map<String, dynamic>>> pending = widget.gateway.pendingChanges(page);

  void load(int number) {
    setState(() {
      page = number;
      pending = widget.gateway.pendingChanges(page);
    });
  }

  Future<void> review(Map<String, dynamic> row) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final current = await widget.gateway.changeCustomer(textOf(row['customerId']));
      if (!mounted) return;
      final changes = mapOf(row['proposed']);
      final approve = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('审核${current.name}的资料'),
          scrollable: true,
          content: Text('原资料\n${current.name} · ${current.business}\n${current.remark}\n\n申请修改为\n${changes["name"]} · ${changes["business"]}\n${changes["remark"]}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('驳回')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('通过')),
          ],
        ),
      );
      if (approve == null || !mounted) return;
      await widget.gateway.decideChange(textOf(row['id']), approve);
      if (mounted) load(1);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('客户资料审核')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: pending,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: TextButton(onPressed: () => load(page), child: Text('${snapshot.error}，点击重试')));
        }
        final rows = snapshot.data!;
        return ListView(children: [
          if (rows.isEmpty) const ListTile(title: Text('暂无待审核申请')),
          for (final row in rows)
            ListTile(
              title: Text(textOf(mapOf(row['proposed'])['name'])),
              subtitle: Text('申请人编号 ${row["applicantId"]}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: busy ? null : () => review(row),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (page > 1) TextButton(onPressed: busy ? null : () => load(page - 1), child: const Text('上一页')),
            if (rows.length == 20) TextButton(onPressed: busy ? null : () => load(page + 1), child: const Text('下一页')),
          ]),
        ]);
      },
    ),
  );
}
