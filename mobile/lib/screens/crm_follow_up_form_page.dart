import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../crm/crm_follow_up_note.dart';
import '../crm/crm_models.dart';

/// Form result returned to the customer detail page. The existing FOLLOW_UP
/// endpoint remains unchanged; structured fields are encoded into note.
class CrmFollowUpDraft {
  final String title;
  final String date;
  final String status;
  final List<int> participantIds;
  final String note;

  const CrmFollowUpDraft({
    required this.title,
    required this.date,
    required this.status,
    required this.participantIds,
    required this.note,
  });
}

class CrmFollowUpFormPage extends StatefulWidget {
  final AppState app;
  final CrmCustomer customer;
  final CrmActivity? initial;

  const CrmFollowUpFormPage({
    super.key,
    required this.app,
    required this.customer,
    this.initial,
  });

  @override
  State<CrmFollowUpFormPage> createState() => _CrmFollowUpFormPageState();
}

class _CrmFollowUpFormPageState extends State<CrmFollowUpFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _content;
  late final TextEditingController _feedback;
  late final TextEditingController _nextPlan;
  late DateTime _followUpDate;
  late String _method;
  late String _status;
  String _nextDate = '';
  final Set<int> _selected = <int>{};
  final Map<int, String> _historicalNames = <int, String>{};
  List<UserProfile> _staff = <UserProfile>[];
  bool _loadingStaff = true;
  bool _staffFailed = false;

  static final DateTime _firstDate = DateTime(2020);
  static final DateTime _lastDate = DateTime(2100, 12, 31);

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final previous = CrmFollowUpNote.parse(initial?.note ?? '');
    _title = TextEditingController(text: initial?.title ?? '');
    _content = TextEditingController(text: previous.content);
    _feedback = TextEditingController(text: previous.feedback);
    _nextPlan = TextEditingController(text: previous.nextPlan);
    _method = CrmFollowUpNote.methods.contains(previous.method)
        ? previous.method
        : '其他';
    _status = const {'PLANNED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED'}
            .contains(initial?.status)
        ? initial!.status
        : 'IN_PROGRESS';
    _followUpDate = _parseDate(initial?.date ?? '') ?? _today;
    _nextDate = previous.nextDate;
    final user = widget.app.user!;
    _selected.addAll(initial?.participantIds ?? <int>[user.id]);
    if (_selected.isEmpty) _selected.add(user.id);
    final names = initial?.participantNames ?? const <String>[];
    final ids = initial?.participantIds ?? const <int>[];
    for (var i = 0; i < ids.length; i++) {
      if (i < names.length && names[i].trim().isNotEmpty) {
        _historicalNames[ids[i]] = names[i].trim();
      }
    }
    _loadStaff();
  }

  DateTime get _today {
    // Follow-up dates are business dates; keep them consistent with China
    // business timezone even when the handset is configured overseas.
    final now = chinaNow;
    return DateTime(now.year, now.month, now.day);
  }

  DateTime? _parseDate(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return null;
    final day = DateTime(parsed.year, parsed.month, parsed.day);
    if (day.isBefore(_firstDate) || day.isAfter(_lastDate)) return null;
    return day;
  }

  String _dateLabel(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  Future<void> _loadStaff() async {
    final user = widget.app.user!;
    try {
      final members = await widget.app.repo.companyMembers();
      final eligible = members
          .where((employee) =>
              employee.isActive &&
              employee.id != user.id &&
              employee.departmentId == widget.customer.departmentId &&
              (!const {'TEAM_LEADER', 'EMPLOYEE'}.contains(user.role) ||
                  (user.teamId != null && employee.teamId == user.teamId)))
          .toList();
      if (!mounted) return;
      setState(() {
        _staff = eligible;
        _loadingStaff = false;
        _staffFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingStaff = false;
        _staffFailed = true;
      });
    }
  }

  CrmFollowUpNote get _note => CrmFollowUpNote(
        method: _method,
        content: _content.text,
        feedback: _feedback.text,
        nextPlan: _nextPlan.text,
        nextDate: _nextDate,
      );

  Future<void> _pickFollowUpDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _followUpDate,
      firstDate: _firstDate,
      lastDate: _lastDate,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _followUpDate = DateTime(picked.year, picked.month, picked.day);
      final next = _parseDate(_nextDate);
      if (next != null && next.isBefore(_followUpDate)) _nextDate = '';
    });
  }

  Future<void> _pickNextDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _parseDate(_nextDate) ?? _followUpDate,
      firstDate: _followUpDate,
      lastDate: _lastDate,
    );
    if (picked == null || !mounted) return;
    setState(() => _nextDate = _dateLabel(picked));
  }

  void _save() {
    // This page only validates and returns a draft; the parent page performs
    // the network save after pop, so there is no local async saving state.
    if (_formKey.currentState?.validate() != true) return;
    final encoded = _note.encode();
    if (encoded.length > CrmFollowUpNote.maxLength) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('跟进详情超过 ${CrmFollowUpNote.maxLength} 字符，请精简内容')),
      );
      return;
    }
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请至少选择一位跟进参与人员')),
      );
      return;
    }
    final next = _parseDate(_nextDate);
    if (_nextDate.isNotEmpty && next == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('下次跟进日期格式不正确，请重新选择')),
      );
      return;
    }
    if (next != null && next.isBefore(_followUpDate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('下次跟进日期不能早于本次跟进日期')),
      );
      return;
    }
    Navigator.of(context).pop(CrmFollowUpDraft(
      title: _title.text.trim(),
      date: _dateLabel(_followUpDate),
      status: _status,
      participantIds: _selected.toList()..sort(),
      note: encoded,
    ));
  }

  Widget _fieldLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: const TextStyle(
                color: Palette.deep, fontWeight: FontWeight.w700)),
      );

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _feedback.dispose();
    _nextPlan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    final user = widget.app.user!;
    final selectedHistorical = _selected
        .where((id) =>
            id != user.id && !_staff.any((employee) => employee.id == id))
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(editing ? '编辑客户跟进' : '新增客户跟进')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text(widget.customer.name,
                  style: const TextStyle(
                      color: Palette.deep,
                      fontSize: 19,
                      fontWeight: FontWeight.w800)),
              Text('客户编号：${widget.customer.id}',
                  style: const TextStyle(color: Palette.muted, fontSize: 12)),
              const SizedBox(height: 18),
              _fieldLabel('跟进主题 *'),
              TextFormField(
                key: const Key('crm_followup_title'),
                controller: _title,
                maxLength: 100,
                decoration: const InputDecoration(hintText: '例如：企业年会需求沟通'),
                validator: (value) =>
                    (value?.trim().length ?? 0) < 2 ? '请填写至少 2 个字符的跟进主题' : null,
              ),
              const SizedBox(height: 14),
              _fieldLabel('跟进方式'),
              DropdownButtonFormField<String>(
                initialValue: _method,
                isExpanded: true,
                items: CrmFollowUpNote.methods
                    .map((value) =>
                        DropdownMenuItem(value: value, child: Text(value)))
                    .toList(),
                onChanged: (value) =>
                    setState(() => _method = value ?? _method),
              ),
              const SizedBox(height: 14),
              _fieldLabel('跟进状态'),
              DropdownButtonFormField<String>(
                initialValue: _status,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 'PLANNED', child: Text('待跟进')),
                  DropdownMenuItem(value: 'IN_PROGRESS', child: Text('跟进中')),
                  DropdownMenuItem(value: 'COMPLETED', child: Text('已完成')),
                  DropdownMenuItem(value: 'CANCELLED', child: Text('已取消')),
                ],
                onChanged: (value) =>
                    setState(() => _status = value ?? _status),
              ),
              const SizedBox(height: 14),
              _fieldLabel('跟进日期'),
              OutlinedButton.icon(
                key: const Key('crm_followup_date'),
                onPressed: _pickFollowUpDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(_dateLabel(_followUpDate)),
              ),
              const SizedBox(height: 14),
              _fieldLabel('沟通内容 *'),
              TextFormField(
                key: const Key('crm_followup_content'),
                controller: _content,
                minLines: 4,
                maxLines: 7,
                decoration: const InputDecoration(
                    hintText: '记录客户需求、沟通过程、预算范围、关键决策人及待确认事项'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? '请填写沟通内容' : null,
              ),
              const SizedBox(height: 14),
              _fieldLabel('客户反馈 / 意向（选填）'),
              TextFormField(
                key: const Key('crm_followup_feedback'),
                controller: _feedback,
                minLines: 2,
                maxLines: 4,
                decoration:
                    const InputDecoration(hintText: '记录客户意见、购买意向、预算或异议'),
              ),
              const SizedBox(height: 14),
              _fieldLabel('下次跟进计划（选填）'),
              const Text('选择日期后，临近3天、当天及逾期未完成的计划会进入客户跟进提醒。'),
              TextFormField(
                key: const Key('crm_followup_next_plan'),
                controller: _nextPlan,
                minLines: 2,
                maxLines: 4,
                decoration:
                    const InputDecoration(hintText: '明确下一步动作、负责人和需要准备的资料'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('crm_followup_next_date'),
                onPressed: _pickNextDate,
                icon: const Icon(Icons.event_available_outlined),
                label: Text(_nextDate.isEmpty ? '选择下次跟进日期' : '下次跟进：$_nextDate'),
              ),
              if (_nextDate.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _nextDate = ''),
                    icon: const Icon(Icons.close, size: 16),
                    label: const Text('清除日期'),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                '跟进详情 ${_note.encode().length}/${CrmFollowUpNote.maxLength} 字符（含字段标签）',
                style: TextStyle(
                    color: _note.encode().length > CrmFollowUpNote.maxLength
                        ? Palette.coral
                        : Palette.muted,
                    fontSize: 12),
              ),
              const SizedBox(height: 20),
              Row(children: [
                Expanded(
                  child: Text('跟进参与人员（可多选）',
                      style: const TextStyle(
                          color: Palette.deep,
                          fontSize: 16,
                          fontWeight: FontWeight.w800)),
                ),
                Text('已选 ${_selected.length} 人',
                    style: const TextStyle(color: Palette.muted, fontSize: 12)),
              ]),
              const SizedBox(height: 8),
              Card(
                margin: EdgeInsets.zero,
                child: Column(children: [
                  CheckboxListTile(
                    dense: true,
                    value: _selected.contains(user.id),
                    title: Text('${user.name}（本人）'),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _selected.add(user.id);
                      } else {
                        _selected.remove(user.id);
                      }
                    }),
                  ),
                  if (_loadingStaff)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_staffFailed)
                    ListTile(
                      title: const Text('员工列表暂不可用'),
                      subtitle: const Text('历史参与人员会保留，可稍后重试加载。'),
                      trailing: IconButton(
                        tooltip: '重新加载员工',
                        onPressed: _loadStaff,
                        icon: const Icon(Icons.refresh),
                      ),
                    )
                  else if (_staff.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('当前授权范围内暂无其他可选员工',
                          style: TextStyle(color: Palette.muted)),
                    )
                  else
                    for (final employee in _staff)
                      CheckboxListTile(
                        dense: true,
                        value: _selected.contains(employee.id),
                        title: Text(employee.name),
                        subtitle: Text(employee.departmentId == null
                            ? '员工'
                            : '部门 ${employee.departmentId}'),
                        onChanged: (checked) => setState(() {
                          if (checked == true) {
                            _selected.add(employee.id);
                          } else {
                            _selected.remove(employee.id);
                          }
                        }),
                      ),
                  for (final id in selectedHistorical)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.history, color: Palette.muted),
                      title: Text(_historicalNames[id] ?? '历史参与人 #$id'),
                      subtitle: const Text('历史参与人员，当前账号无管理范围；保存时保留'),
                      trailing: const Icon(Icons.lock_outline, size: 18),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              const Text(
                '提示：跟进记录会归属当前客户，并保留记录人、参与人员及历史状态。请勿填写银行卡、证件号码等不必要的敏感信息。',
                style: TextStyle(color: Palette.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                key: const Key('crm_followup_save'),
                onPressed: _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(editing ? '保存修改' : '保存跟进'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
