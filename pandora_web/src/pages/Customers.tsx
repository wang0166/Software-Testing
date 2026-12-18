import { useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import { directory, type Customer, type Reminder, type LinkType } from '../api/directory';
import { Icon } from '../components/Icon';
import { Empty, Modal, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { formatCrmTime } from './CrmView';
import { Facts, FiltersBar, Loaded, Records, Switch, useRecords } from './DirectoryView';
import { Assignment, Contacts, CustomerEditor, masked } from './CustomerEditors';
import { Orders } from './MallManagement';
import { CustomerBenefits, MemberBenefits } from './MemberBenefits';
import { CustomerFilters, FollowUpForm, FollowUpReminders, memberStatuses } from './CustomerFollowUp';
import { AuditList } from './CustomerAudits';

const tabs = { profile: '基本资料', contacts: '联系人', orders: '商城订单', ticket: '演出年卡', benefits: '会员权益', follow: '跟进记录', activities: '业务进度', owners: '负责人变更历史', audit: '操作历史' };
const business: Record<string, string> = { MALL: '商城', TICKET: '票务', PERFORMANCE: '演出', SERVICE: '客户服务', OTHER: '其他', VISIT: '企业参访', SALON: '沙龙', BANQUET: '私宴', OFFLINE_ORDER: '线下订单' };
const statuses: Record<string, string> = { ACTIVE: '有效', EXPIRED: '已过期', PENDING: '待处理', IN_PROGRESS: '进行中', COMPLETED: '已完成', CANCELLED: '已取消', DONE: '已完成', PLANNED: '已计划' };
const category = (value: string) => value === 'PERSON' ? '个人' : '企业';
export function Customers() {
  const [params, setParams] = useSearchParams();
  const tab = params.get('tab');
  const section = tab === 'benefits' || tab === 'reminders' ? tab : 'list';
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>客户管理</h2><p>维护客户档案、跟进计划和会员权益。</p></div></div>
    <Switch title="客户管理功能" active={section} labels={{ list: '客户档案', reminders: '跟进提醒', benefits: '会员权益管理' }}
      change={next => { if (next !== section) setParams(next === 'list' ? {} : { tab: next }); }} />
    {section === 'list' && <CustomerDirectory />}
    {section === 'reminders' && <ReminderList />}
    {section === 'benefits' && <MemberBenefits />}
  </div>;
}

function ReminderList() {
  const [reminder, showReminder] = useState<Reminder>();
  return <>
    <FollowUpReminders view={showReminder} />
    {reminder && <Modal title={reminder.customerName + ' · 跟进记录'} onClose={() => showReminder(undefined)}>
      <FollowUps id={reminder.customerId} />
    </Modal>}
  </>;
}

function CustomerDirectory() {
  const result = useRecords(directory.customers);
  const [current, setCurrent] = useState<Customer>();
  const [editor, setEditor] = useState<'new' | 'edit' | 'OWNER' | LinkType>();
  const toast = useToast();
  const close = () => setEditor(undefined);
  const saved = (value: Customer) => {
    close(); setCurrent(value); result.reload();
    toast.push('ok', '客户档案已保存');
  };
  return <section className="pd-card">
    <div className="pd-card-head">
      <h3 className="pd-sub">客户档案</h3>
      <button className="pd-btn primary" onClick={() => setEditor('new')}><Icon name="plus" />新增客户</button></div>
    <FiltersBar search={({ follow, ...filters }) => {
      if (follow === 'NONE') filters.withoutFollowUp = 'true';
      else if (follow) filters.followedWithinDays = follow;
      result.search(filters);
    }} placeholder="客户名称、编号或备注">
      <label>客户分类<select name="category" className="pd-select"><option value="">全部分类</option><option value="PERSON">个人</option><option value="COMPANY">企业</option></select></label>
      <label>业务类型<input className="pd-input" name="business" placeholder="如商城、票务" maxLength={64} /></label>
      <label>会员等级<input className="pd-input" name="memberTier" placeholder="如金卡会员" maxLength={64} /></label>
      <CustomerFilters />
    </FiltersBar>
    <Records result={result} headers={['客户 / 编号', '分类 / 业务', '会员等级 / 到期日', '负责人 / 最近跟进', '操作']} empty="暂无匹配客户" row={item => [
      <div className="pd-member-copy"><b>{item.name}</b><small>{item.id}</small></div>,
      <div className="pd-member-copy"><b>{category(item.category)}</b><small>{business[item.business] ?? item.business}</small></div>,
      <div className="pd-member-copy"><b>{item.memberTier}</b><small>{item.memberStatus ? memberStatuses[item.memberStatus] + ' · ' : ''}{item.memberExpiresAt || '—'}</small></div>,
      <div className="pd-member-copy"><b>{item.ownerNames?.join('、') || item.ownerName || '未分配'}</b>
        <small>{item.lastFollowUpAt ? item.lastFollowUpAt.slice(0, 10) : item.lastFollowUpAt === undefined ? '未返回跟进日期' : '暂无跟进'}</small></div>,
      <button className="pd-btn text" onClick={() => setCurrent(item)}>查看档案</button>,
    ]} />
    {current && <Profile key={current.id} item={current} close={() => setCurrent(undefined)} open={setEditor} refresh={result.reload} />}
    {(editor === 'new' || editor === 'edit') ? <CustomerEditor current={editor === 'new' ? undefined : current} close={close} saved={saved} />
      : editor && current && <Assignment current={current} type={editor} close={close} saved={saved} />}
  </section>;
}

function Profile({ item, open, close, refresh }: { item: Customer; open: (type: 'edit' | 'OWNER' | LinkType) => void; close: () => void; refresh: () => void }) {
  const [tab, setTab] = useState('profile');
  return <Modal title={item.name + ' · 客户档案'} onClose={close}>
    <Switch title="客户档案" labels={tabs} active={tab} change={setTab} />
    {tab === 'profile' && <>
      <div className="pd-actions">
        <button className="pd-btn" onClick={() => open('edit')}>编辑客户</button>
        <button className="pd-btn" onClick={() => open('OWNER')}>分配负责人</button>
        {!item.linkedMallMemberId && <button className="pd-btn" onClick={() => open('MALL')}>关联商城会员</button>}
        {!item.linkedTicketCardId && <button className="pd-btn" onClick={() => open('TICKET')}>关联演出年卡</button>}
      </div>
      <Facts values={{ 客户编号: item.id, 分类: category(item.category), 业务类型: business[item.business] ?? item.business,
        主负责人: item.ownerName, 协作负责人: item.ownerNames?.slice(1).join('、'), 联系方式: masked(item.maskedContact),
        ...(item.businessCreditCode ? { 统一社会信用代码: masked(item.businessCreditCode) } : {}),
        会员等级: item.memberTier, 会员状态: item.memberStatus && memberStatuses[item.memberStatus], 入会时间: item.memberJoinedAt, 会员到期日: item.memberExpiresAt, 商城会员: item.linkedMallMemberId || '未关联',
        演出年卡: item.linkedTicketCardId || '未关联', 备注: item.remark }} />
    </>}
    {tab === 'contacts' && <Contacts id={item.id} />}
    {tab === 'orders' && <Orders customerId={item.id} customerName={item.name} />}
    {tab === 'ticket' && <Ticket item={item} />}
    {tab === 'benefits' && <CustomerBenefits customer={item} />}
    {tab === 'owners' && <AuditList customerId={item.id} customerName={item.name} ownersOnly />}
    {tab === 'activities' && <Activities id={item.id} />}
    {tab === 'follow' && <FollowUps id={item.id} refresh={refresh} />}
    {tab === 'audit' && <AuditList customerId={item.id} customerName={item.name} />}
  </Modal>;
}

function Ticket({ item }: { item: Customer }) {
  const result = useAsync(() => directory.ticket(item.id, item.linkedTicketCardId), [item.id, item.linkedTicketCardId]);
  const { annualCardLimit: limit, annualCardUsed: used } = item;
  const hasCounts = limit != null && used != null && limit > 0 && used >= 0 && used <= limit;
  const card = result.data;
  return <>
    {!card && hasCounts && <Facts values={{ 使用情况: '已用 ' + used + ' / ' + limit + ' 次，剩余 ' + (limit - used) + ' 次' }} />}
    <Loaded result={result}>{data => <>
      <Facts values={{ 年卡编号: data.cardId, 等级: data.tier, 状态: data.status && (statuses[data.status] ?? data.status),
        有效期: data.validFrom + ' 至 ' + data.validUntil,
        使用情况: '共 ' + data.totalCount + ' 次，已用 ' + data.usedCount + ' 次，剩余 ' + data.remainingCount + ' 次' }} />
      {data.history.length ? <ul className="pd-crm-history">{data.history.map(row => <li key={row.id}>
        <b>{row.eventName}</b><p>{formatCrmTime(row.usedAt)} {row.venue}</p></li>)}</ul> : <Empty title="暂无使用记录" />}
    </>}</Loaded>
    {!card && !result.loading && !result.error && (item.linkedTicketCardId || limit
      ? <p className="pd-hint">年卡关联详情尚未返回</p>
      : <Empty title="尚未关联演出年卡" hint="可在基本资料中选择已核验的年卡。" />)}
  </>;
}

function FollowUps({ id, refresh }: { id: string; refresh?: () => void }) {
  const result = useRecords((filters, page) => directory.followUps(id, filters.keyword ?? '', page));
  const [adding, setAdding] = useState(false);
  const toast = useToast();
  return <>
    {refresh && <button className="pd-btn" type="button" onClick={() => setAdding(true)}>新增跟进</button>}
    {adding && <FollowUpForm id={id} close={() => setAdding(false)} saved={() => {
      setAdding(false); result.setPage(1); result.reload(); refresh?.(); toast.push('ok', '跟进已保存');
    }} />}
    <FiltersBar search={result.search} placeholder="主题、日期、内容或记录人" />
    <Records result={result} headers={['日期 / 记录人', '跟进内容', '状态 / 下次计划']} empty="暂无跟进记录" row={row => [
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
