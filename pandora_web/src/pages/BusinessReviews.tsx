import { useEffect, useRef, useState } from 'react';
import { crm, CRM_ACCESS, CRM_PAGE_SIZE, REVIEW_NOTE_LIMIT, REVIEW_STATUSES, SERVICE_TYPES, type ReviewDecision, type ReviewKind, type ReviewRow, type ReviewStatus, type ReviewType } from '../api/crm';
import { api } from '../api/client';
import { ApiError } from '../api/http';
import { Empty, Modal, Skeleton, useConfirm, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { CrmPages, CrmProblem, errorMessage, formatCrmTime, formatFen, localMonth } from './CrmView';

const initialFilters: { status: ReviewStatus | ''; type: ReviewType | ''; keyword: string } = { status: 'PENDING', type: '', keyword: '' };
const businessLabels: Record<string, string> = {
  VISIT: '企业参访', SALON: '沙龙', TICKET: '票务', MALL: '商城', BANQUET: '私宴', OFFLINE_ORDER: '线下订单',
};
const sourceLabels: Record<string, string> = { APP: '移动端', WEB: 'Web 管理端', SYSTEM: '系统' };

export function ServiceApprovals() {
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>客户服务审批</h2><p>处理权益补发、核销纠错和年卡续期申请。</p></div></div>
    <ReviewQueue kind="service" />
  </div>;
}

export function OfflineOrderFinance() {
  const permissions = api.permissions();
  const canReview = permissions.includes(CRM_ACCESS.finance[0]);
  const canReadRevenue = permissions.includes(CRM_ACCESS.finance[1]);
  const [section, setSection] = useState<'orders' | 'revenue'>(canReview ? 'orders' : 'revenue');
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>线下订单与财务</h2><p>审核线下订单，核对服务端提供的月度营收。</p></div></div>
    {canReview && canReadRevenue && <div role="group" aria-label="线下订单与财务功能" className="pd-crm-switch">
      <button className={'pd-btn' + (section === 'orders' ? ' primary' : '')} aria-pressed={section === 'orders'} onClick={() => setSection('orders')}>订单审核</button>
      <button className={'pd-btn' + (section === 'revenue' ? ' primary' : '')} aria-pressed={section === 'revenue'} onClick={() => setSection('revenue')}>月度营收</button>
    </div>}
    {section === 'orders' && canReview && <ReviewQueue kind="order" />}
    {section === 'revenue' && canReadRevenue && <RevenuePanel />}
  </div>;
}

function ReviewQueue({ kind }: { kind: ReviewKind }) {
  const [draft, setDraft] = useState(initialFilters);
  const [filters, setFilters] = useState(initialFilters);
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<string | null>(null);
  const list = useAsync(() => crm.reviewList(kind, { ...filters, page }), [kind, filters, page]);
  const total = list.data?.total ?? 0;
  useEffect(() => {
    const pages = Math.max(1, Math.ceil(total / CRM_PAGE_SIZE));
    if (!list.loading && !list.error && page > pages) setPage(pages);
  }, [list.loading, list.error, page, total]);
  return <section className="pd-card">
    <div className="pd-card-head"><h3 className="pd-sub">{kind === 'service' ? '申请列表' : '线下订单'}{list.data && !list.error && !list.loading && <span className="pd-count">{total} 条</span>}</h3>
      <button className="pd-btn" type="button" disabled={list.loading} onClick={list.reload}>刷新</button>
    </div>
    <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); setPage(1); setFilters({ ...draft }); }}>
      <label>{kind === 'service' ? '搜索申请' : '搜索订单'}
        <input className="pd-input" value={draft.keyword} maxLength={80} placeholder="客户、编号或标题" onChange={event => setDraft({ ...draft, keyword: event.target.value })} />
      </label>
      {kind === 'service' && <label>申请类型
        <select className="pd-select" value={draft.type} onChange={event => setDraft({ ...draft, type: event.target.value as ReviewType | '' })}>
          <option value="">全部类型</option>{Object.entries(SERVICE_TYPES).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
        </select>
      </label>}
      <label>审核状态
        <select className="pd-select" value={draft.status} onChange={event => setDraft({ ...draft, status: event.target.value as ReviewStatus | '' })}>
          <option value="">全部状态</option>{Object.entries(REVIEW_STATUSES).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
        </select>
      </label>
      <div className="pd-actions"><button className="pd-btn primary" type="submit">查询</button>
        <button className="pd-btn" type="button" onClick={() => { setDraft(initialFilters); setFilters({ ...initialFilters }); setPage(1); }}>重置</button>
      </div>
    </form>
    {list.loading ? <Skeleton rows={4} /> : list.error ? <CrmProblem message={list.error} retry={list.reload} />
      : list.data?.items.length ? <>
        <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
          <thead><tr><th scope="col">{kind === 'service' ? '申请' : '订单'}</th><th scope="col">客户与提交人</th><th scope="col">审核状态</th><th scope="col">提交时间</th></tr></thead>
          <tbody>{list.data.items.map(item => <tr key={item.id}>
            <td><button className="pd-btn text pd-crm-row-action" type="button" onClick={() => setSelected(item.id)}>{item.title}</button>
              <small className="pd-hint">{reviewSubtitle(item)}</small></td>
            <td><div className="pd-member-copy"><b>{item.customerName}</b><small>{item.submitterName}</small></div></td>
            <td><span className={'pd-crm-status ' + item.status.toLowerCase()}>{REVIEW_STATUSES[item.status]}</span></td>
            <td>{formatCrmTime(item.submittedAt)}</td>
          </tr>)}</tbody>
        </table></div>
        <CrmPages page={page} total={total} onPage={setPage} />
      </> : <Empty title="没有符合条件的记录" />}
    {selected && <ReviewDialog key={selected} kind={kind} id={selected} onClose={() => setSelected(null)} onReviewed={list.reload} />}
  </section>;
}

function reviewSubtitle(item: ReviewRow) {
  if (item.type) return SERVICE_TYPES[item.type] + ' · 申请 ' + item.id;
  return item.orderNumber + ' · ' + formatFen(item.amountFen!);
}

function ReviewDialog({ kind, id, onClose, onReviewed }: { kind: ReviewKind; id: string; onClose: () => void; onReviewed: () => void }) {
  const detail = useAsync(() => crm.reviewDetail(kind, id), [kind, id]);
  const [decision, setDecision] = useState<ReviewDecision>('APPROVE');
  const [note, setNote] = useState('');
  const [quantity, setQuantity] = useState('');
  const [benefitName, setBenefitName] = useState('');
  const [validUntil, setValidUntil] = useState('');
  const [error, setError] = useState('');
  const [working, setWorking] = useState(false);
  const [loadingFile, setLoadingFile] = useState('');
  const pending = useRef(false);
  const { confirm } = useConfirm();
  const toast = useToast();
  const item = !detail.loading && !detail.error ? detail.data : null;
  const canReview = item?.status === 'PENDING';

  const review = async () => {
    if (!item || !canReview || pending.current) return;
    if (decision === 'REJECT' && !note.trim()) { setError('请填写驳回理由'); return; }
    const details: { quantity?: number; benefitName?: string; validUntil?: string } = {};
    if (decision === 'APPROVE' && item.type === 'BENEFIT_CONFIG') {
      const count = Number(quantity);
      if (!Number.isSafeInteger(count) || count < 1 || count > 10000) { setError('请填写 1–10000 的权益次数'); return; }
      if (!item.targetId && !benefitName.trim()) { setError('请填写新增权益名称'); return; }
      details.quantity = count;
      if (benefitName.trim()) details.benefitName = benefitName.trim();
    }
    if (decision === 'APPROVE' && item.type === 'TICKET_RENEWAL') {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(validUntil)) { setError('请选择续期后的到期日'); return; }
      details.validUntil = validUntil;
    }
    if (decision === 'APPROVE' && item.type === 'REDEMPTION_REVERSAL' && !note.trim()) {
      setError('请填写核销纠错原因'); return;
    }
    pending.current = true;
    setWorking(true);
    setError('');
    try {
      const label = decision === 'APPROVE' ? '通过' : '驳回';
      if (!await confirm({ title: '确认' + label + '？', desc: item.customerName + ' · ' + item.title, okText: label, danger: decision === 'REJECT' })) return;
      await crm.review(kind, id, item.version, decision, note, details);
      setNote('');
      toast.push('ok', '审核已' + label);
      detail.reload();
      onReviewed();
    } catch (failure) {
      setError(errorMessage(failure));
      if (!(failure instanceof ApiError) || [0, 409].includes(failure.httpStatus)) {
        detail.reload();
        onReviewed();
      }
    } finally { pending.current = false; setWorking(false); }
  };

  const download = async (attachment: { id: string; fileName: string }) => {
    if (pending.current) return;
    pending.current = true;
    setLoadingFile(attachment.id); setError('');
    try {
      const file = await crm.reviewAttachment(kind, id, attachment.id);
      const url = URL.createObjectURL(file);
      const link = document.createElement('a');
      link.href = url;
      link.download = attachment.fileName;
      link.click();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch (failure) { setError(errorMessage(failure)); }
    finally { pending.current = false; setLoadingFile(''); }
  };

  return <Modal title={kind === 'service' ? '客户服务申请详情' : '线下订单详情'} onClose={() => !pending.current && onClose()}
    footer={<div className="pd-actions"><button className="pd-btn" type="button" disabled={working || !!loadingFile} onClick={onClose}>返回列表</button>
      {canReview && <button className={'pd-btn ' + (decision === 'REJECT' ? 'danger' : 'primary')} form="crm-review-form" type="submit" disabled={working || !!loadingFile}>{working ? '处理中…' : decision === 'APPROVE' ? '提交通过' : '提交驳回'}</button>}
    </div>}>
    {detail.loading ? <Skeleton rows={4} /> : detail.error ? <CrmProblem message={detail.error} retry={detail.reload} /> : item && <>
      <dl className="pd-record-details">
        <div><dt>业务</dt><dd>{item.title} · {reviewSubtitle(item)}</dd></div>
        <div><dt>客户</dt><dd>{item.customerName}</dd></div>
        <div><dt>提交人</dt><dd>{item.submitterName} · {formatCrmTime(item.submittedAt)}</dd></div>
        <div><dt>状态</dt><dd>{REVIEW_STATUSES[item.status]}</dd></div>
        <div><dt>原业务记录</dt><dd>{item.targetSummary}</dd></div>
        {item.reason && <div><dt>提交说明</dt><dd>{item.reason}</dd></div>}
      </dl>
      <section className="pd-crm-detail-section"><h3 className="pd-sub">凭证附件</h3>
        {item.attachments.length ? <ul className="pd-crm-history">{item.attachments.map(attachment => <li key={attachment.id}>
          <button className="pd-btn text" type="button" disabled={!!loadingFile || working} onClick={() => download(attachment)}>{loadingFile === attachment.id ? '正在获取…' : '下载 ' + attachment.fileName}</button>
        </li>)}</ul> : <p className="pd-hint">暂无附件。</p>}
      </section>
      <section className="pd-crm-detail-section"><h3 className="pd-sub">修改与审批记录</h3>
        {item.history.length ? <ol className="pd-crm-history">{item.history.map((entry, index) => <li key={index}>
          <strong>{entry.action}</strong> <small>{entry.operatorName} · {formatCrmTime(entry.at)}{entry.source && ' · ' + (sourceLabels[entry.source] ?? entry.source)}</small>{entry.note && <p>{entry.note}</p>}
        </li>)}</ol> : <p className="pd-hint">暂无处理记录。</p>}
      </section>
      {canReview && <form id="crm-review-form" className="pd-form pd-crm-detail-section" noValidate onSubmit={event => { event.preventDefault(); review(); }}>
        <fieldset className="pd-form-section pd-form" disabled={working || !!loadingFile}>
          <legend>审核</legend>
          <label>处理结果<select className="pd-select" value={decision} onChange={event => { setDecision(event.target.value as ReviewDecision); setError(''); }}><option value="APPROVE">通过</option><option value="REJECT">驳回</option></select></label>
          <label>{decision === 'REJECT' ? '驳回理由' : '审核意见（选填）'}
            <textarea className="pd-input" value={note} maxLength={REVIEW_NOTE_LIMIT} required={decision === 'REJECT'} onChange={event => { setNote(event.target.value); setError(''); }} />
          </label>
          {decision === 'APPROVE' && item.type === 'BENEFIT_CONFIG' && <>
            <label>核准权益次数<input className="pd-input" type="number" min="1" max="10000" step="1" value={quantity} onChange={event => { setQuantity(event.target.value); setError(''); }} /></label>
            {!item.targetId && <label>新增权益名称<input className="pd-input" maxLength={200} value={benefitName} onChange={event => { setBenefitName(event.target.value); setError(''); }} /></label>}
          </>}
          {decision === 'APPROVE' && item.type === 'TICKET_RENEWAL' &&
            <label>续期后的到期日<input className="pd-input" type="date" value={validUntil} onChange={event => { setValidUntil(event.target.value); setError(''); }} /></label>}
        </fieldset>
      </form>}
    </>}
    {error && <CrmProblem message={error} />}
  </Modal>;
}

function RevenuePanel() {
  const [month, setMonth] = useState(localMonth);
  const [applied, setApplied] = useState(month);
  const summary = useAsync(() => crm.revenue(applied), [applied]);
  const byBusiness = summary.data ? Object.entries(summary.data.byBusinessFen) : [];
  return <section className="pd-card">
    <div className="pd-card-head"><h3 className="pd-sub">月度营收</h3></div>
    <form className="pd-crm-filters" onSubmit={event => {
      event.preventDefault();
      if (applied === month) summary.reload();
      else setApplied(month);
    }}>
      <label>统计月份<input className="pd-input" type="month" required value={month} onChange={event => setMonth(event.target.value)} /></label>
      <button className="pd-btn primary" type="submit">查询营收</button>
    </form>
    {summary.loading ? <Skeleton rows={3} /> : summary.error ? <CrmProblem message={summary.error} retry={summary.reload} /> : summary.data && <>
      <dl className="pd-crm-metrics">
        <div><dt>统计月份</dt><dd>{summary.data.month}</dd></div>
        <div><dt>营收总额</dt><dd>{formatFen(summary.data.totalAmountFen)}</dd></div>
        <div><dt>计入笔数</dt><dd>{summary.data.orderCount}</dd></div>
      </dl>
      <h4 className="pd-sub">按业务汇总</h4>
      {byBusiness.length ? <div className="pd-scroll-x"><table className="pd-table pd-crm-compact-table">
        <thead><tr><th scope="col">业务类型</th><th scope="col">营收</th></tr></thead>
        <tbody>{byBusiness.map(([kind, value]) => <tr key={kind}><td>{businessLabels[kind] ?? kind}</td><td>{formatFen(value)}</td></tr>)}</tbody>
      </table></div> : <Empty title="所选月份暂无营收记录" />}
    </>}
  </section>;
}
