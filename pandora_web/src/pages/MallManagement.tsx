import { useState } from 'react';
import { Navigate, useSearchParams } from 'react-router-dom';
import { crm } from '../api/crm';
import { directory, type Candidate, type MallMember, type MallOrder } from '../api/directory';
import { Modal, useToast } from '../components/ui';
import { formatCrmTime, formatFen } from './CrmView';
import { Candidates, Editor, Facts, FiltersBar, Records, Switch, useRecords } from './DirectoryView';
import { masked } from './CustomerEditors';
import { MallImports } from './MallImports';

const tabs = { members: '商城会员', orders: '商城订单', import: 'Excel 导入', batches: '导入批次' };
const statuses: Record<string, string> = { PAID: '已支付', COMPLETED: '已完成', PENDING: '待支付', CANCELLED: '已取消', REFUNDED: '已退款' };
export function LegacyImport() {
  const [params] = useSearchParams();
  const batch = params.get('batch');
  return <Navigate replace to={'/mall?tab=import' + (batch ? '&batch=' + encodeURIComponent(batch) : '')} />;
}
export function MallManagement() {
  const [params, setParams] = useSearchParams();
  const tab = params.get('tab') || 'members';
  const active = Object.hasOwnProperty.call(tabs, tab) ? tab : 'members';
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>商城管理</h2><p>核对会员和订单的客户归属，导入商城 Excel 并回查处理结果。</p></div></div>
    <Switch title="商城功能" labels={tabs} active={active} change={next => {
      const values = new URLSearchParams(params);
      values.set('tab', next); setParams(values);
    }} />
    {active === 'members' && <Members />}
    {active === 'orders' && <section className="pd-card"><Orders /></section>}
    {active === 'import' && <MallImports />}
    {active === 'batches' && <Batches open={batch => setParams({ tab: 'import', batch })} />}
  </div>;
}

function Batches({ open }: { open: (id: string) => void }) {
  const result = useRecords((filters, page) => crm.batches(filters.keyword ?? '', page));
  return <section className="pd-card">
    <FiltersBar search={result.search} placeholder="文件名或批次编号" />
    <Records result={result} headers={['文件 / 批次', '状态', '订单行数', '已导入', '重复 / 异常 / 待关联', '操作']} empty="暂无导入批次" row={item => [
      <div className="pd-member-copy"><b>{item.fileName}</b><small>{item.id}</small></div>,
      item.status === 'PREVIEW' ? '待确认' : '已提交', item.total, item.imported,
      [item.duplicate, item.invalid, item.unmatched].join(' / '),
      <button className="pd-btn text" onClick={() => open(item.id)}>{item.status === 'PREVIEW' ? '继续核对' : '查看结果'}</button>,
    ]} />
  </section>;
}

function Members() {
  const result = useRecords(directory.members);
  const [member, setMember] = useState<MallMember>();
  const [match, setMatch] = useState<MallMember>();
  return <section className="pd-card">
    <FiltersBar search={result.search} placeholder="会员名、会员编号或客户名称"><LinkFilter /></FiltersBar>
    <Records result={result} headers={['会员 / 编号', '会员等级', '联系方式', '关联客户', '操作']} empty="暂无匹配的商城会员" row={item => [
      <div className="pd-member-copy"><b>{item.memberName}</b><small>{item.memberId}</small></div>, item.memberTier, masked(item.maskedContact),
      item.customerName || item.customerId || '未关联',
      <div className="pd-actions"><button className="pd-btn text" onClick={() => setMember(item)}>详情</button>
        {!item.customerId && <button className="pd-btn text" onClick={() => setMatch(item)}>关联客户</button>}</div>,
    ]} />
    {member && <Modal title="商城会员详情" onClose={() => setMember(undefined)}>
      <Facts values={{ 会员名称: member.memberName, 会员编号: member.memberId, 会员等级: member.memberTier,
        联系方式: masked(member.maskedContact), 注册时间: member.registeredAt && formatCrmTime(member.registeredAt),
        关联客户: member.customerName || member.customerId || '未关联', 客户编号: member.customerId }} />
    </Modal>}
    {match && <MatchCustomer member={match} close={() => setMatch(undefined)} saved={result.reload} />}
  </section>;
}

function LinkFilter() {
  return <label>客户关联<select className="pd-select" name="linked"><option value="">全部状态</option>
    <option value="true">已关联</option><option value="false">未关联</option></select></label>;
}

export function Orders({ customerId, customerName }: { customerId?: string; customerName?: string }) {
  const result = useRecords((filters, page) => directory.orders(filters, page, customerId));
  const [order, setOrder] = useState<MallOrder>();
  const [match, setMatch] = useState<MallOrder>();
  return <>
    {!customerId && <FiltersBar search={result.search} placeholder="订单号、商品、会员或客户"><LinkFilter /></FiltersBar>}
    <Records result={result} headers={['订单 / 商品', '客户 / 会员', '订单金额', '状态 / 下单时间', '操作']} empty="暂无商城订单" row={item => [
      <div className="pd-member-copy"><b>{item.orderNumber}</b><small>{item.productSummary}</small></div>,
      <div className="pd-member-copy"><b>{customerName || item.customerName || item.customerId || '未关联'}</b><small>{item.memberName || item.memberId}</small></div>,
      formatFen(item.amountFen),
      <div className="pd-member-copy"><b>{statuses[item.status] ?? item.status}</b><small>{formatCrmTime(item.orderedAt)}</small></div>,
      <div className="pd-actions"><button className="pd-btn text" onClick={() => setOrder(item)}>详情</button>
        {!item.customerId && <button className="pd-btn text" onClick={() => setMatch(item)}>关联客户</button>}</div>,
    ]} />
    {order && <Modal title="商城订单详情" onClose={() => setOrder(undefined)}>
      <Facts values={{ 订单编号: order.orderNumber, 商品: order.productSummary, 金额: formatFen(order.amountFen),
        状态: statuses[order.status] ?? order.status, 下单时间: formatCrmTime(order.orderedAt), 支付时间: order.paidAt && formatCrmTime(order.paidAt),
        会员: order.memberName || order.memberId, 关联客户: customerName || order.customerName || order.customerId || '未关联',
        客户编号: order.customerId, 导入批次: order.batchId }} />
    </Modal>}
    {match && <MatchCustomer order={match} close={() => setMatch(undefined)} saved={result.reload} />}
  </>;
}

function MatchCustomer({ member, order, close, saved }: {
  member?: MallMember; order?: MallOrder; close: () => void; saved: () => void;
}) {
  const [choice, setChoice] = useState<Candidate>();
  const toast = useToast();
  const load = async (keyword: string, page: number) => {
    if (order) return directory.orderCandidates(order.id, keyword, page);
    const result = await directory.customers({ keyword }, page);
    return { ...result, items: result.items.map(item => ({ id: item.id, label: item.name, detail: item.business })) };
  };
  return <Editor title="关联客户" close={close} submit="确认关联" save={async () => {
    if (!choice) throw new Error('请选择客户');
    if (order) await directory.matchOrder(order.id, choice.id);
    else if (member) {
      const candidates = await directory.candidates(choice.id, 'MALL', member.memberId, 1);
      if (!candidates.items.some(item => item.id === member.memberId)) throw new Error('该客户的已核验候选中没有此会员，请从客户档案核对归属');
      await directory.link(choice.id, 'MALL', member.memberId);
    }
    toast.push('ok', '已关联客户'); close(); saved();
  }}>
    <p>将{member ? '会员 ' + member.memberName + '（' + member.memberId + '）' : '订单 ' + order?.orderNumber}关联到
      <b>{choice ? choice.label + '（' + choice.id + '）' : '待选择客户'}</b></p>
    <Candidates load={load} selected={choice ? [choice] : []} choose={setChoice} />
  </Editor>;
}
