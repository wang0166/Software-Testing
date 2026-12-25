import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../services/contract_documents.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../crm/crm_models.dart';

String _contractStatusLabel(String status) =>
    const {
      'MISSING': '待上传',
      'PENDING': '待审核',
      'ARCHIVED': '已归档',
      'SUPPLEMENT_REQUIRED': '需补充材料',
    }[status] ??
    '状态待同步';

class EmployeeArchivePage extends StatefulWidget {
  final AppState app;
  const EmployeeArchivePage({super.key, required this.app});
  @override
  State<EmployeeArchivePage> createState() => _EmployeeArchivePageState();
}

class _EmployeeArchivePageState extends State<EmployeeArchivePage> {
  final _search = TextEditingController();
  final List<EmployeeArchive> _items = [];
  String _keyword = '';
  bool _onlyExpiring = false, _loading = false, _hasMore = true;
  String? _error;
  int _page = 0, _total = 0, _epoch = 0, _expiringCount = 0;
  @override
  void initState() {
    super.initState();
    _fetch(reset: true);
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
      final user = widget.app.user!;
      final page = await widget.app.crmGateway.employees(user,
          search: _keyword, expiringOnly: _onlyExpiring, page: next, size: 20);
      var expiringCount = _expiringCount;
      if (reset && CrmAccess.forUser(user).contractAlerts) {
        try {
          final alertPage = await widget.app.crmGateway
              .employees(user, expiringOnly: true, page: 1, size: 1);
          expiringCount = alertPage.total;
        } catch (_) {
          // The list remains usable even if the reminder summary is unavailable.
        }
      }
      if (!mounted || current != _epoch) {
        return;
      }
      setState(() {
        _items.addAll(page.items);
        _page = next;
        _total = page.total;
        _hasMore = page.hasMore;
        _expiringCount = expiringCount;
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
    final saved = await showDialog<bool>(
        context: context,
        builder: (_) => _CreateEmployeeDialog(app: widget.app));
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('员工档案已保存，合同材料仍待归档')));
      await _fetch(reset: true);
    }
  }

  Widget _header(CrmAccess access) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 2),
        Row(children: [
          Expanded(
              child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (v) {
                    _keyword = v.trim();
                    _fetch(reset: true);
                  },
                  decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: '搜索员工、部门或职责',
                      suffixIcon: IconButton(
                          tooltip: '查询',
                          icon: const Icon(Icons.arrow_forward),
                          onPressed: () {
                            _keyword = _search.text.trim();
                            _fetch(reset: true);
                          })))),
          if (access.editEmployees) ...[
            const SizedBox(width: 8),
            IconButton.filled(
                key: const Key('hr_add_employee'),
                tooltip: '新增员工档案',
                onPressed: _create,
                icon: const Icon(Icons.person_add_outlined)),
          ],
        ]),
        if (access.contractAlerts) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                key: const Key('hr_contract_expiring_filter'),
                avatar: const Icon(Icons.notifications_none_rounded, size: 18),
                label: Text(_expiringCount > 0
                    ? '仅看 30 天内到期合同（$_expiringCount）'
                    : '仅看 30 天内到期合同'),
                selected: _onlyExpiring,
                onSelected: (v) {
                  setState(() => _onlyExpiring = v);
                  _fetch(reset: true);
                },
              ),
            ),
          ),
        ],
        Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Text('符合筛选的员工 $_total 人 · 每次加载 20 人',
                style: const TextStyle(fontSize: 11, color: Palette.muted))),
      ]);

  Widget _row(EmployeeArchive e, CrmAccess access) {
    final days = e.daysToContractEnd(DateTime.now());
    final contractText = days == null
        ? '未录入到期日'
        : days < 0
            ? '合同已到期'
            : days <= 30
                ? '合同 $days 天后到期'
                : '合同有效';
    return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          contentPadding: const EdgeInsets.all(13),
          leading: CircleAvatar(
              backgroundColor: e.active ? Palette.sage : Palette.lavender,
              child: const Icon(Icons.badge_outlined, color: Palette.deep)),
          title: Row(children: [
            Flexible(
                child: Text(e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: Palette.deep))),
            if (!e.active)
              const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Text('已停用',
                      style: TextStyle(color: Palette.muted, fontSize: 11))),
          ]),
          subtitle:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e.department} · ${e.duty}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
            if (access.contractAlerts)
              Text(contractText,
                  style: TextStyle(
                      color: days != null && days <= 30
                          ? Palette.coral
                          : Palette.muted,
                      fontSize: 12)),
          ]),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => _EmployeeActivityDetail(
                      app: widget.app, employee: e, access: access))),
        ));
  }

  @override
  Widget build(BuildContext context) {
    final access = CrmAccess.forUser(widget.app.user);
    if (!access.employees) {
      return const Center(child: Text('当前账号没有人员档案访问权限'));
    }
    return RefreshIndicator(
        onRefresh: () => _fetch(reset: true),
        child: ListView.builder(
            key: const Key('hr_employee_list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
            itemCount: _items.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) {
                return _header(access);
              }
              if (index <= _items.length) {
                return _row(_items[index - 1], access);
              }
              if (_loading) {
                return const Center(
                    child: Padding(
                        padding: EdgeInsets.all(25),
                        child: CircularProgressIndicator()));
              }
              if (_error != null) {
                return Column(children: [
                  Text('人员数据不可用：$_error',
                      style: const TextStyle(color: Palette.coral)),
                  TextButton(
                      onPressed: () => _fetch(reset: _page == 0),
                      child: const Text('重试')),
                ]);
              }
              if (_items.isEmpty) {
                return const Center(
                    child: Padding(
                        padding: EdgeInsets.all(28),
                        child: Text('暂无符合条件的员工档案')));
              }
              if (!_hasMore) {
                return const Center(
                    child: Padding(
                        padding: EdgeInsets.all(15), child: Text('已显示全部结果')));
              }
              return TextButton(
                  onPressed: () => _fetch(), child: const Text('加载更多员工'));
            }));
  }
}

class _CreateEmployeeDialog extends StatefulWidget {
  final AppState app;
  const _CreateEmployeeDialog({required this.app});
  @override
  State<_CreateEmployeeDialog> createState() => _CreateEmployeeDialogState();
}

class _CreateEmployeeDialogState extends State<_CreateEmployeeDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _dept = TextEditingController();
  final _duty = TextEditingController();
  DateTime? _end;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _dept.dispose();
    _duty.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _form.currentState?.validate() != true) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final date = _end == null
        ? ''
        : '${_end!.year}-${_end!.month.toString().padLeft(2, '0')}-${_end!.day.toString().padLeft(2, '0')}';
    try {
      await widget.app.crmGateway.createEmployee(widget.app.user!,
          name: _name.text.trim(),
          department: _dept.text.trim(),
          duty: _duty.text.trim(),
          contractEnd: date);
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = '保存失败：$error');
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('新增员工档案'),
        content: SizedBox(
            width: (MediaQuery.sizeOf(context).width - 128)
                .clamp(180.0, 380.0)
                .toDouble(),
            child: SingleChildScrollView(
                child: Form(
                    key: _form,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      TextFormField(
                          key: const Key('hr_employee_name'),
                          controller: _name,
                          maxLength: 40,
                          decoration:
                              const InputDecoration(labelText: '员工姓名 *'),
                          validator: (value) => (value?.trim().length ?? 0) < 2
                              ? '请填写员工姓名'
                              : null),
                      TextFormField(
                          controller: _dept,
                          maxLength: 40,
                          decoration:
                              const InputDecoration(labelText: '所属部门 *'),
                          validator: (value) =>
                              (value?.trim().isEmpty ?? true) ? '请填写部门' : null),
                      TextFormField(
                          controller: _duty,
                          maxLength: 120,
                          maxLines: 2,
                          decoration:
                              const InputDecoration(labelText: '岗位职责 *'),
                          validator: (value) =>
                              (value?.trim().isEmpty ?? true) ? '请填写职责' : null),
                      OutlinedButton.icon(
                          onPressed: _saving
                              ? null
                              : () async {
                                  final picked = await showDatePicker(
                                      context: context,
                                      initialDate: _end ?? DateTime.now(),
                                      firstDate: DateTime(2020),
                                      lastDate: DateTime(2100));
                                  if (picked != null && mounted) {
                                    setState(() => _end = picked);
                                  }
                                },
                          icon: const Icon(Icons.event),
                          label: Text(_end == null
                              ? '选择合同到期日（选填）'
                              : '${_end!.year}-${_end!.month.toString().padLeft(2, '0')}-${_end!.day.toString().padLeft(2, '0')}')),
                      if (_error != null)
                        Text(_error!,
                            style: const TextStyle(color: Palette.coral)),
                      const SizedBox(height: 8),
                      const Text('此处仅创建档案元数据；劳动合同扫描件需在后端文件系统安全归档。',
                          style: TextStyle(fontSize: 11, color: Palette.muted)),
                    ])))),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('取消')),
          FilledButton(
              key: const Key('hr_employee_save'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '保存中…' : '保存档案')),
        ],
      );
}

class _EmployeeActivityDetail extends StatefulWidget {
  final AppState app;
  final EmployeeArchive employee;
  final CrmAccess access;
  const _EmployeeActivityDetail(
      {required this.app, required this.employee, required this.access});

  @override
  State<_EmployeeActivityDetail> createState() =>
      _EmployeeActivityDetailState();
}

class _EmployeeActivityDetailState extends State<_EmployeeActivityDetail> {
  late Future<List<CrmActivity>> _activitiesFuture;
  late Future<List<CrmContractDocument>> _documentsFuture;
  late EmployeeArchive _employee;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _employee = widget.employee;
    _reload();
  }

  void _reload() {
    _activitiesFuture = widget.app.crmGateway
        .employeeActivities(widget.app.user!, _employee.id);
    _documentsFuture = widget.access.contracts
        ? widget.app.crmGateway
            .contractDocuments(widget.app.user!, _employee.id)
        : Future.value(const <CrmContractDocument>[]);
  }

  Future<void> _refresh() async {
    setState(_reload);
    try {
      await Future.wait<Object>([_activitiesFuture, _documentsFuture]);
    } catch (_) {
      // Section-level FutureBuilders display the individual errors.
    }
  }

  Future<void> _uploadContract() async {
    final user = widget.app.user;
    final access = CrmAccess.forUser(user);
    if (_uploading ||
        user == null ||
        !access.contracts ||
        !access.editEmployees) {
      return;
    }
    setState(() {
      _uploading = true;
    });
    PickedContractDocument? file;
    try {
      file = await const ContractDocuments().pick();
      if (file == null || !mounted) {
        return;
      }
      final currentUser = widget.app.user;
      final currentAccess = CrmAccess.forUser(currentUser);
      if (currentUser == null ||
          currentUser.id != user.id ||
          !currentAccess.contracts ||
          !currentAccess.editEmployees) {
        throw StateError('账号或合同归档权限已变化，请重新进入员工档案');
      }
      await widget.app.crmGateway.uploadContractDocument(
        currentUser,
        _employee.id,
        filePath: file.path,
        fileName: file.name,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(pandoraDemo ? '演示材料已提交审核（未上传真实文件）' : '合同材料已提交，等待管理员审核')));
      await _refresh();
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message ?? '合同文件操作失败')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('合同归档失败：$error')));
      }
    } finally {
      await file?.release();
      if (mounted) {
        setState(() {
          _uploading = false;
        });
      }
    }
  }

  Future<void> _openDocument(CrmContractDocument document) async {
    if (!CrmAccess.forUser(widget.app.user).contracts) {
      return;
    }
    final link = document.downloadUrl.trim();
    if (link.isEmpty) {
      if (!pandoraDemo) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('服务端未提供授权文件地址')));
        return;
      }
      await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: const Text('合同材料'),
                content: Text(
                    '${document.fileName}\n归档状态：${document.status == 'ARCHIVED' ? '已归档' : document.status}\n\n演示模式仅保存文件名称和归档状态，不会上传或下载真实合同。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('知道了'))
                ],
              ));
      return;
    }
    final uri = Uri.tryParse(link);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('服务端未提供有效的授权文件地址')));
      return;
    }
    try {
      await const ContractDocuments().open(uri);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message ?? '无法打开合同文件')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('当前设备无法打开合同文件')));
      }
    }
  }

  Widget _contractSection() => Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(
                  child: Text('劳动合同材料',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Palette.deep))),
              if (widget.access.editEmployees)
                TextButton.icon(
                  key: const Key('hr_upload_contract'),
                  onPressed: _uploading ? null : _uploadContract,
                  icon: _uploading
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.upload_file_outlined),
                  label: Text(_uploading ? '上传中' : '上传材料'),
                ),
            ]),
            Text(
                '到期日：${_employee.contractEnd.isEmpty ? '未录入' : _employee.contractEnd}'),
            const SizedBox(height: 8),
            FutureBuilder<List<CrmContractDocument>>(
              future: _documentsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return Text('合同材料暂不可用：${snapshot.error}',
                      style:
                          const TextStyle(color: Palette.coral, fontSize: 12));
                }
                final docs = snapshot.data ?? const <CrmContractDocument>[];
                if (docs.isEmpty) {
                  return const Text('归档状态：待上传\n暂无合同材料',
                      style: TextStyle(color: Palette.muted, fontSize: 12));
                }
                return Column(children: [
                  Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                          '归档状态：${_contractStatusLabel(docs.first.status)}')),
                  if (docs.first.status == 'SUPPLEMENT_REQUIRED')
                    const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('请补充合同材料后重新上传',
                            style: TextStyle(color: Palette.coral))),
                  for (final document in docs)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.description_outlined,
                          color: Palette.primary),
                      title: Text(document.fileName,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                          '${document.fileType} · ${document.uploadedAt} · ${_contractStatusLabel(document.status)}'),
                      trailing: IconButton(
                        tooltip: '查看/下载',
                        onPressed: () => _openDocument(document),
                        icon: const Icon(Icons.open_in_new),
                      ),
                    ),
                ]);
              },
            ),
            if (!widget.access.editEmployees)
              const Text('仅具备人事档案管理权限的人员可以上传合同材料。',
                  style: TextStyle(fontSize: 11, color: Palette.muted)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const SizedBox.shrink()),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                  child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_employee.name,
                          style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: Palette.deep)),
                      const SizedBox(height: 8),
                      Text('部门：${_employee.department}'),
                      Text('岗位职责：${_employee.duty}'),
                      Text('账号状态：${_employee.active ? '在职' : '已停用（历史档案保留）'}'),
                      if (widget.access.contractAlerts) ...[
                        const Divider(),
                        Text(
                            '合同到期日：${_employee.contractEnd.isEmpty ? '未录入' : _employee.contractEnd}'),
                        if (_employee.daysToContractEnd(DateTime.now())
                            case final days?)
                          Text(
                              days < 0
                                  ? '已逾期 ${days.abs()} 天'
                                  : days <= 30
                                      ? '$days 天后到期'
                                      : '合同有效期内',
                              style: TextStyle(
                                  color: days <= 30
                                      ? Palette.coral
                                      : Palette.muted)),
                        if (widget.access.contracts)
                          FutureBuilder<List<CrmContractDocument>>(
                            future: _documentsFuture,
                            builder: (context, snapshot) => Text(
                                '合同材料：${snapshot.hasError ? '暂不可用' : snapshot.hasData ? snapshot.data!.isEmpty ? '待上传' : _contractStatusLabel(snapshot.data!.first.status) : '加载中'}'),
                          ),
                      ],
                    ]),
              )),
              if (widget.access.contracts) _contractSection(),
              const SizedBox(height: 4),
              const Text('参与过的业务',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Palette.deep)),
              const SizedBox(height: 8),
              FutureBuilder<List<CrmActivity>>(
                future: _activitiesFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(
                        child: Padding(
                            padding: EdgeInsets.all(16),
                            child: CircularProgressIndicator()));
                  }
                  if (snapshot.hasError) {
                    return Text('业务记录暂不可用：${snapshot.error}',
                        style: const TextStyle(color: Palette.coral));
                  }
                  final activities = snapshot.data ?? const <CrmActivity>[];
                  if (activities.isEmpty) {
                    return const Text('暂无有权限查看的业务参与记录',
                        style: TextStyle(color: Palette.muted));
                  }
                  return Column(children: [
                    for (final activity in activities)
                      Card(
                          child: ListTile(
                        leading: const Icon(Icons.work_history_outlined),
                        title: Text(activity.title),
                        subtitle: Text(
                            '${crmActivityKindLabel(activity.kind)} · ${activity.date}\n'
                            '${crmStatusLabel(activity.status)} · 负责人 ${activity.ownerName}\n'
                            '参与人员：${activity.participantNames.isEmpty ? '${activity.participantIds.length} 人' : activity.participantNames.join('、')}'),
                        isThreeLine: true,
                      )),
                  ]);
                },
              ),
            ],
          ),
        ),
      );
}
