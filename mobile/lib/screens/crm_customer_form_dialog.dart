import 'package:flutter/material.dart';
import '../crm/crm_models.dart';

/// Shared create/edit form. Sensitive contact details are deliberately not
/// edited or cached here; those remain server-authorized fields.
class CrmCustomerFormDialog extends StatefulWidget {
  final CrmCustomer? initial;
  const CrmCustomerFormDialog({super.key, this.initial});

  @override
  State<CrmCustomerFormDialog> createState() => _CrmCustomerFormDialogState();
}

class _CrmCustomerFormDialogState extends State<CrmCustomerFormDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _expires;
  late final TextEditingController _mallId;
  late final TextEditingController _ticketId;
  late final TextEditingController _remark;
  late String _category;
  late String _business;
  late String _tier;
  late List<String> _businessOptions;
  late List<String> _tierOptions;
  static const _businesses = [
    '会员服务', '线上商城', '演出活动', '高端私宴', '企业参访', '线下沙龙',
  ];
  static const _tiers = [
    '普通客户', '银卡会员', '金卡会员', '尊享会员', '演出年卡', '企业客户',
  ];

  @override
  void initState() {
    super.initState();
    final c = widget.initial;
    _name = TextEditingController(text: c?.name ?? '');
    _expires = TextEditingController(text: c?.memberExpiresAt ?? '');
    _mallId = TextEditingController(text: c?.linkedMallMemberId ?? '');
    _ticketId = TextEditingController(text: c?.linkedTicketCardId ?? '');
    _remark = TextEditingController(text: c?.remark ?? '');
    _category = c?.category == 'COMPANY' ? 'COMPANY' : 'PERSON';
    _businessOptions = [
      ..._businesses,
      if (c != null && c.business.isNotEmpty && !_businesses.contains(c.business)) c.business,
    ];
    _tierOptions = [
      ..._tiers,
      if (c != null && c.memberTier.isNotEmpty && !_tiers.contains(c.memberTier)) c.memberTier,
    ];
    _business = c != null && _businessOptions.contains(c.business) ? c.business : _businessOptions.first;
    _tier = c != null && _tierOptions.contains(c.memberTier) ? c.memberTier : _tierOptions.first;
  }

  @override
  void dispose() {
    _name.dispose();
    _expires.dispose();
    _mallId.dispose();
    _ticketId.dispose();
    _remark.dispose();
    super.dispose();
  }

  String? _dateValidator(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) {
      return null;
    }
    final parsed = DateTime.tryParse(text);
    if (parsed == null || text.length != 10) {
      return '请使用 YYYY-MM-DD 格式';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    return AlertDialog(
      title: Text(editing ? '编辑客户档案' : '新增客户档案'),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 64).clamp(220.0, 440.0).toDouble(),
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: const Key('crm_customer_name'),
                  controller: _name,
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
                  onChanged: (value) => setState(() => _category = value ?? _category),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _business,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '主要业务'),
                  items: _businessOptions.map((value) => DropdownMenuItem(
                    value: value, child: Text(value))).toList(),
                  onChanged: (value) => setState(() => _business = value ?? _business),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _tier,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '客户/会员等级'),
                  items: _tierOptions.map((value) => DropdownMenuItem(
                    value: value, child: Text(value))).toList(),
                  onChanged: (value) => setState(() => _tier = value ?? _tier),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  key: const Key('crm_member_expiry'),
                  controller: _expires,
                  keyboardType: TextInputType.datetime,
                  decoration: const InputDecoration(
                    labelText: '会员有效期至', hintText: 'YYYY-MM-DD',
                    helperText: '没有会员有效期可留空',
                  ),
                  validator: _dateValidator,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  key: const Key('crm_mall_member_id'),
                  controller: _mallId,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: '商城会员关联编号',
                    helperText: '用于关联商城会员及订单，不填写则不关联',
                  ),
                ),
                TextFormField(
                  key: const Key('crm_ticket_card_id'),
                  controller: _ticketId,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: '演出年卡关联编号',
                    helperText: '用于关联年卡及核销记录，不填写则不关联',
                  ),
                ),
                TextFormField(
                  key: const Key('crm_customer_remark'),
                  controller: _remark,
                  maxLines: 2,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: '客户备注（选填）'),
                ),
                const SizedBox(height: 4),
                const Text(
                  '联系方式、订单明细等敏感信息由服务端按岗位权限提供；本表不保存未脱敏联系方式。',
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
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
              'linkedMallMemberId': _mallId.text.trim(),
              'linkedTicketCardId': _ticketId.text.trim(),
              'remark': _remark.text.trim(),
            });
          },
          child: Text(editing ? '保存修改' : '保存档案'),
        ),
      ],
    );
  }
}
