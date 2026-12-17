import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../crm/crm_models.dart';

class CrmDuplicateReviewPage extends StatefulWidget {
  final String customerName;
  final List<CrmDuplicateMatch> matches;
  final bool nameOnlyCheck;
  const CrmDuplicateReviewPage({
    super.key,
    required this.customerName,
    required this.matches,
    this.nameOnlyCheck = false,
  });

  @override
  State<CrmDuplicateReviewPage> createState() => _CrmDuplicateReviewPageState();
}

class _CrmDuplicateReviewPageState extends State<CrmDuplicateReviewPage> {
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reason.addListener(_onReasonChanged);
  }

  void _onReasonChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _reason.removeListener(_onReasonChanged);
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasMatches = widget.matches.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(hasMatches ? '客户重复核验' : '查重能力提示'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Icon(
              hasMatches ? Icons.warning_amber_rounded : Icons.info_outline,
              size: 42,
              color: hasMatches ? Palette.coral : Palette.primary,
            ),
            const SizedBox(height: 8),
            Text(
              hasMatches ? '发现可能重复的客户档案' : '尚未发现名称相同的客户',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: Palette.deep,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '正在创建：${widget.customerName}。请先核对客户信息，避免重复建档。',
              style: const TextStyle(color: Palette.muted),
            ),
            if (widget.nameOnlyCheck) ...[
              const SizedBox(height: 12),
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    '当前后端仅支持客户名称查重，电话和统一社会信用代码尚未核验。请在继续前人工确认；后端升级后才能完成完整查重。',
                    style: TextStyle(
                      color: Palette.coral,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            for (final match in widget.matches)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: const Icon(Icons.person_search_outlined),
                  title: Text(
                    match.customer.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    '编号：${match.customer.id}\\n'
                    '${match.matchedFields.isEmpty ? '存在相似客户信息' : match.matchedFields.join('、')}\\n'
                    '负责人：${match.customer.ownersLabel}',
                  ),
                  isThreeLine: true,
                ),
              ),
            if (hasMatches) ...[
              const SizedBox(height: 12),
              const Text(
                '如确认不是同一客户，仍需新增，请填写原因（至少 4 个字）。该原因会进入客户操作记录。',
                style: TextStyle(color: Palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _reason,
                minLines: 2,
                maxLines: 4,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: '重复建档原因 *',
                  hintText: '例如：同名不同人，已核实企业主体不同',
                ),
              ),
            ] else if (!widget.nameOnlyCheck) ...[
              const Text('未发现疑似重复记录。', style: TextStyle(color: Palette.muted)),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('返回修改客户资料'),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('crm_duplicate_override'),
                  onPressed: hasMatches
                      ? (_reason.text.trim().length < 4
                          ? null
                          : () => Navigator.pop(context, _reason.text.trim()))
                      : (widget.nameOnlyCheck
                          ? () => Navigator.pop(context, '')
                          : null),
                  child: Text(
                    hasMatches ? '确认非重复，继续建档' : '已人工核对，继续建档',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
