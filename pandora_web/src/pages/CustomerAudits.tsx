import { useState } from 'react';
import { directory, type AuditEntry } from '../api/directory';
import { Modal } from '../components/ui';
import { formatCrmTime } from './CrmView';
import { Facts, FiltersBar, Records, useRecords } from './DirectoryView';

const sources: Record<string, string> = { ADMIN: '管理端', ADMIN_WEB: '管理端', MOBILE: '移动端', APP: '移动端', WEB: '管理端', SYSTEM: '系统同步' };
const actions: Record<string, string> = {
  CUSTOMER_CREATED: '新增客户', CUSTOMER_UPDATED: '编辑客户', OWNER_ASSIGNED: '客户资料变更', OWNER_CHANGED: '客户资料变更',
  BENEFIT_CREATED: '新增会员权益', BENEFIT_UPDATED: '编辑会员权益', SOURCE_LINKED: '关联业务来源',
  BENEFIT_REDEEMED: '权益核销', ACTIVITY_CREATED: '新增业务记录', ACTIVITY_PROGRESS: '更新业务进度',
  ACTIVITY_UPDATED: '更新业务记录', FOLLOW_UP_CREATED: '新增跟进记录',
  CONTACT_CREATED: '新增联系人', CONTACT_UPDATED: '编辑联系人',
};
function isOwnerAction(action: string) { return /OWNER|负责人/i.test(action); }
function actionLabel(action: string) { return actions[action] ?? (isOwnerAction(action) ? '客户资料变更' : action); }
// 历史摘要可能含负责人姓名、会员/年卡编号、活动编号或内部流水号；仅保留可展示的业务摘要。
function visibleSummary(item: AuditEntry) {
  if (isOwnerAction(item.action)) return '负责人变更详情已隐藏';
  if (item.action === 'SOURCE_LINKED') return '已关联业务来源';
  if (item.action === 'FOLLOW_UP_CREATED') return '新增跟进记录';
  if (item.action === 'ACTIVITY_CREATED') return '新增业务记录';
  if (item.action === 'ACTIVITY_PROGRESS') return '更新业务进度';
  if (item.action === 'ACTIVITY_UPDATED') return '更新业务记录';
  if (item.action === 'BENEFIT_REDEEMED') return '核销会员权益';
  return item.summary ?? '';
}
// 客户资料只展示模板已有字段：操作详情不展示已隐藏的模板外客户属性变化、内部编号或来源编号。
const hiddenCustomerFields = new Set(['category', 'business', 'memberTier', 'memberStatus', 'memberJoinedAt', 'lastFollowUpAt',
  'ownerId', 'ownerIds', 'ownerName', 'ownerNames', 'businessCreditCode', 'maskedContact', 'remark',
  'annualCardLimit', 'annualCardUsed', 'linkedTicketCardId', 'linkedMallMemberId', 'handoverNote', 'link']);
const changeFieldLabels: Record<string, string> = {
  name: '客户姓名', userName: '用户名称', memberExpiresAt: '会员到期日', memberNote: '会员备注', contact: '联系人', contactName: '联系人姓名',
  contactPosition: '联系人职务', contactPhone: '联系人电话', contactStatus: '联系人状态', benefit: '权益', benefitTitle: '权益名称',
  benefitTotal: '权益总次数', benefitStatus: '履约状态', link: '关联来源',
  order: '订单', activityTitle: '活动名称',
};
export function AuditList({ customerId, customerName, ownersOnly }: { customerId?: string; customerName?: string; ownersOnly?: boolean }) {
  const result = useRecords((filters, page) => directory.audits(ownersOnly ? { actionGroup: 'OWNER' } : filters, page, customerId));
  const mixed = !result.loading && !result.error && result.data && 'mixed' in result.data && result.data.mixed === true;
  const [entry, setEntry] = useState<AuditEntry>();
  const changes = (entry?.changes ?? []).filter(change => !hiddenCustomerFields.has(change.field));
  return <>
    {!customerId && <FiltersBar search={result.search} placeholder="客户姓名或操作内容">
      <label>操作人<input className="pd-input" name="operator" maxLength={100} /></label>
      <label>来源<select className="pd-select" name="source"><option value="">全部来源</option><option value="MOBILE">移动端</option>
        <option value="WEB">管理端</option><option value="SYSTEM">系统同步</option></select></label>
      <label>开始日期<input className="pd-input" type="date" name="from" /></label>
      <label>结束日期<input className="pd-input" type="date" name="to" /></label>
    </FiltersBar>}
    {mixed && <p className="pd-hint">当前接口按全部操作分页。这里只显示本页的负责人变更，页数和总数包含其他操作。</p>}
    <Records result={result} headers={customerId ? ['操作时间', '操作人 / 来源', '操作内容', '详情'] : ['客户 / 操作时间', '操作人 / 来源', '操作内容', '详情']} empty={mixed ? '本页没有负责人变更' : ownersOnly ? '暂无负责人变更记录' : '暂无客户操作记录'} row={item => [
      customerId ? <small>{formatCrmTime(item.createdAt)}</small>
        : <div className="pd-member-copy"><b>{item.customerName}</b><small>{formatCrmTime(item.createdAt)}</small></div>,
      <div className="pd-member-copy"><b>{item.operatorName || '—'}</b><small>{sources[item.source] ?? item.source}</small></div>,
      <div className="pd-member-copy"><b>{actionLabel(item.action)}</b><small>{visibleSummary(item)}</small></div>,
      <button className="pd-btn text" onClick={() => setEntry(item)}>查看变更</button>,
    ]} />
    {entry && <Modal title="客户操作详情" onClose={() => setEntry(undefined)}>
      <Facts values={{ 客户: customerName || entry.customerName, 操作时间: formatCrmTime(entry.createdAt),
        操作人: entry.operatorName, 操作来源: sources[entry.source] ?? entry.source, 操作: actionLabel(entry.action), 内容: visibleSummary(entry) }} />
      {changes.length ? <div className="pd-scroll-x"><table className="pd-table pd-directory-table pd-crm-compact-table">
        <thead><tr><th>字段</th><th>变更前</th><th>变更后</th></tr></thead><tbody>
          {changes.map((change, i) => <tr key={i}><td>{changeFieldLabels[change.field] ?? change.field}</td><td>{change.before ?? '—'}</td><td>{change.after ?? '—'}</td></tr>)}
        </tbody></table></div> : <p className="pd-hint">{entry.changes?.length ? '本次变更仅涉及已不再展示的历史字段。' : '后端未提供逐字段变更记录。'}</p>}
    </Modal>}
  </>;
}
