import 'package:flutter/material.dart';
import '../crm/crm_models.dart';

/// Selection is retained across searches; the server supplies eligible staff.
class CrmOwnerAssignmentDraft {
  final List<int> ownerIds;
  final String handoverNote;
  const CrmOwnerAssignmentDraft({required this.ownerIds, this.handoverNote = ''});
}

class CrmOwnerPickerPage extends StatefulWidget {
  final CrmCustomer customer;
  final Future<List<CrmCandidate>> Function(String) load;
  const CrmOwnerPickerPage({super.key, required this.customer, required this.load});
  @override
  State<CrmOwnerPickerPage> createState() => _CrmOwnerPickerPageState();
}

class _CrmOwnerPickerPageState extends State<CrmOwnerPickerPage> {
  final _search = TextEditingController();
  final _handoverNote = TextEditingController();
  final _selected = <int, String>{};
  int? _primaryId;
  late Future<List<CrmCandidate>> _future;
  @override
  void initState() {
    super.initState();
    final ids = widget.customer.ownerIds;
    final names = widget.customer.ownerNames;
    for (var i = 0; i < ids.length; i++) {
      _selected[ids[i]] = i < names.length ? names[i] : '员工#${ids[i]}';
    }
    _primaryId = ids.isEmpty ? null : ids.first;
    _future = Future.sync(() => widget.load(''));
  }
  @override
  void dispose() { _search.dispose(); _handoverNote.dispose(); super.dispose(); }
  void _query() {
    setState(() {
      _future = Future.sync(() => widget.load(_search.text.trim()));
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('分配客户负责人')),
    body: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text('客户：${widget.customer.name}')),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: TextField(
        key: const Key('crm_owner_search'), controller: _search, onSubmitted: (_) => _query(), textInputAction: TextInputAction.search,
        decoration: InputDecoration(hintText: '搜索员工姓名或编号', suffixIcon: IconButton(
          tooltip: '搜索', onPressed: _query, icon: const Icon(Icons.search))))),
      Padding(padding: const EdgeInsets.all(12), child: Text('已选 ${_selected.length} 人。首位为主要负责人，其余为协作负责人；点击姓名标签可调整主要负责人。')),
      if (_selected.isNotEmpty) ConstrainedBox(constraints: const BoxConstraints(maxHeight: 120),
        child: SingleChildScrollView(padding: const EdgeInsets.symmetric(horizontal: 12), child: Wrap(spacing: 6, runSpacing: 4, children: [
          for (final entry in _selected.entries) InputChip(
            avatar: Icon(_primaryId == entry.key ? Icons.star : Icons.person_outline, size: 16),
            label: Text('${_primaryId == entry.key ? '主要 · ' : ''}${entry.value}'),
            onPressed: () => setState(() => _primaryId = entry.key),
            onDeleted: () => setState(() {
              _selected.remove(entry.key);
              if (_primaryId == entry.key) _primaryId = _selected.isEmpty ? null : _selected.keys.first;
            })),
        ]))),
      const Divider(),
      Expanded(child: FutureBuilder<List<CrmCandidate>>(future: _future, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('负责人候选加载失败'),
            TextButton(onPressed: _query, child: const Text('重试')),
          ]));
        }
        final rows = (snapshot.data ?? const <CrmCandidate>[]).where((row) => (int.tryParse(row.id) ?? 0) > 0).toList();
        if (rows.isEmpty) return const Center(child: Text('暂无匹配的授权员工'));
        return ListView.builder(itemCount: rows.length, itemBuilder: (_, index) {
          final row = rows[index];
          final id = int.parse(row.id);
          return CheckboxListTile(key: ValueKey('crm_owner_$id'), title: Text(row.label), subtitle: Text(row.detail),
            secondary: _selected.containsKey(id) ? IconButton(
              key: ValueKey('crm_primary_owner_$id'),
              tooltip: '设为主要负责人', icon: Icon(_primaryId == id ? Icons.star : Icons.star_border),
              onPressed: () => setState(() => _primaryId = id)) : null,
            value: _selected.containsKey(id), onChanged: (checked) => setState(() {
              if (checked == true) {
                _selected[id] = row.label;
                _primaryId ??= id;
              } else {
                _selected.remove(id);
                if (_primaryId == id) _primaryId = _selected.isEmpty ? null : _selected.keys.first;
              }
            }));
        });
      })),
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: TextField(
        key: const Key('crm_owner_handover_note'), controller: _handoverNote,
        maxLength: 200, maxLines: 2,
        decoration: const InputDecoration(labelText: '交接说明（选填）',
          hintText: '例如：客户当前需求、已承诺事项及下一步安排'))),
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: FilledButton(key: const Key('crm_save_owners'),
        onPressed: _selected.isEmpty ? null : () {
          final ids = _selected.keys.where((id) => id != _primaryId).toList();
          if (_primaryId != null) ids.insert(0, _primaryId!);
          Navigator.pop(context, CrmOwnerAssignmentDraft(
            ownerIds: ids, handoverNote: _handoverNote.text.trim()));
        },
        child: Text('确认分配（${_selected.length} 人）'))),
    ])),
  );
}
