import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../crm/crm_models.dart';

class CrmContactsPage extends StatefulWidget {
  final CrmCustomer customer;
  final bool canManage;
  final bool canEditSensitive;
  final Future<List<CrmContact>> Function() load;
  final Future<CrmContact> Function(
      {String? contactId,
      required String name,
      required String position,
      required String phone,
      required String email,
      required String note,
      required bool isPrimary,
      required bool active}) save;
  const CrmContactsPage(
      {super.key,
      required this.customer,
      required this.canManage,
      required this.canEditSensitive,
      required this.load,
      required this.save});

  @override
  State<CrmContactsPage> createState() => _CrmContactsPageState();
}

class _CrmContactsPageState extends State<CrmContactsPage> {
  late Future<List<CrmContact>> _future;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _future = Future<List<CrmContact>>.sync(widget.load);
  }

  Future<void> _refresh() async {
    final next = Future<List<CrmContact>>.sync(widget.load);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {/* FutureBuilder shows the error. */}
  }

  Future<void> _edit({CrmContact? initial, bool active = true}) async {
    if (!widget.canManage || _saving) return;
    final draft = await Navigator.of(context).push<_CrmContactDraft>(
        MaterialPageRoute(
            builder: (_) => _CrmContactFormPage(
                initial: initial,
                active: active,
                canEditSensitive: widget.canEditSensitive)));
    if (draft == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.save(
          contactId: initial?.id,
          name: draft.name,
          position: draft.position,
          phone: draft.phone,
          email: draft.email,
          note: draft.note,
          isPrimary: draft.isPrimary,
          active: draft.active);
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(initial == null ? '联系人已添加' : '联系人已更新')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存联系人失败：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('客户联系人')),
        floatingActionButton: widget.canManage
            ? FloatingActionButton.extended(
                key: const Key('crm_add_contact'),
                onPressed: _saving ? null : () => _edit(),
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('新增联系人'))
            : null,
        body: RefreshIndicator(
            onRefresh: _refresh,
            child: FutureBuilder<List<CrmContact>>(
              future: _future,
              builder: (context, snapshot) {
                final rows = snapshot.data ?? const <CrmContact>[];
                return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      Text(widget.customer.name,
                          style: const TextStyle(
                              fontSize: 20,
                              color: Palette.deep,
                              fontWeight: FontWeight.w800)),
                      Text('客户编号：${widget.customer.id}',
                          style: const TextStyle(color: Palette.muted)),
                      const SizedBox(height: 12),
                      if (snapshot.connectionState != ConnectionState.done)
                        const Center(
                            child: Padding(
                                padding: EdgeInsets.all(24),
                                child: CircularProgressIndicator()))
                      else if (snapshot.hasError)
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(children: [
                                  const Text('联系人信息暂不可用，未显示虚构数据。'),
                                  TextButton(
                                      onPressed: _refresh,
                                      child: const Text('重试')),
                                ])))
                      else if (rows.isEmpty)
                        const Card(
                            child: Padding(
                                padding: EdgeInsets.all(20),
                                child: Text('暂无联系人，请添加客户主要联系人。')))
                      else
                        for (final contact in rows)
                          Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ListTile(
                                leading: CircleAvatar(
                                    child: Icon(contact.isPrimary
                                        ? Icons.star
                                        : Icons.person_outline)),
                                title: Row(children: [
                                  Expanded(
                                      child: Text(contact.name,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800))),
                                  if (contact.isPrimary)
                                    const Chip(label: Text('主要联系人'))
                                ]),
                                subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text([
                                      if (!contact.active) '联系人状态：已停用',
                                      if (contact.position.isNotEmpty)
                                        contact.position,
                                      if (contact.phone.isNotEmpty)
                                        '电话：${contact.phone}',
                                      if (contact.email.isNotEmpty)
                                        '邮箱：${contact.email}',
                                      if (contact.note.isNotEmpty)
                                        '备注：${contact.note}',
                                    ].join('\n'))),
                                isThreeLine: true,
                                trailing: widget.canManage
                                    ? IconButton(
                                        tooltip: '编辑联系人',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: _saving
                                            ? null
                                            : () => _edit(
                                                initial: contact,
                                                active: contact.active))
                                    : null,
                                onTap: widget.canManage
                                    ? () => _edit(
                                        initial: contact,
                                        active: contact.active)
                                    : null,
                              )),
                      const SizedBox(height: 8),
                      const Text('联系人电话和邮箱由服务端按权限脱敏；停用联系人应保留历史关联，不直接删除。',
                          style: TextStyle(color: Palette.muted, fontSize: 12)),
                    ]);
              },
            )),
      );
}

class _CrmContactDraft {
  final String name, position, phone, email, note;
  final bool isPrimary, active;
  const _CrmContactDraft(
      {required this.name,
      required this.position,
      required this.phone,
      required this.email,
      required this.note,
      required this.isPrimary,
      required this.active});
}

class _CrmContactFormPage extends StatefulWidget {
  final CrmContact? initial;
  final bool active;
  final bool canEditSensitive;
  const _CrmContactFormPage(
      {this.initial, this.active = true, this.canEditSensitive = false});
  @override
  State<_CrmContactFormPage> createState() => _CrmContactFormPageState();
}

class _CrmContactFormPageState extends State<_CrmContactFormPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _position, _phone, _email, _note;
  late bool _primary, _active;

  bool _looksMasked(String value) =>
      value.contains('*') ||
      value.contains('•') ||
      value.contains('隐藏') ||
      value.contains('已脱敏');

  bool get _phoneMasked =>
      widget.initial != null && _looksMasked(widget.initial!.phone);
  bool get _emailMasked =>
      widget.initial != null && _looksMasked(widget.initial!.email);
  bool get _phoneReadOnly => !widget.canEditSensitive || _phoneMasked;
  bool get _emailReadOnly => !widget.canEditSensitive || _emailMasked;

  @override
  void initState() {
    super.initState();
    final item = widget.initial;
    _name = TextEditingController(text: item?.name ?? '');
    _position = TextEditingController(text: item?.position ?? '');
    _phone = TextEditingController(text: item?.phone ?? '');
    _email = TextEditingController(text: item?.email ?? '');
    _note = TextEditingController(text: item?.note ?? '');
    _primary = item?.isPrimary ?? false;
    _active = widget.active;
  }

  @override
  void dispose() {
    _name.dispose();
    _position.dispose();
    _phone.dispose();
    _email.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    if (_form.currentState?.validate() != true) return;
    Navigator.of(context).pop(_CrmContactDraft(
        name: _name.text.trim(),
        position: _position.text.trim(),
        phone: _phone.text.trim(),
        email: _email.text.trim(),
        note: _note.text.trim(),
        isPrimary: _primary,
        active: _active));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.initial == null ? '新增联系人' : '编辑联系人')),
        body: SafeArea(
            child: Form(
                key: _form,
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  TextFormField(
                      controller: _name,
                      maxLength: 40,
                      decoration: const InputDecoration(labelText: '联系人姓名 *'),
                      validator: (value) => (value?.trim().length ?? 0) < 2
                          ? '请输入至少 2 个字符'
                          : null),
                  const SizedBox(height: 12),
                  TextFormField(
                      controller: _position,
                      maxLength: 60,
                      decoration:
                          const InputDecoration(labelText: '职务 / 客户关系')),
                  const SizedBox(height: 12),
                  TextFormField(
                      controller: _phone,
                      maxLength: 30,
                      keyboardType: TextInputType.phone,
                      readOnly: _phoneReadOnly,
                      decoration: InputDecoration(
                          labelText: '联系电话',
                          helperText: !widget.canEditSensitive
                              ? '当前账号无敏感信息权限，电话需由授权人员维护'
                              : (_phoneMasked
                                  ? '当前账号仅能查看脱敏号码，保存时会保留原号码'
                                  : null)),
                      validator: (value) {
                        if (_phoneReadOnly) return null;
                        final digits =
                            (value ?? '').replaceAll(RegExp(r'\D'), '');
                        return digits.isNotEmpty &&
                                (digits.length < 7 || digits.length > 15)
                            ? '请输入 7–15 位有效电话号码'
                            : null;
                      }),
                  const SizedBox(height: 12),
                  TextFormField(
                      controller: _email,
                      maxLength: 100,
                      keyboardType: TextInputType.emailAddress,
                      readOnly: _emailReadOnly,
                      decoration: InputDecoration(
                          labelText: '电子邮箱',
                          helperText: !widget.canEditSensitive
                              ? '当前账号无敏感信息权限，邮箱需由授权人员维护'
                              : (_emailMasked
                                  ? '当前账号仅能查看脱敏邮箱，保存时会保留原邮箱'
                                  : null)),
                      validator: (value) {
                        if (!widget.canEditSensitive || _emailMasked) {
                          return null;
                        }
                        final email = (value ?? '').trim();
                        return email.isNotEmpty &&
                                !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                    .hasMatch(email)
                            ? '邮箱格式不正确'
                            : null;
                      }),
                  const SizedBox(height: 12),
                  TextFormField(
                      controller: _note,
                      maxLength: 200,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: '备注（选填）')),
                  SwitchListTile(
                      value: _primary,
                      title: const Text('设为主要联系人'),
                      subtitle: const Text('同一客户只能有一位有效的主要联系人'),
                      onChanged: (value) => setState(() => _primary = value)),
                  if (widget.initial != null)
                    SwitchListTile(
                        value: _active,
                        title: const Text('联系人状态'),
                        subtitle: Text(_active ? '在用' : '已停用'),
                        onChanged: (value) => setState(() {
                              _active = value;
                              if (!value) _primary = false;
                            })),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                      key: const Key('crm_contact_save'),
                      onPressed: _save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('保存联系人')),
                ]))),
      );
}
