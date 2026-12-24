import { useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import { directory, type Customer } from '../api/directory';
import { Icon } from '../components/Icon';
import { Empty, Modal, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { formatFen, templateText, TemplateText } from './CrmView';
import { Facts, FiltersBar, Loaded, Records, Switch, provided, useRecords } from './DirectoryView';
import { Assignment, Contacts, CustomerEditor } from './CustomerEditors';
import { MallPanel, Orders, mallTabs } from './MallManagement';
import { CustomerBenefits } from './MemberBenefits';
import { ProfileFooterActions, ProfileFooterProvider } from './ProfileFooter';
import { FollowUpForm } from './CustomerFollowUp';

const tabs = { profile: '基本资料', contacts: '联系人', orders: '商城订单', benefits: '会员权益', follow: '跟进记录', activities: '业务进度' };
const sectionLabels = { list: '客户档案', ...mallTabs };
const business: Record<string, string> = { MALL: '商城', TICKET: '票务', PERFORMANCE: '演出', SERVICE: '客户服务', OTHER: '其他', VISIT: '企业参访', SALON: '沙龙', BANQUET: '私宴', OFFLINE_ORDER: '线下订单' };
const statuses: Record<string, string> = { ACTIVE: '有效', EXPIRED: '已过期', PENDING: '待处理', IN_PROGRESS: '进行中', COMPLETED: '已完成', CANCELLED: '已取消', DONE: '已完成', PLANNED: '已计划' };
export function Customers() {
  const [params, setParams] = useSearchParams();
  const tab = params.get('tab') ?? '';
  const section = Object.prototype.hasOwnProperty.call(sectionLabels, tab) ? tab : 'list';
  const change = (next: string) => {
    if (next === section) return;
    const values = new URLSearchParams(params);
    if (next === 'list') values.delete('tab'); else values.set('tab', next);
    if (next !== 'import') values.delete('batch');
    setParams(values);
  };
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>客户管理</h2><p>维护客户档案、跟进计划和会员权益，核对商城订单与导入批次。</p></div></div>
    <Switch title="客户管理功能" active={section} labels={sectionLabels} change={change} />
    {section === 'list' && <CustomerDirectory />}
    {(section === 'orders' || section === 'import' || section === 'batches') && <MallPanel active={section} />}
  </div>;
}

function CustomerDirectory() {
  const result = useRecords(directory.customers);
  const [current, setCurrent] = useState<Customer>();
  const [editor, setEditor] = useState<'new' | 'edit' | 'MALL'>();
  const toast = useToast();
  const close = () => setEditor(undefined);
  const saved = (value: Customer) => {
    close(); setCurrent(value); result.reload();
    toast.push('ok', '客户档案已保存');
  };
  const items = result.data?.items ?? [];
  const showExpires = items.some(item => provided(item, 'memberExpiresAt'));
  const showUserName = items.some(item => provided(item, 'userName'));
  const headers = ['客户姓名', ...(showUserName ? ['用户名称'] : []), ...(showExpires ? ['会员到期日'] : []), '操作'];
  return <section className="pd-card">
    <div className="pd-card-head">
      <h3 className="pd-sub">客户档案</h3>
      <button className="pd-btn primary" onClick={() => setEditor('new')}><Icon name="plus" />新增客户</button></div>
    <FiltersBar search={result.search} placeholder="客户姓名或用户名称">
      <span className="pd-hint">按客户姓名或用户名称查找；客户姓名用于档案识别与导入匹配，用户名称仅取接口返回的商城字段。</span>
    </FiltersBar>
    <Records result={result} headers={headers} empty="暂无匹配客户" row={item => [
      <div className="pd-member-copy"><b>{item.name}</b></div>,
      ...(showUserName ? [templateText(item.userName)] : []),
      ...(showExpires ? [templateText(item.memberExpiresAt)] : []),
      <button className="pd-btn text" onClick={() => setCurrent(item)}>查看档案</button>,
    ]} />
    {current && <Profile key={current.id} item={current} close={() => setCurrent(undefined)} open={setEditor} refresh={result.reload} />}
    {(editor === 'new' || editor === 'edit') ? <CustomerEditor current={editor === 'new' ? undefined : current} close={close} saved={saved} />
      : editor && current && <Assignment current={current} close={close} saved={saved} />}
  </section>;
}

function Profile({ item, open, close, refresh }: { item: Customer; open: (type: 'edit' | 'MALL') => void; close: () => void; refresh: () => void }) {
  const [tab, setTab] = useState('profile');
  const [footerHost, setFooterHost] = useState<HTMLDivElement | null>(null);
  // 各标签页操作统一放在弹窗底部操作栏，标题栏只保留标题和关闭。
  const footer = tab === 'profile'
    ? <div className="pd-modal-actions">
      {!item.linkedMallMemberId && <button className="pd-btn" type="button" onClick={() => open('MALL')}>关联商城会员</button>}
      <button className="pd-btn primary" type="button" onClick={() => open('edit')}>编辑客户</button>
    </div>
    : (tab === 'contacts' || tab === 'benefits' || tab === 'follow')
      ? <div className="pd-modal-actions" key={tab} ref={setFooterHost} />
      : undefined;
  return <ProfileFooterProvider value={footerHost}>
    <Modal title={item.name + ' · 客户档案'} onClose={close} footer={footer}>
      <Switch title="客户档案" labels={tabs} active={tab} change={setTab} />
      {tab === 'profile' && <>
        {/* 客户姓名取档案 name；用户名称、会员备注等商城字段只在接口实际返回时展示，不互相顶替。 */}
        <Facts values={{
          客户姓名: item.name,
          ...(provided(item, 'userName') ? { 用户名称: templateText(item.userName) } : {}),
          ...(provided(item, 'memberExpiresAt') ? { 会员到期日: templateText(item.memberExpiresAt) } : {}),
          ...(provided(item, 'memberNote') ? { 会员备注: <TemplateText value={item.memberNote} /> } : {}),
          ...(provided(item, 'savedAmountFen') ? { 会员权益已省金额: item.savedAmountFen == null ? '—' : formatFen(item.savedAmountFen) } : {}),
          ...(provided(item, 'activityCount') ? { 活动参与次数: item.activityCount == null ? '—' : item.activityCount } : {}),
          ...(provided(item, 'nonWinningCount') ? { 未中奖次数: item.nonWinningCount == null ? '—' : item.nonWinningCount } : {}) }} />
      </>}
      {tab === 'contacts' && <Contacts id={item.id} />}
      {tab === 'orders' && <Orders customerId={item.id} customerName={item.name} />}
      {tab === 'benefits' && <CustomerBenefits customer={item} />}
      {tab === 'activities' && <Activities id={item.id} />}
      {tab === 'follow' && <FollowUps id={item.id} refresh={refresh} />}
    </Modal>
  </ProfileFooterProvider>;
}

function FollowUps({ id, refresh }: { id: string; refresh?: () => void }) {
  const result = useRecords((filters, page) => directory.followUps(id, filters.keyword ?? '', page));
  const [adding, setAdding] = useState(false);
  const toast = useToast();
  return <>
    <ProfileFooterActions>
      {refresh && <button className="pd-btn primary" type="button" onClick={() => setAdding(true)}>新增跟进</button>}
    </ProfileFooterActions>
    {adding && <FollowUpForm id={id} close={() => setAdding(false)} saved={() => {
      setAdding(false); result.setPage(1); result.reload(); refresh?.(); toast.push('ok', '跟进已保存');
    }} />}
    <FiltersBar search={result.search} placeholder="主题、日期、内容或记录人" />
    <Records result={result} layout="cards" headers={['日期 / 记录人', '跟进内容', '状态 / 下次计划']} empty="暂无跟进记录" row={row => [
      <div className="pd-member-copy"><b>{row.date}</b><small>{row.ownerName}</small></div>,
      <div className="pd-member-copy"><b>{row.title}</b><small>{row.note}</small></div>,
      <div className="pd-member-copy"><b>{statuses[row.status] ?? row.status}</b><small>{row.nextFollowUpDate} {row.nextPlan}</small></div>,
    ]} />
  </>;
}

function Activities({ id }: { id: string }) {
  const result = useAsync(() => directory.activities(id), [id]);
  return <Loaded result={result}>{items => {
    const records = items.filter(row => row.kind !== 'FOLLOW_UP');
    return records.length ? <ul className="pd-crm-history">{records.map(row => <li key={row.id}>
      <b>{row.title}</b> · {statuses[row.status] ?? row.status}
      <p><small>{row.date} · {row.ownerName} · {business[row.kind] ?? row.kind}</small></p>
      {row.participantNames?.length ? <p>参与人　{row.participantNames.join('、')}</p> : null}
      <p>{row.note}</p>
    </li>)}</ul> : <Empty title="暂无业务记录" />;
  }}</Loaded>;
}
