import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';
import 'crm_customer_detail_page.dart';

class CrmFollowUpRemindersPage extends StatefulWidget {
  final AppState app;
  const CrmFollowUpRemindersPage({super.key, required this.app});
  @override
  State<CrmFollowUpRemindersPage> createState() =>
      _CrmFollowUpRemindersPageState();
}

class _CrmFollowUpRemindersPageState extends State<CrmFollowUpRemindersPage> {
  late Future<List<CrmFollowUpReminder>> _future;
  String? _openingActivity;

  @override
  void initState() {
    super.initState();
    _future = widget.app.crmGateway.followUpReminders(widget.app.user!);
  }

  Future<void> _refresh() async {
    final next = widget.app.crmGateway.followUpReminders(widget.app.user!);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {/* FutureBuilder renders the failure. */}
  }

  Future<void> _openCustomer(CrmFollowUpReminder reminder) async {
    if (_openingActivity != null) return;
    final user = widget.app.user;
    if (user == null) return;
    setState(() => _openingActivity = reminder.activityId);
    try {
      final customer = await widget.app.crmGateway
          .customerById(user, reminder.customerId);
      if (!mounted || widget.app.user?.id != user.id) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CrmCustomerDetailPage(app: widget.app, customer: customer),
      ));
      if (mounted && widget.app.user?.id == user.id) await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('无法打开客户档案：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _openingActivity = null);
    }
  }

  Widget _list(List<CrmFollowUpReminder> rows, String bucket) {
    final filtered = rows.where((item) => item.bucket == bucket).toList()
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    if (filtered.isEmpty) return const Center(child: Text('暂无该类跟进任务'));
    return ListView.builder(
        key: PageStorageKey('crm_reminders_$bucket'),
        padding: const EdgeInsets.all(16),
        itemCount: filtered.length,
        itemBuilder: (context, index) {
          final item = filtered[index];
          final overdue = item.bucket == 'OVERDUE';
          return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: CircleAvatar(
                    backgroundColor: overdue ? Palette.rose : Palette.lavender,
                    child: Icon(
                        overdue
                            ? Icons.warning_amber_rounded
                            : Icons.event_available,
                        color: Palette.primary)),
                title: Text(item.customerName,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: Palette.deep)),
                subtitle: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text([
                      item.title,
                      '计划日期：${item.dueDate}',
                      if (item.nextPlan.isNotEmpty) '下一步：${item.nextPlan}',
                      if (item.ownerName.isNotEmpty) '记录人：${item.ownerName}',
                    ].join('\n'))),
                isThreeLine: true,
                trailing: _openingActivity == item.activityId
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.chevron_right),
                onTap: () => _openCustomer(item),
              ));
        });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('客户跟进提醒'), actions: [
          IconButton(
              tooltip: '刷新',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh)),
        ]),
        body: FutureBuilder<List<CrmFollowUpReminder>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('跟进提醒暂不可用，未使用本地假数据。'),
                        TextButton(
                          onPressed: _refresh,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final rows = (snapshot.data ?? const <CrmFollowUpReminder>[])
                  .where((item) => item.isDueSoon)
                  .toList();
              final overdue =
                  rows.where((item) => item.bucket == 'OVERDUE').length;
              final today = rows.where((item) => item.bucket == 'TODAY').length;
              final upcoming =
                  rows.where((item) => item.bucket == 'UPCOMING').length;
              return DefaultTabController(
                  length: 3,
                  child: Column(children: [
                    Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        child: Row(children: [
                          _count('逾期', overdue, Palette.coral),
                          const SizedBox(width: 8),
                          _count('今日', today, Palette.primary),
                          const SizedBox(width: 8),
                          _count('未来 3 天', upcoming, Palette.deep),
                        ])),
                    const TabBar(tabs: [
                      Tab(text: '逾期'),
                      Tab(text: '今日'),
                      Tab(text: '即将到期')
                    ]),
                    Expanded(
                        child: TabBarView(children: [
                      _list(rows, 'OVERDUE'),
                      _list(rows, 'TODAY'),
                      _list(rows, 'UPCOMING'),
                    ])),
                  ]));
            }),
      );

  Widget _count(String label, int value, Color color) => Expanded(
          child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(12)),
        child: Column(children: [
          Text('$value',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w900, color: color)),
          Text(label,
              style: const TextStyle(fontSize: 11, color: Palette.muted))
        ]),
      ));
}
