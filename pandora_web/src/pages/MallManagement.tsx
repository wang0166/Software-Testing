import { useState, type ReactNode } from 'react';
import { Navigate, useSearchParams } from 'react-router-dom';
import { crm } from '../api/crm';
import { directory, type Candidate, type MallOrder } from '../api/directory';
import { Modal, useToast } from '../components/ui';
import { isMock } from '../api/http';
import { formatCrmTime, formatFen, templateText, TemplateText } from './CrmView';
import { Candidates, Editor, Facts, FiltersBar, Records, provided, useRecords } from './DirectoryView';
import { masked } from './CustomerEditors';
import { DEMO_IMPORT_MESSAGE } from '../api/demoCrm';
import { MallImports } from './MallImports';

export const mallTabs = { orders: '商城订单', import: 'Excel 导入', batches: '导入批次' } as const;

// 订单只展示模板已有的 H–T 列以及 B、D 列；接口未返回的字段不展示，名称缺失时不用内部编号回退。
function orderUserName(order: MallOrder) {
  const name = order.userName ?? order.memberName;
  return name && name !== order.memberId ? name : null;
}
function orderFacts(order: MallOrder, customerLabel?: string, showCustomer = true): Record<string, ReactNode> {
  const name = orderUserName(order);
  const hasName = provided(order, 'userName') || !!name;
  return {
    订单编号: order.orderNumber,
    ...(hasName ? { 用户名称: templateText(name) } : {}),
    ...(provided(order, 'memberNote') ? { 会员备注: <TemplateText value={order.memberNote} /> } : {}),
    ...(provided(order, 'recipientName') ? { 收货人: templateText(order.recipientName) } : {}),
    ...(provided(order, 'recipientPhone') ? { 手机号: masked(order.recipientPhone) } : {}),
    ...(provided(order, 'recipientAddress') ? { 收货地址: masked(order.recipientAddress) } : {}),
    ...(provided(order, 'transactionNumber') ? { 交易单号: templateText(order.transactionNumber) } : {}),
    ...(provided(order, 'courierCompany') ? { 快递公司: templateText(order.courierCompany) } : {}),
    ...(provided(order, 'trackingNumber') ? { 快递单号: templateText(order.trackingNumber) } : {}),
    商品信息: order.productSummary,
    订单金额: formatFen(order.amountFen),
    ...(provided(order, 'paidAmountFen') ? { 实付金额: order.paidAmountFen == null ? '—' : formatFen(order.paidAmountFen) } : {}),
    订单状态: templateText(order.status),
    下单时间: formatCrmTime(order.orderedAt),
    ...(provided(order, 'paymentStatus') ? { 支付状态: templateText(order.paymentStatus) } : {}),
    ...(showCustomer ? { 关联客户: customerLabel || order.customerName || '未关联' } : {}),
    ...(order.batchId ? { 导入批次: order.batchId } : {}),
  };
}

export function LegacyImport() {
  const [params] = useSearchParams();
  const batch = params.get('batch');
  return <Navigate replace to={'/customers?tab=import' + (batch ? '&batch=' + encodeURIComponent(batch) : '')} />;
}
// 原商城管理页面并入客户管理，由客户管理页的标签切换和查询参数驱动。
export function MallPanel({ active }: { active: string }) {
  const [, setParams] = useSearchParams();
  return <>
    {active === 'orders' && <section className="pd-card"><Orders /></section>}
    {active === 'import' && <MallImports />}
    {active === 'batches' && <Batches open={batch => setParams({ tab: 'import', batch })} />}
  </>;
}

function Batches({ open }: { open: (id: string) => void }) {
  const demo = isMock();
  const result = useRecords((filters, page) => crm.batches(filters.keyword ?? '', page));
  return <section className="pd-card">
    <FiltersBar search={result.search} placeholder="文件名或批次编号" />
    {demo && <p className="pd-notice" role="status">当前为演示模式示例批次，并非实际上传解析结果，仅供查看。{DEMO_IMPORT_MESSAGE}</p>}
    <Records result={result} headers={['文件 / 批次编号', '状态', '订单行数', '已导入', '重复 / 异常 / 待关联', '操作']} empty="暂无导入批次" row={item => [
      <div className="pd-member-copy"><b>{item.fileName}</b><small>{item.id}</small></div>,
      item.status === 'PREVIEW' ? '待确认' : '已提交', item.total, item.imported,
      [item.duplicate, item.invalid, item.unmatched].join(' / '),
      <button className="pd-btn text" onClick={() => open(item.id)}>{item.status === 'PREVIEW' ? '继续核对' : '查看结果'}</button>,
    ]} />
  </section>;
}

function LinkFilter() {
  return <label>关联状态<select className="pd-select" name="linked"><option value="">全部状态</option>
    <option value="true">已关联</option><option value="false">未关联</option></select></label>;
}

export function Orders({ customerId, customerName }: { customerId?: string; customerName?: string }) {
  const result = useRecords((filters, page) => directory.orders(filters, page, customerId));
  const [order, setOrder] = useState<MallOrder>();
  const [match, setMatch] = useState<MallOrder>();
  const items = result.data?.items ?? [];
  const showPaid = items.some(item => provided(item, 'paidAmountFen'));
  return <>
    {!customerId && <FiltersBar search={result.search} placeholder="订单编号、商品信息或用户名称"><LinkFilter /></FiltersBar>}
    <Records result={result} headers={['订单编号 / 商品信息', '用户名称', showPaid ? '订单金额 / 实付金额' : '订单金额', '订单状态 / 下单时间', ...(customerId ? [] : ['关联客户']), '操作']} empty="暂无商城订单" row={item => [
      <div className="pd-member-copy"><b>{item.orderNumber}</b><small>{item.productSummary}</small></div>,
      <div className="pd-member-copy"><b><TemplateText value={orderUserName(item)} /></b></div>,
      <div className="pd-member-copy"><b>{formatFen(item.amountFen)}</b>{provided(item, 'paidAmountFen') && <small>{item.paidAmountFen == null ? '实付 —' : '实付 ' + formatFen(item.paidAmountFen)}</small>}</div>,
      <div className="pd-member-copy"><b>{templateText(item.status)}</b><small>{formatCrmTime(item.orderedAt)}</small></div>,
      ...(customerId ? [] : [customerName || item.customerName || '未关联']),
      <div className="pd-actions"><button className="pd-btn text" onClick={() => setOrder(item)}>详情</button>
        {!item.customerId && <button className="pd-btn text" onClick={() => setMatch(item)}>关联客户</button>}</div>,
    ]} />
    {order && <Modal title="商城订单详情" onClose={() => setOrder(undefined)}>
      <Facts values={orderFacts(order, customerName, !customerId)} />
    </Modal>}
    {match && <MatchCustomer order={match} close={() => setMatch(undefined)} saved={result.reload} />}
  </>;
}

function MatchCustomer({ order, close, saved }: {
  order: MallOrder; close: () => void; saved: () => void;
}) {
  const [choice, setChoice] = useState<Candidate>();
  const toast = useToast();
  const load = async (keyword: string, page: number) => {
    const result = await directory.orderCandidates(order.id, keyword, page);
    return { ...result, items: result.items.map(item => ({ id: item.id, label: item.label, detail: '' })) };
  };
  return <Editor title="关联客户" close={close} submit="确认关联" save={async () => {
    if (!choice) throw new Error('请选择客户');
    await directory.matchOrder(order.id, choice.id);
    toast.push('ok', '已关联客户'); close(); saved();
  }}>
    <p>将订单 {order.orderNumber} 关联到 <b>{choice ? choice.label : '待选择客户'}</b></p>
    <Candidates load={load} selected={choice ? [choice] : []} choose={setChoice} />
  </Editor>;
}
