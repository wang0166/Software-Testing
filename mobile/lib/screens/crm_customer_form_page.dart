import 'package:flutter/material.dart';
import '../core/models.dart';
import '../crm/crm_models.dart';

/// Shared create/edit form. Sensitive contact details are deliberately not
/// edited on existing records here; new primary-contact fields are created
/// through the contact endpoint after the customer archive is created.
class CrmCustomerFormPage extends StatefulWidget {
  final CrmCustomer? initial;
  final bool editMembership;
  final bool requestApproval;
  final bool editBasic;
  final bool canManageContacts;
  final bool editSensitiveFields;
  const CrmCustomerFormPage(
      {super.key,
      this.initial,
      this.editMembership = true,
      this.requestApproval = false,
      this.editBasic = true,
      this.canManageContacts = true,
      this.editSensitiveFields = true});

  @override
  State<CrmCustomerFormPage> createState() => _CrmCustomerFormPageState();
}

class _CrmCustomerFormPageState extends State<CrmCustomerFormPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _expires;
  late final TextEditingController _remark;
  late final TextEditingController _businessCreditCode;
  late final TextEditingController _contactName;
  late final TextEditingController _contactPosition;
  late final TextEditingController _contactPhone;
  late final TextEditingController _contactEmail;
  late String _category;
  late String _business;
  late String _tier;
  late List<String> _businessOptions;
  late List<String> _tierOptions;
  static const _businesses = [
    '会员服务',
    '线上商城',
    '演出活动',
    '高端私宴',
    '企业参访',
    '线下沙龙',
  ];
  static const _tiers = [
    '普通客户',
    '银卡会员',
    '金卡会员',
    '尊享会员',
    '演出年卡',
    '企业客户',
  ];

  @override
  void initState() {
    super.initState();
    final c = widget.initial;
    _name = TextEditingController(text: c?.name ?? '');
    _expires = TextEditingController(text: c?.memberExpiresAt ?? '');
    _remark = TextEditingController(text: c?.remark ?? '');
    _businessCreditCode =
        TextEditingController(text: c?.businessCreditCode ?? '');
    _contactName = TextEditingController();
    _contactPosition = TextEditingController();
    _contactPhone = TextEditingController();
    _contactEmail = TextEditingController();
    _category = c?.category == 'COMPANY' ? 'COMPANY' : 'PERSON';
    _businessOptions = [
      ..._businesses,
      if (c != null &&
          c.business.isNotEmpty &&
          !_businesses.contains(c.business))
        c.business,
    ];
    _tierOptions = [
      ..._tiers,
      if (c != null &&
          c.memberTier.isNotEmpty &&
          !_tiers.contains(c.memberTier))
        c.memberTier,
    ];
    _business = c != null && _businessOptions.contains(c.business)
        ? c.business
        : _businessOptions.first;
    _tier = c != null && _tierOptions.contains(c.memberTier)
        ? c.memberTier
        : _tierOptions.first;
  }

  @override
  void dispose() {
    _name.dispose();
    _expires.dispose();
    _remark.dispose();
    _businessCreditCode.dispose();
    _contactName.dispose();
    _contactPosition.dispose();
    _contactPhone.dispose();
    _contactEmail.dispose();
    super.dispose();
  }

  String? _dateValidator(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) {
      return null;
    }
    final parsed = DateTime.tryParse(text);
    if (parsed == null || text.length != 10) {
      return '请选择有效日期';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    final content = SizedBox(
      width: (MediaQuery.sizeOf(context).width - 64)
          .clamp(220.0, 440.0)
          .toDouble(),
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('crm_customer_name'),
                controller: _name,
                readOnly: !widget.editBasic,
                maxLength: 60,
                decoration: const InputDecoration(labelText: '客户名称 *'),
                validator: (value) {
                  final length = value?.trim().length ?? 0;
                  return length < 2 || length > 60 ? '请输入 2–60 个字符' : null;
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '客户类型'),
                items: const [
                  DropdownMenuItem(value: 'PERSON', child: Text('个人客户')),
                  DropdownMenuItem(value: 'COMPANY', child: Text('企业客户')),
                ],
                onChanged: editing
                    ? null
                    : (value) => setState(() {
                          _category = value ?? _category;
                          _tier = _category == 'COMPANY' ? '企业客户' : '普通客户';
                          _expires.clear();
                          if (_category != 'COMPANY') {
                            _businessCreditCode.clear();
                          }
                        }),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _business,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '主要业务'),
                items: _businessOptions
                    .map((value) =>
                        DropdownMenuItem(value: value, child: Text(value)))
                    .toList(),
                onChanged: widget.editBasic
                    ? (value) => setState(() => _business = value ?? _business)
                    : null,
              ),
              if (_category == 'COMPANY') ...[
                const SizedBox(height: 12),
                if (widget.editSensitiveFields)
                  TextFormField(
                    key: const Key('crm_business_credit_code'),
                    controller: _businessCreditCode,
                    readOnly: !widget.editBasic,
                    maxLength: 18,
                    textCapitalization: TextCapitalization.characters,
                    decoration:
                        const InputDecoration(labelText: '统一社会信用代码（选填）'),
                    validator: (value) {
                      final code = (value ?? '').trim();
                      return code.isNotEmpty && code.length != 18
                          ? '统一社会信用代码应为 18 位'
                          : null;
                    },
                  )
                else
                  const Text('统一社会信用代码：当前账号无权查看或维护，请联系授权管理员。',
                      style: TextStyle(color: Colors.black54, fontSize: 12)),
              ],
              if (!editing && widget.canManageContacts) ...[
                const SizedBox(height: 18),
                const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('主要联系人（选填）',
                        style: TextStyle(fontWeight: FontWeight.w800))),
                const SizedBox(height: 8),
                TextFormField(
                    controller: _contactName,
                    maxLength: 40,
                    decoration: const InputDecoration(labelText: '联系人姓名'),
                    validator: (value) {
                      final hasOther =
                          _contactPosition.text.trim().isNotEmpty ||
                              _contactPhone.text.trim().isNotEmpty ||
                              _contactEmail.text.trim().isNotEmpty;
                      return hasOther && (value?.trim().length ?? 0) < 2
                          ? '填写了联系人信息时，请同时填写联系人姓名'
                          : null;
                    }),
                const SizedBox(height: 8),
                TextFormField(
                    controller: _contactPosition,
                    maxLength: 60,
                    decoration: const InputDecoration(labelText: '职务 / 关系')),
                const SizedBox(height: 8),
                TextFormField(
                    controller: _contactPhone,
                    maxLength: 30,
                    keyboardType: TextInputType.phone,
                    readOnly: !widget.editSensitiveFields,
                    decoration: InputDecoration(
                        labelText: '联系电话',
                        helperText: widget.editSensitiveFields
                            ? null
                            : '当前账号无敏感信息权限，电话需由授权人员维护'),
                    validator: (value) {
                      if (!widget.editSensitiveFields) return null;
                      final digits =
                          (value ?? '').replaceAll(RegExp(r'\D'), '');
                      return digits.isNotEmpty &&
                              (digits.length < 7 || digits.length > 15)
                          ? '请输入 7–15 位有效电话号码'
                          : null;
                    }),
                const SizedBox(height: 8),
                TextFormField(
                    controller: _contactEmail,
                    maxLength: 100,
                    keyboardType: TextInputType.emailAddress,
                    readOnly: !widget.editSensitiveFields,
                    decoration: InputDecoration(
                        labelText: '电子邮箱',
                        helperText: widget.editSensitiveFields
                            ? null
                            : '当前账号无敏感信息权限，邮箱需由授权人员维护'),
                    validator: (value) {
                      if (!widget.editSensitiveFields) return null;
                      final email = (value ?? '').trim();
                      return email.isNotEmpty &&
                              !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                  .hasMatch(email)
                          ? '邮箱格式不正确'
                          : null;
                    }),
              ],
              const SizedBox(height: 18),
              if (_category == 'PERSON' && widget.editMembership) ...[
                const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('会员资格',
                        style: TextStyle(fontWeight: FontWeight.w800))),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  key: ValueKey('tier_$_category'),
                  initialValue: _tier,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '会员等级'),
                  items: _tierOptions
                      .where((v) => v != '企业客户' || v == _tier)
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
                  onChanged: (v) => setState(() {
                    _tier = v ?? _tier;
                    if (_tier == '普通客户') {
                      _expires.clear();
                    }
                  }),
                ),
                if (_tier != '普通客户') ...[
                  const SizedBox(height: 12),
                  TextFormField(
                      key: const Key('crm_member_expiry'),
                      controller: _expires,
                      readOnly: true,
                      validator: _dateValidator,
                      decoration: InputDecoration(
                          labelText: '会员有效期至',
                          hintText: '选择日期',
                          suffixIcon: IconButton(
                              tooltip: '清除有效期',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(_expires.clear))),
                      onTap: () async {
                        final now = chinaNow;
                        final first = DateTime(2000),
                            last = DateTime(2100, 12, 31);
                        final parsed = DateTime.tryParse(_expires.text) ?? now;
                        final initial =
                            parsed.isBefore(first) || parsed.isAfter(last)
                                ? now
                                : parsed;
                        final picked = await showDatePicker(
                            context: context,
                            initialDate: initial,
                            firstDate: first,
                            lastDate: last);
                        if (picked != null && mounted) {
                          setState(() => _expires.text =
                              '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
                        }
                      }),
                ],
              ] else if (editing && _category == 'PERSON') ...[
                Align(
                    alignment: Alignment.centerLeft,
                    child: Text('会员等级：$_tier（仅授权人员可调整）')),
                const SizedBox(height: 12),
              ],
              const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('服务备注',
                      style: TextStyle(fontWeight: FontWeight.w800))),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('crm_customer_remark'),
                controller: _remark,
                readOnly: !widget.editBasic,
                maxLines: 2,
                maxLength: 200,
                decoration: const InputDecoration(labelText: '客户备注（选填）'),
              ),
              const SizedBox(height: 4),
              Text(
                editing
                    ? (widget.requestApproval
                        ? '提交后由创始人审核，审核通过前原资料不变。'
                        : '保存后更新原客户编号对应的资料。联系人请在客户详情的联系人管理中维护。')
                    : '保存后创建客户档案；主要联系人将同步建档。重复客户会先进行核验。',
                style: TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    );
    final actions = <Widget>[
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        key: const Key('crm_customer_save'),
        onPressed: () {
          if (_form.currentState?.validate() != true) {
            return;
          }
          Navigator.pop(context, <String, String>{
            'name': _name.text.trim(),
            'category': _category,
            'business': _business,
            'tier': _tier,
            'memberExpiresAt': _expires.text.trim(),
            'linkedMallMemberId': widget.initial?.linkedMallMemberId ?? '',
            'linkedTicketCardId': widget.initial?.linkedTicketCardId ?? '',
            'remark': _remark.text.trim(),
            'businessCreditCode': _businessCreditCode.text.trim().toUpperCase(),
            'primaryContactName': _contactName.text.trim(),
            'primaryContactPosition': _contactPosition.text.trim(),
            'primaryContactPhone': _contactPhone.text.trim(),
            'primaryContactEmail': _contactEmail.text.trim(),
          });
        },
        child:
            Text(editing ? (widget.requestApproval ? '提交审核' : '保存修改') : '保存档案'),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
          title: Text(editing
              ? (widget.requestApproval ? '申请修改客户资料' : '编辑客户资料')
              : '新增客户档案')),
      body: SafeArea(
          child: Column(children: [
        Expanded(
            child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: content))),
        Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.end, children: actions)),
      ])),
    );
  }
}
