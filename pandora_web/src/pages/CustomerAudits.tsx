import { useEffect, useState } from 'react';
import { crm, AUDIT_FIELDS, AUDIT_SOURCES, type CustomerAuditEntry, type CustomerAuditFilter } from '../api/crm';
import { Empty, Skeleton } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { CrmPages, CrmState, formatCrmTime } from './CrmView';

const EMPTY: CustomerAuditFilter = { keyword: '', operator: '', source: '', from: '', to: '' };

/** 跨授权客户的客户操作审计。旧的日志/任务操作记录仍留在另一个页签。 */
export function CustomerAudits() {
  const [draft, setDraft] = useState<CustomerAuditFilter>(EMPTY);
  const [filter, setFilter] = useState<CustomerAuditFilter>(EMPTY);
  const [page, setPage] = useState(1);
  const [error, setError] = useState('');
  const list = useAsync(() => crm.customerAudits(filter, page), [filter, page]);
  const pages = Math.max(1, Math.ceil((list.data?.total ?? 0) / 20));
  useEffect(() => { if (!list.loading && !list.error && page > pages) setPage(pages); }, [list.loading, list.error, page, pages]);

  const search = () => {
    if (draft.from && draft.to && draft.to < draft.from) { setError('结束日期不得早于开始日期'); return; }
    setError('');
    setPage(1);
    setFilter({ ...draft, keyword: draft.keyword?.trim(), operator: draft.operator?.trim() });
  };
  const field = (key: keyof CustomerAuditFilter) => ({
    value: String(draft[key] ?? ''),
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setDraft({ ...draft, [key]: event.target.value }),
  });

  return <section className="pd-card">
    <div className="pd-card-head"><div><h3 className="pd-sub">客户操作审计</h3>
      <p className="pd-hint">覆盖客户资料、联系人、负责人分工、业务关联和权益维护；按北京时间包含起止两日。</p></div>
      <button className="pd-btn" type="button" disabled={list.loading} onClick={list.reload}>刷新</button></div>
    <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); search(); }}>
      <label>关键词<input className="pd-input" maxLength={80} placeholder="客户名、编号或操作内容" {...field('keyword')} /></label>
      <label>操作人<input className="pd-input" maxLength={80} placeholder="姓名或账号" {...field('operator')} /></label>
      <label>来源<select className="pd-select" {...field('source')}>
        <option value="">全部来源</option>{Object.entries(AUDIT_SOURCES).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
      </select></label>
      <label>开始日期<input className="pd-input" type="date" {...field('from')} /></label>
      <label>结束日期<input className="pd-input" type="date" {...field('to')} /></label>
      <div className="pd-actions"><button className="pd-btn primary" type="submit">查询</button>
        <button className="pd-btn" type="button" onClick={() => { setDraft(EMPTY); setFilter(EMPTY); setPage(1); setError(''); }}>重置</button></div>
    </form>
    {error && <p className="pd-inline-error" role="alert">{error}</p>}
    {list.loading ? <Skeleton rows={5} /> : list.error ? <CrmState context="客户操作审计" error={list.error} retry={list.reload} />
      : list.data?.items.length ? <>
        <AuditTable entries={list.data.items} />
        <CrmPages page={page} total={list.data.total} onPage={setPage} />
      </> : <Empty title="没有匹配的客户操作记录" hint="可调整关键词、操作人或日期范围。" />}
  </section>;
}

function AuditTable({ entries }: { entries: CustomerAuditEntry[] }) {
  return <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
    <thead><tr><th scope="col">客户</th><th scope="col">动作 / 时间</th><th scope="col">操作人 / 来源</th><th scope="col">摘要</th><th scope="col">字段变化</th></tr></thead>
    <tbody>{entries.map(entry => <tr key={entry.id}>
      <td><div className="pd-member-copy"><b>{entry.customerName || '未提供客户名称'}</b><small>编号 {entry.customerId}</small></div></td>
      <td><div className="pd-member-copy"><b>{entry.action}</b><small>{formatCrmTime(entry.createdAt)}</small></div></td>
      <td><div className="pd-member-copy"><b>{entry.operatorName}</b><small>{AUDIT_SOURCES[entry.source as keyof typeof AUDIT_SOURCES] ?? entry.source ?? '来源未提供'}</small></div></td>
      <td>{entry.summary || '未提供摘要'}</td>
      <td>{entry.changes.length ? <ul className="pd-crm-changes">{entry.changes.map((change, index) =>
        <li key={index}>{AUDIT_FIELDS[change.field as keyof typeof AUDIT_FIELDS] ?? change.field}：{change.before ?? '—'} → {change.after ?? '—'}</li>)}</ul>
        : <span className="pd-hint">未提供变更明细</span>}</td>
    </tr>)}</tbody>
  </table></div>;
}
