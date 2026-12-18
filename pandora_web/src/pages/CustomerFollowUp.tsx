import { useState } from 'react';
import { chinaDate, directory, type Reminder } from '../api/directory';
import { Empty } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { Editor, Loaded } from './DirectoryView';
import { CrmPages } from './CrmView';
import { CRM_PAGE_SIZE } from '../api/crm';

export const memberStatuses: Record<string, string> = {
  ACTIVE: '有效会员', EXPIRED: '已过期', INACTIVE: '非会员 / 未激活', DISABLED: '已停用',
};

export function CustomerFilters() {
  const owners = useAsync(directory.ownerOptions);
  return <>
    <label>负责人<select className="pd-select" name="ownerId" disabled={owners.loading || !!owners.error}>
      <option value="">{owners.loading ? '加载中…' : owners.error ? '暂不可用' : '全部负责人'}</option>
      {owners.data?.map(owner => <option key={owner.id} value={owner.id}>{owner.label} · {owner.detail || owner.id}</option>)}
    </select></label>
    <label>会员状态<select className="pd-select" name="memberStatus"><option value="">全部状态</option>
      {Object.entries(memberStatuses).map(([key, value]) => <option key={key} value={key}>{value}</option>)}
    </select></label>
    <label>最近跟进<select className="pd-select" name="follow">
      <option value="">全部跟进时间</option><option value="7">近 7 天</option><option value="30">近 30 天</option>
      <option value="90">近 90 天</option><option value="NONE">从未跟进</option>
    </select></label>
    {owners.error && <div className="pd-actions pd-filter-error" role="alert">负责人筛选暂不可用，{owners.error}
      <button className="pd-btn text" type="button" onClick={owners.reload}>重试</button></div>}
  </>;
}

export function FollowUpForm({ id, close, saved }: { id: string; close: () => void; saved: () => void }) {
  const [form, setForm] = useState(() => ({ title: '', date: chinaDate(new Date()), note: '', nextPlan: '', nextFollowUpDate: '' }));
  return <Editor title="新增跟进" close={close} submit="保存跟进" save={async () => {
    await directory.createFollowUp(id, form);
    saved();
  }}>
    <label>跟进事项<input className="pd-input" maxLength={200} required value={form.title} onChange={event => setForm({ ...form, title: event.target.value })} /></label>
    <label>跟进日期<input className="pd-input" type="date" required value={form.date} onChange={event => setForm({ ...form, date: event.target.value })} /></label>
    <label>沟通内容<textarea className="pd-input" maxLength={2000} rows={3} value={form.note} onChange={event => setForm({ ...form, note: event.target.value })} /></label>
    <label>下次计划<textarea className="pd-input" maxLength={500} rows={2} value={form.nextPlan} onChange={event => setForm({ ...form, nextPlan: event.target.value })} /></label>
    <label>下次跟进日期<input className="pd-input" type="date" value={form.nextFollowUpDate} onChange={event => setForm({ ...form, nextFollowUpDate: event.target.value })} /></label>
  </Editor>;
}

export function FollowUpReminders({ view }: { view: (row: Reminder) => void }) {
  const [days, setDays] = useState(30);
  const buckets = { OVERDUE: '逾期', TODAY: '今日', UPCOMING: '未来 ' + days + ' 天' };
  const reminders = useAsync(() => directory.reminders(new Date(), days), [days]);
  const [bucket, select] = useState<Reminder['bucket'] | ''>('');
  const [page, setPage] = useState(1);
  return <section className="pd-card">
    <div className="pd-card-head"><h3 className="pd-sub">客户跟进提醒</h3>
      <div className="pd-actions">
        <select className="pd-select" aria-label="提醒范围" value={days} onChange={event => { setPage(1); setDays(Number(event.target.value)); }}>
          {[7, 30, 90].map(n => <option key={n} value={n}>未来 {n} 天</option>)}
        </select>
        <button className="pd-btn" onClick={() => { setPage(1); reminders.reload(); }}>刷新提醒</button>
      </div>
    </div>
    <Loaded result={reminders}>{rows => {
      const items = bucket ? rows.filter(row => row.bucket === bucket) : rows;
      return <>
        <div className="pd-reminder-counts" role="group" aria-label="按跟进日期筛选">
          {(['', 'OVERDUE', 'TODAY', 'UPCOMING'] as const).filter(key => key !== 'OVERDUE' || rows.some(r => r.bucket === key) || bucket === key).map(key =>
            <button key={key} type="button" aria-pressed={key === bucket} onClick={() => { select(key); setPage(1); }}>
              {key ? buckets[key] : '全部提醒'}<b>{key ? rows.filter(row => row.bucket === key).length : rows.length}</b>
            </button>)}
        </div>
        {items.length ? <ul className="pd-crm-history">
          {items.slice((page - 1) * CRM_PAGE_SIZE, page * CRM_PAGE_SIZE).map(row => <li key={row.activityId}>
            <div className="pd-entitlement">
              <div><b>{row.customerName} · {row.title}</b><p>{row.nextPlan || '暂无下次计划'}</p>
                <small>负责人　{row.ownerName || '—'}</small></div>
              <span className={'pd-crm-status' + (row.bucket === 'OVERDUE' ? ' rejected' : '')}>{buckets[row.bucket]} · {row.dueDate}</span>
              <button className="pd-btn text" onClick={() => view(row)}>查看跟进</button>
            </div>
          </li>)}
        </ul> : <Empty title="该时段暂无跟进提醒" />}
        <CrmPages page={page} total={items.length} onPage={setPage} />
      </>;
    }}</Loaded>
  </section>;
}
