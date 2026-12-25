import 'package:material_ui/material_ui.dart';
import '../core/app_state.dart';
import '../core/models.dart';
import '../core/theme.dart';

/// 员工交接按原员工汇总：一名员工的全部未完成工作统一指定一名接手人。
/// 交接操作仍由后端逐条确认；若中途失败，已完成记录保留，剩余记录可继续办理。
class TaskHandoverInbox extends StatefulWidget {
  final AppState app;
  final int? formerUserId;

  /// null 显示待交接/已完成切换；true/false 固定显示一种状态。
  final bool? historyOnly;
  final VoidCallback? onChanged;
  const TaskHandoverInbox(
      {super.key,
      required this.app,
      this.formerUserId,
      this.historyOnly,
      this.onChanged});

  @override
  State<TaskHandoverInbox> createState() => _TaskHandoverInboxState();
}

class _TaskHandoverInboxState extends State<TaskHandoverInbox> {
  late Future<List<TaskHandover>> _future;
  bool _history = false;

  @override
  void initState() {
    super.initState();
    _history = widget.historyOnly ?? false;
    _load();
  }

  void _load() {
    _future = widget.app.repo.taskHandovers();
  }

  Future<void> _refresh() async {
    final refreshed = widget.app.repo.taskHandovers();
    if (!mounted) {
      return;
    }
    setState(() {
      _future = refreshed;
    });
    try {
      await refreshed;
    } catch (_) {
      // 错误由 FutureBuilder 显示，刷新按钮仍可重试。
    }
  }

  Future<void> _openGroup(List<TaskHandover> group) async {
    final pendingCount = group.where((h) => h.pending).length;
    if (pendingCount == 0) return;
    final completed = await Navigator.push<int>(
        context,
        MaterialPageRoute<int>(
            builder: (_) => TaskHandoverBatchDetailPage(
                app: widget.app, handovers: group)));
    if (completed == null || !mounted) return;
    await _refresh();
    widget.onChanged?.call();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (completed == pendingCount) {
      messenger
          .showSnackBar(SnackBar(content: Text('已将 $completed 项工作统一交给同一位接手人')));
    } else {
      messenger.showSnackBar(SnackBar(
          content: Text('已完成 $completed/$pendingCount 项；剩余工作仍待交接，可继续办理')));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<TaskHandover>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
                child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.cloud_off_outlined,
                          color: Palette.coral),
                      const SizedBox(height: 8),
                      const Text('交接服务暂不可用；不会在本地假装完成交接'),
                      Text('${snapshot.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 11, color: Palette.muted)),
                      TextButton(onPressed: _refresh, child: const Text('重试')),
                    ])));
          }

          final all = (snapshot.data ?? [])
              .where((h) =>
                  widget.formerUserId == null ||
                  h.originalUserId == widget.formerUserId)
              .toList();
          final grouped = <int, List<TaskHandover>>{};
          for (final handover in all) {
            grouped
                .putIfAbsent(handover.originalUserId, () => <TaskHandover>[])
                .add(handover);
          }
          final groups = grouped.values.toList();
          groups.sort((a, b) {
            final aPending = a.where((h) => h.pending).length;
            final bPending = b.where((h) => h.pending).length;
            if (aPending != bPending) return bPending.compareTo(aPending);
            return a.first.originalUserName.compareTo(b.first.originalUserName);
          });
          final pendingGroups =
              groups.where((g) => g.any((h) => h.pending)).toList();
          final completedGroups =
              groups.where((g) => g.every((h) => !h.pending)).toList();
          final showingHistory = widget.historyOnly ?? _history;
          final shown = showingHistory ? completedGroups : pendingGroups;
          final pendingCount = all.where((h) => h.pending).length;

          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    child: Row(children: [
                      if (widget.historyOnly == null) ...[
                        ChoiceChip(
                            label: Text('待安排 ${pendingGroups.length} 人'),
                            key: const Key('handover_pending_tab'),
                            selected: !_history,
                            onSelected: (_) =>
                                setState(() => _history = false)),
                        const SizedBox(width: 7),
                        ChoiceChip(
                            label: Text('已完成 ${completedGroups.length} 人'),
                            key: const Key('handover_completed_tab'),
                            selected: _history,
                            onSelected: (_) => setState(() => _history = true)),
                      ] else
                        Expanded(
                            child: Text(
                                '共 ${shown.length} 名员工 · $pendingCount 项待交接',
                                style: const TextStyle(
                                    color: Palette.muted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700))),
                      const Spacer(),
                      IconButton(
                          onPressed: _refresh,
                          tooltip: '刷新交接状态',
                          icon: const Icon(Icons.refresh, size: 19)),
                    ])),
                Expanded(
                    child: shown.isEmpty
                        ? Center(
                            child: Text(
                                showingHistory ? '暂无已完成的员工交接记录' : '暂无待安排交接的员工',
                                style: const TextStyle(color: Palette.muted)))
                        : ListView.separated(
                            key: const Key('task_handover_list'),
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 30),
                            itemCount: shown.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 9),
                            itemBuilder: (context, index) {
                              final group = shown[index];
                              final pending =
                                  group.where((h) => h.pending).toList();
                              final done =
                                  group.where((h) => !h.pending).toList();
                              final recipients = done
                                  .map((h) => h.newAssigneeName ?? '')
                                  .where((name) => name.isNotEmpty)
                                  .toSet();
                              final recipientLabel = recipients.isEmpty
                                  ? '尚未指定接手人'
                                  : recipients.length == 1
                                      ? '已交接给 ${recipients.first}'
                                      : '历史记录中存在多位接手人';
                              return Material(
                                  color: pending.isNotEmpty
                                      ? const Color(0xFFFFFAEE)
                                      : const Color(0xFFF1F4F3),
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    key: ValueKey(
                                        'handover_employee_${group.first.originalUserId}'),
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: pending.isNotEmpty && !showingHistory
                                        ? () => _openGroup(group)
                                        : null,
                                    child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(children: [
                                                Expanded(
                                                    child: Text(
                                                        group.first
                                                            .originalUserName,
                                                        style: const TextStyle(
                                                            fontSize: 15,
                                                            fontWeight:
                                                                FontWeight.w900,
                                                            color:
                                                                Palette.deep))),
                                                Text(
                                                    pending.isEmpty
                                                        ? '已全部交接'
                                                        : '待安排接手人',
                                                    style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: pending.isEmpty
                                                            ? const Color(
                                                                0xFF38836C)
                                                            : const Color(
                                                                0xFF9A6322))),
                                              ]),
                                              const SizedBox(height: 5),
                                              Text(
                                                  '账号已停用 · 待交接 ${pending.length} 项 · 已交接 ${done.length} 项',
                                                  style: const TextStyle(
                                                      color: Palette.muted,
                                                      fontSize: 12)),
                                              const SizedBox(height: 3),
                                              Text(recipientLabel,
                                                  style: const TextStyle(
                                                      color: Palette.muted,
                                                      fontSize: 11)),
                                              const Divider(height: 17),
                                              for (final h in group.take(3))
                                                Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            bottom: 5),
                                                    child: Row(children: [
                                                      Icon(
                                                          h.pending
                                                              ? Icons
                                                                  .radio_button_unchecked
                                                              : Icons
                                                                  .check_circle_outline,
                                                          size: 15,
                                                          color: h.pending
                                                              ? const Color(
                                                                  0xFFB17B2A)
                                                              : const Color(
                                                                  0xFF38836C)),
                                                      const SizedBox(width: 7),
                                                      Expanded(
                                                          child: Text(
                                                              h.taskName,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: const TextStyle(
                                                                  fontSize: 12,
                                                                  color: Palette
                                                                      .deep))),
                                                    ])),
                                              if (group.length > 3)
                                                Text(
                                                    '还有 ${group.length - 3} 项工作',
                                                    style: const TextStyle(
                                                        color: Palette.muted,
                                                        fontSize: 11)),
                                              if (pending.isNotEmpty)
                                                const Align(
                                                    alignment:
                                                        Alignment.centerRight,
                                                    child: Text('统一安排一名接手人 ›',
                                                        style: TextStyle(
                                                            color:
                                                                Palette.primary,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            fontSize: 12))),
                                            ])),
                                  ));
                            })),
              ]);
        },
      );
}

class TaskHandoverInboxPage extends StatelessWidget {
  final AppState app;
  final int? formerUserId;
  final bool? historyOnly;
  const TaskHandoverInboxPage(
      {super.key, required this.app, this.formerUserId, this.historyOnly});
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('员工交接')),
      body: TaskHandoverInbox(
          app: app, formerUserId: formerUserId, historyOnly: historyOnly));
}

class TaskHandoverBatchDetailPage extends StatefulWidget {
  final AppState app;
  final List<TaskHandover> handovers;
  const TaskHandoverBatchDetailPage(
      {super.key, required this.app, required this.handovers});
  @override
  State<TaskHandoverBatchDetailPage> createState() =>
      _TaskHandoverBatchDetailPageState();
}

class _TaskHandoverBatchDetailPageState
    extends State<TaskHandoverBatchDetailPage> {
  late final Future<List<UserProfile>> _candidates;
  final _note = TextEditingController();
  int? _recipient;
  bool _saving = false;
  int _completedThisRun = 0;

  List<TaskHandover> get _pending =>
      widget.handovers.where((h) => h.pending).toList();
  Set<int> get _previousRecipients => widget.handovers
      .where((h) => !h.pending)
      .map((h) => h.newAssigneeId)
      .whereType<int>()
      .toSet();
  bool get _recipientLocked => _previousRecipients.length == 1;
  bool get _hasMixedPreviousRecipients => _previousRecipients.length > 1;

  @override
  void initState() {
    super.initState();
    if (_recipientLocked) _recipient = _previousRecipients.first;
    _candidates = _pending.isEmpty
        ? Future<List<UserProfile>>.value(const <UserProfile>[])
        : widget.app.repo.handoverCandidates(_pending.first.id);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _confirm(List<UserProfile> candidates) async {
    final target =
        candidates.where((u) => u.id == _recipient && u.isActive).toList();
    if (target.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请选择在职接手人')));
      return;
    }
    if (_note.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请填写统一交接说明')));
      return;
    }
    final preview = _pending.take(3).map((h) => h.taskName).join('、');
    final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('确认统一交接？'),
                content:
                    Text('将 ${_pending.length} 项未完成工作全部交给${target.first.name}。'
                        '\n包含：$preview${_pending.length > 3 ? '等' : ''}。'
                        '\n原任务进度与历史日志保留；每项交接均由服务器确认。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('确认交接')),
                ]));
    if (approved != true || !mounted) return;

    setState(() {
      _saving = true;
      _completedThisRun = 0;
    });
    for (final handover in _pending) {
      try {
        await widget.app.repo.confirmTaskHandover(handover.id,
            newAssigneeId: target.first.id, note: _note.text.trim());
        if (!mounted) return;
        setState(() => _completedThisRun++);
      } catch (_) {
        if (mounted) Navigator.pop<int>(context, _completedThisRun);
        return;
      }
    }
    if (mounted) Navigator.pop<int>(context, _completedThisRun);
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.handovers.first;
    final pending = _pending;
    return Scaffold(
      appBar: AppBar(title: const Text('统一安排接手人')),
      body: FutureBuilder<List<UserProfile>>(
          future: _candidates,
          builder: (context, snap) => ListView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                  children: [
                    Text(first.originalUserName,
                        style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            color: Palette.deep)),
                    const SizedBox(height: 5),
                    Text('账号已停用 · 剩余 ${pending.length} 项未完成工作',
                        style: const TextStyle(
                            color: Palette.muted, fontSize: 12)),
                    const SizedBox(height: 14),
                    const Text('待交接工作',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Palette.deep,
                            fontSize: 15)),
                    const SizedBox(height: 8),
                    for (final h in pending)
                      Card(
                          margin: const EdgeInsets.only(bottom: 7),
                          child: ListTile(
                            dense: true,
                            title: Text(h.taskName,
                                style: const TextStyle(
                                    color: Palette.deep,
                                    fontWeight: FontWeight.w800)),
                            subtitle: Text(
                                '进度 ${h.progressPercent}% · ${h.deadline ?? '未设置截止日期'}'),
                            trailing: const Icon(Icons.assignment_outlined,
                                color: Palette.muted, size: 19),
                          )),
                    if (_hasMixedPreviousRecipients)
                      Padding(
                          padding: const EdgeInsets.only(top: 5, bottom: 10),
                          child: Text(
                              '提示：该员工存在历史上分配给不同接手人的记录；本次剩余工作会统一交给下方选定的一人。',
                              style: const TextStyle(
                                  color: Color(0xFF9A6322), fontSize: 12))),
                    if (_recipientLocked)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text('已有部分工作交给同一接手人，本次将继续交给该员工，确保交接对象一致。',
                              style: const TextStyle(
                                  color: Palette.muted, fontSize: 12))),
                    const SizedBox(height: 8),
                    const Text('统一接手人（在职员工）',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    if (snap.connectionState != ConnectionState.done)
                      const Center(
                          child: Padding(
                              padding: EdgeInsets.all(20),
                              child: CircularProgressIndicator()))
                    else if (snap.hasError)
                      Text('获取接手人失败：${snap.error}',
                          style: const TextStyle(color: Palette.coral))
                    else if ((snap.data ?? []).isEmpty)
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: Text('没有可接手的在职人员，请联系直属主管或系统管理员。'))
                    else
                      DropdownButtonFormField<int>(
                          key: const Key('handover_successor_select'),
                          initialValue:
                              (snap.data!.any((u) => u.id == _recipient))
                                  ? _recipient
                                  : null,
                          isExpanded: true,
                          hint: const Text('请选择唯一接手人'),
                          items: snap.data!
                              .map((u) => DropdownMenuItem<int>(
                                  value: u.id, child: Text(u.name)))
                              .toList(),
                          onChanged: _saving || _recipientLocked
                              ? null
                              : (id) => setState(() => _recipient = id)),
                    const SizedBox(height: 14),
                    TextField(
                        controller: _note,
                        maxLines: 4,
                        enabled: !_saving,
                        key: const Key('handover_note'),
                        decoration: const InputDecoration(
                            labelText: '统一交接说明（必填）',
                            hintText: '剩余工作、资料位置、风险、待跟进事项')),
                    const SizedBox(height: 12),
                    const Text(
                        '交接后的工作会直接进入接手人的「收到的任务」，不再单独出现在任务清单的交接筛选中。原员工任务和日志作为历史记录保留。',
                        style: TextStyle(color: Palette.muted, fontSize: 12)),
                    if (_saving)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                LinearProgressIndicator(
                                    value: pending.isEmpty
                                        ? 1
                                        : _completedThisRun / pending.length),
                                const SizedBox(height: 5),
                                Text(
                                    '正在交接 $_completedThisRun/${pending.length} 项',
                                    style: const TextStyle(
                                        color: Palette.muted, fontSize: 11)),
                              ])),
                    const SizedBox(height: 20),
                    FilledButton(
                        onPressed: _saving ||
                                snap.hasError ||
                                (snap.data ?? []).isEmpty
                            ? null
                            : () => _confirm(snap.data!),
                        child: Text(
                            _saving ? '交接中…' : '将 ${pending.length} 项工作统一交接')),
                  ])),
    );
  }
}
