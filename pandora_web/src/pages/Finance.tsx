import { useState } from 'react';
import { crm } from '../api/crm';
import { Empty, Skeleton } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { CrmProblem, formatFen, localMonth } from './CrmView';

const businessLabels: Record<string, string> = {
  VISIT: '企业参访', SALON: '沙龙', TICKET: '票务', MALL: '商城', BANQUET: '私宴', OFFLINE_ORDER: '线下订单',
  PERFORMANCE: '演出', SERVICE: '客户服务', OTHER: '其他',
};

export function Finance() {
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>营收概览</h2><p>按月查询营收总额、计入笔数和各业务收入。</p></div></div>
    <RevenuePanel />
  </div>;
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
