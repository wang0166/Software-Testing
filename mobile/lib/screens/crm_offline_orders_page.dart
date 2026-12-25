import 'package:material_ui/material_ui.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';

/// Offline source documents are reviewed by finance. Never impersonate mall payments.
class CrmOfflineOrdersPage extends StatefulWidget {
  final AppState app;
  final CrmCustomer customer;
  const CrmOfflineOrdersPage(
      {super.key, required this.app, required this.customer});
  @override
  State<CrmOfflineOrdersPage> createState() => _CrmOfflineOrdersPageState();
}

class _CrmOfflineOrdersPageState extends State<CrmOfflineOrdersPage> {
  late Future<List<CrmOfflineOrder>> _future;
  bool _saving = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _future = widget.app.crmGateway
        .offlineOrders(widget.app.user!, widget.customer.id);
  }

  Future<void> _refresh() async {
    setState(_load);
    try {
      await _future;
    } catch (_) {/* FutureBuilder displays the error. */}
  }

  Future<void> _edit([CrmOfflineOrder? initial]) async {
    if (_saving) {
      return;
    }
    final form = GlobalKey<FormState>();
    String reference = initial?.referenceNo ?? '',
        summary = initial?.summary ?? '',
        note = initial?.note ?? '';
    String amount = initial == null
        ? ''
        : '${initial.amountFen ~/ 100}.${(initial.amountFen % 100).toString().padLeft(2, '0')}';
    DateTime day = DateTime.tryParse(initial?.date ?? '') ?? DateTime.now();
    String dateLabel(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    int? amountFen(String raw) {
      final text = raw.trim();
      if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(text)) {
        return null;
      }
      final parts = text.split('.');
      final fen = int.parse(parts.first) * 100 +
          (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
      return fen > 0 ? fen : null;
    }

    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                  title: Text(initial == null ? '登记线下订单' : '修改待审核单据'),
                  content: SingleChildScrollView(
                      child: Form(
                          key: form,
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('客户：${widget.customer.name}'),
                            TextFormField(
                                initialValue: reference,
                                onChanged: (v) => reference = v,
                                maxLength: 60,
                                decoration: const InputDecoration(
                                    labelText: '外部合同/单据编号 *'),
                                validator: (v) => (v ?? '').trim().isEmpty
                                    ? '请填写来源单据编号'
                                    : null),
                            TextFormField(
                                initialValue: summary,
                                onChanged: (v) => summary = v,
                                maxLength: 100,
                                decoration: const InputDecoration(
                                    labelText: '商品或服务项目 *'),
                                validator: (v) => (v ?? '').trim().length < 2
                                    ? '请填写项目'
                                    : null),
                            TextFormField(
                                initialValue: amount,
                                onChanged: (v) => amount = v,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: const InputDecoration(
                                    labelText: '单据金额（元） *'),
                                validator: (v) => amountFen(v ?? '') == null
                                    ? '请输入有效金额（最多两位小数）'
                                    : null),
                            OutlinedButton.icon(
                                onPressed: () async {
                                  final chosen = await showDatePicker(
                                      context: ctx,
                                      initialDate: day,
                                      firstDate: DateTime(2000),
                                      lastDate: DateTime(2100));
                                  if (chosen != null && ctx.mounted) {
                                    update(() => day = chosen);
                                  }
                                },
                                icon: const Icon(Icons.calendar_today_outlined),
                                label: Text('单据日期 ${dateLabel(day)}')),
                            TextFormField(
                                initialValue: note,
                                onChanged: (v) => note = v,
                                maxLength: 200,
                                maxLines: 2,
                                decoration: const InputDecoration(
                                    labelText: '补录原因及备注')),
                            const Text('仅登记待审核业务单据，不确认付款、不自动计入营收。',
                                style: TextStyle(
                                    fontSize: 12, color: Palette.muted)),
                          ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () {
                          if (form.currentState?.validate() == true) {
                            Navigator.pop(ctx, true);
                          }
                        },
                        child: const Text('保存待审核单据'))
                  ],
                )));
    if (confirmed != true || !mounted || _saving) {
      return;
    }
    setState(() => _saving = true);
    try {
      final item = await widget.app.crmGateway.saveOfflineOrder(
          widget.app.user!, widget.customer.id,
          orderId: initial?.id,
          referenceNo: reference.trim(),
          summary: summary.trim(),
          date: dateLabel(day),
          amountFen: amountFen(amount)!,
          note: note.trim());
      if (!mounted) {
        return;
      }
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('单据已保存：${crmRequestStatusLabel(item.status)}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = CrmAccess.forUser(widget.app.user);
    return Scaffold(
        appBar: AppBar(title: const Text('线下订单登记'), actions: [
          if (access.offlineOrderWrite)
            IconButton(
                tooltip: '登记线下订单',
                onPressed: _saving ? null : () => _edit(),
                icon: const Icon(Icons.add)),
        ]),
        body: SafeArea(
            child: FutureBuilder<List<CrmOfflineOrder>>(
                future: _future,
                builder: (ctx, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) {
                    return Center(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('线下订单暂不可用：${snap.error}'),
                      TextButton(onPressed: _refresh, child: const Text('重试'))
                    ]));
                  }
                  final items = snap.data ?? const <CrmOfflineOrder>[];
                  return RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          children: [
                            Text(widget.customer.name,
                                style: const TextStyle(
                                    fontSize: 19, fontWeight: FontWeight.w800)),
                            const Text('仅展示最近 20 笔授权单据；已审核单据不得直接改动。',
                                style: TextStyle(
                                    color: Palette.muted, fontSize: 12)),
                            if (items.isEmpty)
                              const Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Center(child: Text('暂无线下订单登记'))),
                            for (final o in items)
                              Card(
                                  child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(o.summary,
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.w800)),
                                            Text('单据编号：${o.referenceNo}'),
                                            Text('日期：${o.date}'),
                                            Text(
                                                '金额：${CrmRevenueSummary.amountLabel(o.amountFen)}'),
                                            Text(
                                                '状态：${crmRequestStatusLabel(o.status)} · 登记人 ${o.operatorName}'),
                                            if (o.note.isNotEmpty) Text(o.note),
                                            if (access.offlineOrderWrite &&
                                                o.status == 'PENDING' &&
                                                (o.operatorId ==
                                                        widget.app.user?.id ||
                                                    access.auditRead))
                                              TextButton(
                                                  onPressed: _saving
                                                      ? null
                                                      : () => _edit(o),
                                                  child: const Text('修改待审核单据')),
                                          ]))),
                          ]));
                })));
  }
}
