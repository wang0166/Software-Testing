import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';
import '../crm/crm_follow_up_note.dart';

class CrmFollowUpListPage extends StatefulWidget {
  final AppState app;
  final CrmCustomer customer;
  final Future<void> Function(CrmActivity) onEdit;
  final bool Function(CrmActivity) canEdit;
  const CrmFollowUpListPage({super.key, required this.app,
    required this.customer, required this.onEdit, required this.canEdit});
  @override
  State<CrmFollowUpListPage> createState() => _CrmFollowUpListPageState();
}

class _CrmFollowUpListPageState extends State<CrmFollowUpListPage> {
  final _search = TextEditingController();
  final List<CrmActivity> _items = [];
  int _page = 0, _total = 0, _epoch = 0;
  bool _loading = false, _hasMore = true;
  String _keyword = '';
  String? _error;

  @override
  void initState() { super.initState(); _load(reset: true); }
  @override
  void dispose() { _epoch++; _search.dispose(); super.dispose(); }

  Future<void> _load({bool reset = false}) async {
    if (_loading && !reset) return;
    if (!reset && !_hasMore) return;
    final epoch = reset ? ++_epoch : _epoch;
    final next = reset ? 1 : _page + 1;
    setState(() {
      if (reset) { _items.clear(); _page = 0; _total = 0; _hasMore = true; }
      _loading = true; _error = null;
    });
    try {
      final result = await widget.app.crmGateway.searchCustomerFollowUps(
        widget.app.user!, widget.customer.id, search: _keyword, page: next, size: 20);
      if (!mounted || epoch != _epoch) return;
      setState(() { _items.addAll(result.items); _total = result.total;
        _page = next; _hasMore = result.hasMore; });
    } catch (error) {
      if (mounted && epoch == _epoch) setState(() => _error = error.toString());
    } finally {
      if (mounted && epoch == _epoch) setState(() => _loading = false);
    }
  }

  Future<void> _edit(CrmActivity item) async {
    await widget.onEdit(item);
    if (mounted) await _load(reset: true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('全部客户跟进记录')),
    body: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: TextField(
        controller: _search, textInputAction: TextInputAction.search,
        onSubmitted: (value) { _keyword = value.trim(); _load(reset: true); },
        decoration: InputDecoration(hintText: '搜索主题、内容、记录人或状态',
          prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(
            tooltip: '搜索', onPressed: () { _keyword = _search.text.trim(); _load(reset: true); },
            icon: const Icon(Icons.arrow_forward))),
      )),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(children: [Expanded(child: Text('共 $_total 条记录',
          style: const TextStyle(fontSize: 12, color: Palette.muted))),
          IconButton(tooltip: '刷新', onPressed: () => _load(reset: true), icon: const Icon(Icons.refresh))])),
      Expanded(child: RefreshIndicator(onRefresh: () => _load(reset: true),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          physics: const AlwaysScrollableScrollPhysics(), children: [
            Text(widget.customer.name, style: const TextStyle(fontWeight: FontWeight.w800,
              fontSize: 18, color: Palette.deep)),
            if (_items.isEmpty && !_loading && _error == null)
              const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('暂无符合条件的跟进记录'))),
            for (final item in _items) Card(margin: const EdgeInsets.only(top: 10),
              child: Padding(padding: const EdgeInsets.all(14), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text(item.title,
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Palette.deep))),
                    Text(_status(item.status), style: const TextStyle(color: Palette.primary))]),
                  const SizedBox(height: 6),
                  Text('跟进日期：${item.date} · 记录人：${item.ownerName.isEmpty ? '未提供' : item.ownerName}'),
                  ..._noteLines(item.note),
                  if (widget.canEdit(item)) Align(alignment: Alignment.centerRight, child: TextButton.icon(
                    onPressed: () => _edit(item), icon: const Icon(Icons.edit_outlined),
                    label: const Text('编辑记录'))),
                ]))),
            if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Column(children: [
              Text('跟进记录加载失败：$_error', style: const TextStyle(color: Palette.coral)),
              TextButton(onPressed: () => _load(reset: _page == 0), child: const Text('重试')),
            ])),
            if (_loading) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
            if (!_loading && _hasMore && _items.isNotEmpty)
              Center(child: TextButton(onPressed: _load, child: const Text('加载更多'))),
            if (!_loading && !_hasMore && _items.isNotEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(16), child: Text('已显示全部记录', style: TextStyle(color: Palette.muted)))),
          ]))),
    ]),
  );

  List<Widget> _noteLines(String raw) {
    if (raw.isEmpty) return const [];
    final note = CrmFollowUpNote.parse(raw);
    return [
      if (note.method.isNotEmpty) Text('跟进方式：${note.method}'),
      if (note.content.isNotEmpty) Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('沟通内容：${note.content}', maxLines: 4, overflow: TextOverflow.ellipsis)),
      if (note.feedback.isNotEmpty) Text('客户反馈：${note.feedback}', maxLines: 2, overflow: TextOverflow.ellipsis),
      if (note.nextPlan.isNotEmpty) Text('下次计划：${note.nextPlan}', maxLines: 2, overflow: TextOverflow.ellipsis),
      if (note.nextDate.isNotEmpty) Text('下次跟进：${note.nextDate}',
        style: const TextStyle(color: Palette.primary, fontSize: 12)),
    ];
  }

  String _status(String value) => const {
    'PLANNED': '待跟进', 'IN_PROGRESS': '跟进中', 'COMPLETED': '已完成', 'CANCELLED': '已取消',
  }[value] ?? value;
}
