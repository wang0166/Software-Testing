import { useState } from 'react';
import { directory, type AuditEntry } from '../api/directory';
import { Modal } from '../components/ui';
import { formatCrmTime } from './CrmView';
import { Facts, FiltersBar, Records, useRecords } from './DirectoryView';

const sources: Record<string, string> = { ADMIN: '管理端', ADMIN_WEB: '管理端', MOBILE: '移动端', APP: '移动端', WEB: '管理端', SYSTEM: '系统同步' };
const actions: Record<string, string> = {
  CUSTOMER_CREATED: '新增客户', CUSTOMER_UPDATED: '编辑客户', OWNER_ASSIGNED: '分配负责人', OWNER_CHANGED: '调整负责人', BENEFIT_CREATED: '新增会员权益', BENEFIT_UPDATED: '编辑会员权益', SOURCE_LINKED: '关联业务来源',
  BENEFIT_REDEEMED: '权益核销', ACTIVITY_CREATED: '新增业务记录', ACTIVITY_UPDATED: '更新业务记录',
};
export function AuditList({ customerId, customerName, ownersOnly }: { customerId?: string; customerName?: string; ownersOnly?: boolean }) {
  const result = useRecords((filters, page) => directory.audits(ownersOnly ? { actionGroup: 'OWNER' } : filters, page, customerId));
  const mixed = !result.loading && !result.error && result.data && 'mixed' in result.data && result.data.mixed === true;
  const [entry, setEntry] = useState<AuditEntry>();
  return <>
    {!customerId && <FiltersBar search={result.search} placeholder="客户名称、编号或操作内容">
      <label>操作人<input className="pd-input" name="operator" maxLength={100} /></label>
      <label>来源<select className="pd-select" name="source"><option value="">全部来源</option><option value="MOBILE">移动端</option>
        <option value="WEB">管理端</option><option value="SYSTEM">系统同步</option></select></label>
      <label>开始日期<input className="pd-input" type="date" name="from" /></label>
      <label>结束日期<input className="pd-input" type="date" name="to" /></label>
    </FiltersBar>}
    {mixed && <p className="pd-hint">当前接口按全部操作分页。这里只显示本页的负责人变更，页数和总数包含其他操作。</p>}
    <Records result={result} headers={['客户 / 操作时间', '操作人 / 来源', '操作内容', '详情']} empty={mixed ? '本页没有负责人变更' : ownersOnly ? '暂无负责人变更记录' : '暂无客户操作记录'} row={item => [
      <div className="pd-member-copy"><b>{customerName || item.customerName}</b><small>{formatCrmTime(item.createdAt)}</small></div>,
      <div className="pd-member-copy"><b>{item.operatorName || '—'}</b><small>{sources[item.source] ?? item.source}</small></div>,
      <div className="pd-member-copy"><b>{actions[item.action] ?? item.action}</b><small>{item.summary}</small></div>,
      <button className="pd-btn text" onClick={() => setEntry(item)}>查看变更</button>,
    ]} />
    {entry && <Modal title="客户操作详情" onClose={() => setEntry(undefined)}>
      <Facts values={{ 客户: customerName || entry.customerName, 客户编号: customerId || entry.customerId, 操作时间: formatCrmTime(entry.createdAt),
        操作人: entry.operatorName, 操作来源: sources[entry.source] ?? entry.source, 操作: actions[entry.action] ?? entry.action, 内容: entry.summary }} />
      {entry.changes?.length ? <div className="pd-scroll-x"><table className="pd-table pd-directory-table pd-crm-compact-table">
        <thead><tr><th>字段</th><th>变更前</th><th>变更后</th></tr></thead><tbody>
          {entry.changes.map((change, i) => <tr key={i}><td>{change.field}</td><td>{change.before ?? '—'}</td><td>{change.after ?? '—'}</td></tr>)}
        </tbody></table></div> : <p className="pd-hint">后端未提供逐字段变更记录。</p>}
    </Modal>}
  </>;
}
