import { useRef, useState } from 'react';
import { crm, BENEFIT_STATUSES, type Benefit, type BenefitInput, type BenefitStatus, type Customer } from '../api/crm';
import { ApiError } from '../api/http';
import { Empty, Modal, Skeleton, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { CrmPages, CrmProblem, CrmState, errorMessage, formatCrmTime } from './CrmView';

export function Benefits() {
  const [customer, setCustomer] = useState<Customer | null>(null);
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>会员权益管理</h2><p>先选择客户，再维护权益次数和履约状态。</p></div></div>
    <BenefitsPanel customer={customer} onPickCustomer={setCustomer} />
  </div>;
}

export function BenefitsPanel({ customer, onPickCustomer }: { customer: Customer | null; onPickCustomer?: (customer: Customer | null) => void }) {
  if (!customer) return <CustomerPicker onPick={onPickCustomer ?? (() => {})} />;
  return <BenefitDetail customer={customer} onPickCustomer={onPickCustomer} />;
}

function CustomerPicker({ onPick }: { onPick: (customer: Customer | null) => void }) {
  const [keyword, setKeyword] = useState('');
  const [applied, setApplied] = useState('');
  const [page, setPage] = useState(1);
  const list = useAsync(() => crm.customers({ keyword: applied }, page), [applied, page]);
  return <section className="pd-card">
    <div className="pd-card-head"><h3 className="pd-sub">选择客户</h3></div>
    <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); setPage(1); setApplied(keyword.trim()); }}>
      <label>搜索客户<input className="pd-input" maxLength={80} placeholder="客户名称、编号或备注" value={keyword} onChange={event => setKeyword(event.target.value)} /></label>
      <button className="pd-btn primary" type="submit">查询</button>
    </form>
    {list.loading ? <Skeleton rows={3} /> : list.error ? <CrmState context="客户列表" error={list.error} retry={list.reload} />
      : list.data?.items.length ? <>
        <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
          <thead><tr><th scope="col">客户</th><th scope="col">会员</th><th scope="col">负责人</th><th scope="col">操作</th></tr></thead>
          <tbody>{list.data.items.map(row => <tr key={row.id}>
            <td><div className="pd-member-copy"><b>{row.name}</b><small>{row.maskedContact ?? '联系方式未提供'} · 编号 {row.id}</small></div></td>
            <td><div className="pd-member-copy"><b>{row.memberTier || '—'}</b><small>{row.memberStatus ? row.memberStatus : '状态未提供'}</small></div></td>
            <td>{row.ownerName ?? '未分配'}</td>
            <td><button className="pd-btn text" type="button" onClick={() => onPick(row)}>管理权益</button></td>
          </tr>)}</tbody>
        </table></div>
        <CrmPages page={page} total={list.data.total} onPage={setPage} />
      </> : <Empty title="没有符合条件的客户" hint="可调整关键词，或先在客户管理中建档。" />}
  </section>;
}

function BenefitDetail({ customer, onPickCustomer }: { customer: Customer; onPickCustomer?: (customer: Customer | null) => void }) {
  const [benefitPage, setBenefitPage] = useState(1);
  const [editing, setEditing] = useState<Benefit | 'new' | null>(null);
  const benefits = useAsync(() => crm.benefits(customer.id), [customer.id]);
  const redemptions = useAsync(() => crm.redemptions(customer.id, benefitPage), [customer.id, benefitPage]);
  return <>
    <section className="pd-card">
      <div className="pd-card-head">
        <div><h3 className="pd-sub">权益 · {customer.name}</h3><p className="pd-hint">次数由核销和纠错决定，编辑接口不能直接改已用次数。</p></div>
        <div className="pd-actions">
          {onPickCustomer && <button className="pd-btn" type="button" onClick={() => onPickCustomer(null)}>切换客户</button>}
          <button className="pd-btn primary" type="button" onClick={() => setEditing('new')}>+ 新增权益</button>
        </div>
      </div>
      {benefits.loading ? <Skeleton rows={3} /> : benefits.error ? <CrmState context="会员权益" error={benefits.error} retry={benefits.reload} />
        : benefits.data?.length ? <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
          <thead><tr><th scope="col">权益</th><th scope="col">次数</th><th scope="col">履约状态</th><th scope="col">版本</th><th scope="col">操作</th></tr></thead>
          <tbody>{benefits.data.map(benefit => <tr key={benefit.id}>
            <td><div className="pd-member-copy"><b>{benefit.title}</b><small>编号 {benefit.id}</small></div></td>
            <td><div className="pd-member-copy"><b>剩余 {benefit.total - benefit.used} / {benefit.total}</b><small>已用 {benefit.used} 次</small></div></td>
            <td>{BENEFIT_STATUSES[benefit.serviceStatus]}</td>
            <td>{benefit.version === null ? '未提供' : 'v' + benefit.version}</td>
            <td>{benefit.version === null
              ? <span className="pd-hint">旧记录缺版本，暂不能编辑</span>
              : <button className="pd-btn text" type="button" onClick={() => setEditing(benefit)}>编辑</button>}</td>
          </tr>)}</tbody>
        </table></div> : <Empty title="该客户暂无会员权益" hint="新增权益后，移动端刷新即可看到最新总额和状态。" />}
    </section>
    <section className="pd-card">
      <div className="pd-card-head"><div><h3 className="pd-sub">核销历史</h3><p className="pd-hint">已纠正的流水仍然保留，便于追溯。</p></div>
        <button className="pd-btn" type="button" disabled={redemptions.loading} onClick={redemptions.reload}>刷新</button></div>
      {redemptions.loading ? <Skeleton rows={3} /> : redemptions.error ? <CrmState context="核销历史" error={redemptions.error} retry={redemptions.reload} />
        : redemptions.data?.items.length ? <>
          <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
            <thead><tr><th scope="col">时间</th><th scope="col">权益</th><th scope="col">操作人</th><th scope="col">关联活动</th></tr></thead>
            <tbody>{redemptions.data.items.map(item => <tr key={item.id}>
              <td>{formatCrmTime(item.redeemedAt)}</td>
              <td><div className="pd-member-copy"><b>{item.benefitTitle}</b><small>{item.corrected ? '已纠正' : '正常核销'}{item.note ? ' · ' + item.note : ''}</small></div></td>
              <td>{item.operatorName}</td>
              <td>{item.activityTitle || '—'}</td>
            </tr>)}</tbody>
          </table></div>
          <CrmPages page={benefitPage} total={redemptions.data.total} onPage={setBenefitPage} />
        </> : <Empty title="暂无核销记录" />}
    </section>
    {editing && <BenefitForm customerId={customer.id} benefit={editing === 'new' ? undefined : editing}
      onClose={() => setEditing(null)} onSaved={() => { setEditing(null); benefits.reload(); redemptions.reload(); }} />}
  </>;
}

function BenefitForm({ customerId, benefit, onClose, onSaved }: {
  customerId: string; benefit?: Benefit; onClose: () => void; onSaved: () => void;
}) {
  const [form, setForm] = useState<BenefitInput>({
    title: benefit?.title ?? '', total: benefit?.total ?? 1, serviceStatus: benefit?.serviceStatus ?? 'PENDING',
  });
  const [total, setTotal] = useState(String(benefit?.total ?? 1));
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const pending = useRef(false);
  const toast = useToast();
  const save = async () => {
    if (pending.current) return;
    const count = Number(total);
    if (!Number.isSafeInteger(count) || count < 1) { setError('权益次数需为 1 以上的整数'); return; }
    if (benefit && count < benefit.used) { setError('总次数不能小于已用次数 ' + benefit.used); return; }
    pending.current = true;
    setSaving(true);
    setError('');
    try {
      const input = { ...form, total: count };
      if (benefit) await crm.updateBenefit(customerId, benefit.id, benefit.version!, input);
      else await crm.createBenefit(customerId, input);
      toast.push('ok', benefit ? '权益已更新' : '权益已新增');
      onSaved();
    } catch (failure) {
      setError(errorMessage(failure));
      if (failure instanceof ApiError && failure.httpStatus === 409) onSaved();
    } finally { pending.current = false; setSaving(false); }
  };
  return <Modal title={benefit ? '编辑会员权益' : '新增会员权益'} onClose={() => !saving && onClose()} footer={<div className="pd-actions">
    <button className="pd-btn" type="button" disabled={saving} onClick={onClose}>取消</button>
    <button className="pd-btn primary" type="button" disabled={saving} onClick={save}>{saving ? '保存中…' : '保存权益'}</button>
  </div>}>
    <form className="pd-form" noValidate onSubmit={event => { event.preventDefault(); save(); }}>
      <label>权益名称<input className="pd-input" maxLength={200} required value={form.title} onChange={event => { setForm({ ...form, title: event.target.value }); setError(''); }} /></label>
      <label>总次数<input className="pd-input" type="number" min="1" step="1" required value={total} onChange={event => { setTotal(event.target.value); setError(''); }} /></label>
      {benefit && <p className="pd-hint">已用 {benefit.used} 次，总次数不得小于已用量。</p>}
      <label>履约状态<select className="pd-select" value={form.serviceStatus}
        onChange={event => setForm({ ...form, serviceStatus: event.target.value as BenefitStatus })}>
        {Object.entries(BENEFIT_STATUSES).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
      </select></label>
      {error && <CrmProblem message={error} />}
      {benefit && <p className="pd-field-hint">提交时携带版本 v{benefit.version}；他人已修改会返回冲突并刷新列表。</p>}
    </form>
  </Modal>;
}
