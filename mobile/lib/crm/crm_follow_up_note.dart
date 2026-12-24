/// Human-readable follow-up fields stored in the existing activity.note field.
/// This keeps the existing FOLLOW_UP API and old notes compatible.
class CrmFollowUpNote {
  static const methods = ['电话', '微信', '面谈', '邮件', '其他'];
  static const maxLength = 200;
  final String method, content, feedback, nextPlan, nextDate;
  const CrmFollowUpNote(
      {this.method = '其他',
      this.content = '',
      this.feedback = '',
      this.nextPlan = '',
      this.nextDate = ''});

  factory CrmFollowUpNote.parse(String note) {
    final match = RegExp(
            r'^跟进方式：([^\n]*)\n沟通内容：([^\n]*)\n客户反馈：([^\n]*)\n下次计划：([^\n]*)\n下次日期：([^\n]*)$')
        .firstMatch(note);
    if (match == null) return CrmFollowUpNote(method: '', content: note);
    final method = match.group(1)!;
    return CrmFollowUpNote(
        method: methods.contains(method) ? method : '其他',
        content: match.group(2)!,
        feedback: match.group(3)!,
        nextPlan: match.group(4)!,
        nextDate: match.group(5)!);
  }

  String encode() {
    String clean(String text) =>
        text.trim().replaceAll(RegExp(r'[\r\n]+'), ' ');
    return '跟进方式：${clean(method)}\n沟通内容：${clean(content)}\n客户反馈：${clean(feedback)}\n下次计划：${clean(nextPlan)}\n下次日期：${clean(nextDate)}';
  }
}
