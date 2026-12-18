import { useRef, useState } from 'react';
import { useSearchParams, Navigate } from 'react-router-dom';
import { crm, type Candidate, type MallOrder, type MallMember } from '../api/crm';
import { ApiError } from '../api/http';
import { Empty, Modal, Skeleton, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { CrmPages, CrmProblem, CrmState, errorMessage, formatCrmTime, formatFen } from './CrmView';
import { ImportTab } from './MallImports';

type MallTab = 'members' | 'orders' | 'import' | 'batches';
const TABS: { key: MallTab; label: string }[] = [
  { key: 'members', label: '商城会员' }, { key: 'orders', label: '商城订单' }, { key: 'import', label: 'Excel 导入' }, { key: 'batches', label: '导入批次' },
];
const IMPORT_BATCH_STATUSES: Record<string, string> = { PREVIEW: '预览中', COMMITTED: '已提交' };

export function LegacyMallImports() {
  const [query] = useSearchParams();
  const batch = query.get('batch');
  return <Navigate to={'/mall?tab=import' + (batch ? '&batch=' + encodeURIComponent(batch) : '')} replace />;
}

export function Mall() {
  const [query, setQuery] = useSearchParams();
  const tab = (TABS.some(item => item.key === query.get('tab')) ? query.get('tab') : 'members') as MallTab;
  const batch = query.get('batch') ?? '';
  const go = (next: { tab: MallTab; batch?: string }) => {
    const params: Record<string, string> = { tab: next.tab };
    if (next.batch) params.batch = next.batch;
    setQuery(params);
  };
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>商城管理</h2><p>核对会员和订单的客户归属，导入商城 Excel 并回查处理结果。</p></div></div>
    <div className="pd-crm-switch pd-crm-tabs" role="tablist" aria-label="商城管理页签">
      {TABS.map(item => <button key={item.key} type="button" role="tab" aria-selected={tab === item.key}
        className={'pd-btn' + (tab === item.key ? ' primary' : '')} onClick={() => go({ tab: item.key })}>{item.label}</button>)}
    </div>
    {tab === 'members' && <MembersTab />}
    {tab === 'orders' && <OrdersTab />}
    {tab === 'import' && <ImportTab batchId={batch} onOpenBatch={id => go({ tab: 'import', batch: id })} />}
    {tab === 'batches' && <BatchesTab onOpenBatch={id => go({ tab: 'import', batch: id })} />}
  </div>;
}

function LinkedFilter({ value, onChange }: { value: '' | 'true' | 'false'; onChange: (value: '' | 'true' | 'false') => void }) {
  return <label>关联状态<select className="pd-select" value={value} onChange={event => onChange(event.target.value as '' | 'true' | 'false')}>
    <option value="">全部</option><option value="true">已关联客户</option><option value="false">未关联客户</option>
  </select></label>;
}

function MembersTab() {
  const [keyword, setKeyword] = useState('');
  const [applied, setApplied] = useState('');
  const [linked, setLinked] = useState<'' | 'true' | 'false'>('');
  const [page, setPage] = useState(1);
  const list = useAsync(() => crm.mallMembers({ keyword: applied, linked }, page), [applied, linked, page]);
  return <section className="pd-card">
    <div className="pd-card-head"><div><h3 className="pd-sub">商城会员</h3><p className="pd-hint">支持按会员名、会员编号和客户名检索。</p></div></div>
    <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); setPage(1); setApplied(keyword.trim()); }}>
      <label>关键词<input className="pd-input" maxLength={80} placeholder="会员名、会员编号或客户名称" value={keyword} onChange={event => setKeyword(event.target.value)} /></label>
      <LinkedFilter value={linked} onChange={value => { setLinked(value); setPage(1); }} />
      <div className="pd-actions"><button className="pd-btn primary" type="submit">查询</button>
        <button className="pd-btn" type="button" onClick={() => { setKeyword(''); setApplied(''); setLinked(''); setPage(1); }}>重置</button></div>
    </form>
    {list.loading ? <Skeleton rows={4} /> : list.error ? <CrmState context="商城会员" error={list.error} retry={list.reload} />
      : list.data?.items.length ? <>
        <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
          <thead><tr><th scope="col">会员</th><th scope="col">等级 / 注册</th><th scope="col">联系方式</th><th scope="col">关联客户</th></tr></thead>
          <tbody>{list.data.items.map((row: MallMember) => <tr key={row.memberId}>
            <td><div className="pd-member-copy"><b>{row.memberName}</b><small>会员编号 {row.memberId}</small></div></td>
            <td><div className="pd-member-copy"><b>{row.memberTier || '—'}</b><small>{row.registeredAt ? formatCrmTime(row.registeredAt) : '注册时间未提供'}</small></div></td>
            <td>{row.maskedContact || '未授权'}</td>
            <td>{row.customerName ? <div className="pd-member-copy"><b>{row.customerName}</b><small>编号 {row.customerId}</small></div> : <span className="pd-hint">未关联</span>}</td>
          </tr>)}</tbody>
        </table></div>
        <CrmPages page={page} total={list.data.total} onPage={setPage} />
      </> : <Empty title="没有符合条件的商城会员" />}
  </section>;
}

function OrdersTab() {
  const [keyword, setKeyword] = useState('');
  const [applied, setApplied] = useState('');
  const [linked, setLinked] = useState<'' | 'true' | 'false'>('');
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<MallOrder | null>(null);
  const list = useAsync(() => crm.mallOrders({ keyword: applied, linked }, page), [applied, linked, page]);
  return <section className="pd-card">
    <div className="pd-card-head"><div><h3 className="pd-sub">商城订单</h3><p className="pd-hint">确认归属只影响这一笔订单，不会自动绑定整个会员。</p></div>
      <button className="pd-btn" type="button" disabled={list.loading} onClick={list.reload}>刷新</button></div>
    <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); setPage(1); setApplied(keyword.trim()); }}>
      <label>关键词<input className="pd-input" maxLength={80} placeholder="订单号、商品、会员或客户" value={keyword} onChange={event => setKeyword(event.target.value)} /></label>
      <LinkedFilter value={linked} onChange={value => { setLinked(value); setPage(1); }} />
      <div className="pd-actions"><button className="pd-btn primary" type="submit">查询</button>
        <button className="pd-btn" type="button" onClick={() => { setKeyword(''); setApplied(''); setLinked(''); setPage(1); }}>重置</button></div>
    </form>
    {list.loading ? <Skeleton rows={4} /> : list.error ? <CrmState context="商城订单" error={list.error} retry={list.reload} />
      : list.data?.items.length ? <>
        <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
          <thead><tr><th scope="col">订单</th><th scope="col">金额</th><th scope="col">会员</th><th scope="col">客户归属</th><th scope="col">下单时间</th></tr></thead>
          <tbody>{list.data.items.map(order => <tr key={order.id}>
            <td><div className="pd-member-copy"><b>{order.orderNumber}</b><small>{order.productSummary || '未提供商品信息'}</small></div></td>
            <td><div className="pd-member-copy"><b>{formatFen(order.amountFen)}</b><small>{order.status || '状态未提供'}</small></div></td>
            <td><div className="pd-member-copy"><b>{order.memberName || '—'}</b><small>{order.memberId ? '会员 ' + order.memberId : '无会员编号'}</small></div></td>
            <td>{order.customerName ? <div className="pd-member-copy"><b>{order.customerName}</b><small>编号 {order.customerId}</small></div>
              : <><span className="pd-hint">未关联</span><button className="pd-btn text" type="button" onClick={() => setSelected(order)}>关联客户</button></>}</td>
            <td>{formatCrmTime(order.orderedAt)}</td>
          </tr>)}</tbody>
        </table></div>
        <CrmPages page={page} total={list.data.total} onPage={setPage} />
      </> : <Empty title="没有符合条件的商城订单" />}
    {selected && <MatchOrderCustomer order={selected} onClose={() => setSelected(null)}
      onLinked={() => { setSelected(null); list.reload(); }} onConflict={() => { setSelected(null); list.reload(); }} />}
  </section>;
}

function MatchOrderCustomer({ order, onClose, onLinked, onConflict }: { order: MallOrder; onClose: () => void; onLinked: () => void; onConflict: () => void }) {
  const [keyword, setKeyword] = useState('');
  const [applied, setApplied] = useState('');
  const [page, setPage] = useState(1);
  const [picked, setPicked] = useState('');
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const pending = useRef(false);
  const toast = useToast();
  const candidates = useAsync(() => crm.mallOrderCandidates(order.id, applied, page), [order.id, applied, page]);
  const canLink = picked && !candidates.loading && !candidates.error && candidates.data?.items.some(item => item.id === picked);
  const link = async () => {
    if (!canLink || pending.current) return;
    pending.current = true;
    setSaving(true);
    setError('');
    try { await crm.linkMallOrder(order.id, picked); toast.push('ok', '订单已关联客户'); onLinked(); }
    catch (failure) {
      setError(errorMessage(failure));
      if (!(failure instanceof ApiError) || [0, 409].includes(failure.httpStatus)) onConflict();
    } finally { pending.current = false; setSaving(false); }
  };
  return <Modal title="关联订单客户" onClose={() => !pending.current && onClose()} footer={<div className="pd-actions">
    <button className="pd-btn" type="button" disabled={saving} onClick={onClose}>取消</button>
    <button className="pd-btn primary" type="button" disabled={!canLink || saving} onClick={link}>{saving ? '关联中…' : '确认关联'}</button>
  </div>}>
    <p className="pd-hint">订单 {order.orderNumber} · {order.memberName || '无会员名称'}</p>
    <form className="pd-crm-filters" onSubmit={event => {
      event.preventDefault(); setPicked('');
      if (keyword.trim() === applied && page === 1) candidates.reload();
      else { setApplied(keyword.trim()); setPage(1); }
    }}>
      <label>搜索候选客户<input className="pd-input" maxLength={80} value={keyword} disabled={saving} onChange={event => setKeyword(event.target.value)} /></label>
      <button className="pd-btn" type="submit" disabled={saving}>查询候选</button>
    </form>
    {candidates.loading ? <Skeleton rows={3} /> : candidates.error ? <CrmState context="候选客户" error={candidates.error} retry={candidates.reload} />
      : candidates.data?.items.length ? <>
        <fieldset className="pd-form-section pd-crm-candidates" disabled={saving}><legend>选择一位客户</legend>
          {candidates.data.items.map((candidate: Candidate) => <label key={candidate.id}>
            <input type="radio" name="mall-order-customer" checked={picked === candidate.id} onChange={() => setPicked(candidate.id)} />
            <span>{candidate.label}<small>{candidate.detail}</small></span>
          </label>)}
        </fieldset>
        {!saving && <CrmPages page={page} total={candidates.data.total} onPage={value => { setPicked(''); setPage(value); }} />}
      </> : <Empty title="没有可关联客户" hint="可先按客户名或编号搜索，或到客户管理建档。" />}
    {error && <CrmProblem message={error} />}
  </Modal>;
}

function BatchesTab({ onOpenBatch }: { onOpenBatch: (batchId: string) => void }) {
  const [keyword, setKeyword] = useState('');
  const [applied, setApplied] = useState('');
  const [page, setPage] = useState(1);
  const list = useAsync(() => crm.importBatches(applied, page), [applied, page]);
  return <section className="pd-card">
    <div className="pd-card-head"><div><h3 className="pd-sub">导入批次</h3><p className="pd-hint">按文件名或批次号查找，最新优先。预览批次可继续核对，已提交可回查。</p></div>
      <button className="pd-btn" type="button" disabled={list.loading} onClick={list.reload}>刷新</button></div>
    <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); setPage(1); setApplied(keyword.trim()); }}>
      <label>关键词<input className="pd-input" maxLength={80} placeholder="文件名或批次号" value={keyword} onChange={event => setKeyword(event.target.value)} /></label>
      <button className="pd-btn primary" type="submit">查询</button>
    </form>
    {list.loading ? <Skeleton rows={4} /> : list.error ? <CrmState context="导入批次" error={list.error} retry={list.reload} />
      : list.data?.items.length ? <>
        <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
          <thead><tr><th scope="col">文件 / 批次</th><th scope="col">状态</th><th scope="col">订单行</th><th scope="col">结果</th><th scope="col">操作</th></tr></thead>
          <tbody>{list.data.items.map(batch => <tr key={batch.id}>
            <td><div className="pd-member-copy"><b>{batch.fileName}</b><small>批次 {batch.id} · v{batch.version}</small></div></td>
            <td>{IMPORT_BATCH_STATUSES[batch.status] ?? batch.status}</td>
            <td>{batch.total}</td>
            <td><div className="pd-member-copy"><b>{batch.status === 'COMMITTED' ? '已导入 ' + batch.imported : '可导入 ' + batch.ready}</b>
              <small>重复 {batch.duplicate} · 异常 {batch.invalid} · 待关联 {batch.unmatched}</small></div></td>
            <td><button className="pd-btn text" type="button" onClick={() => onOpenBatch(batch.id)}>{batch.status === 'COMMITTED' ? '回查批次' : '继续核对'}</button></td>
          </tr>)}</tbody>
        </table></div>
        <CrmPages page={page} total={list.data.total} onPage={setPage} />
      </> : <Empty title="没有导入批次" hint="到 Excel 导入页签上传商城订单文件。" />}
  </section>;
}
