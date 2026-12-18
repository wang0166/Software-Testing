import { useState } from 'react';
import { benefitStatuses, directory, type Benefit, type Customer } from '../api/directory';
import { ApiError } from '../api/http';
import { Empty, Modal, useToast } from '../components/ui';
import { Icon } from '../components/Icon';
import { useAsync } from '../hooks/hooks';
import { Editor, FiltersBar, Loaded, Records, Switch, useRecords } from './DirectoryView';
import { formatCrmTime } from './CrmView';

export function MemberBenefits() {
  const customers = useRecords(directory.customers);
  const [selected, select] = useState<Customer>();
  return <>
    <section className="pd-card">
      <p className="pd-hint">选择客户，配置权益次数、更新履约状态或查阅核销历史。</p>
      <FiltersBar search={customers.search} placeholder="客户名称或编号">
        <label>会员等级<input className="pd-input" name="memberTier" maxLength={64} placeholder="如金卡会员" /></label>
      </FiltersBar>
      <Records result={customers} headers={['客户 / 编号', '会员等级', '会员到期日', '负责人', '操作']} empty="暂无匹配客户" row={item => [
        <div className="pd-member-copy"><b>{item.name}</b><small>{item.id}</small></div>,
        item.memberTier, item.memberExpiresAt || '—', item.ownerNames?.join('、') || item.ownerName,
        <button className="pd-btn text" onClick={() => select(item)}>管理权益</button>,
      ]} />
    </section>
    {selected && <Modal title={selected.name + ' · 会员权益（' + selected.id + '）'} onClose={() => select(undefined)}>
      <CustomerBenefits customer={selected} />
    </Modal>}
  </>;
}

export function CustomerBenefits({ customer }: { customer: Customer }) {
  const [tab, setTab] = useState('benefits');
  return <>
    <Switch title="会员权益功能" labels={{ benefits: '权益与履约', history: '核销历史' }} active={tab} change={setTab} />
    {tab === 'benefits' ? <Entitlements customer={customer} /> : <Redemptions id={customer.id} />}
  </>;
}

function Entitlements({ customer }: { customer: Customer }) {
  const list = useAsync(() => directory.benefits(customer.id), [customer.id]);
  const [editing, edit] = useState<Benefit | 'new'>();
  const toast = useToast();
  return <Loaded result={list}>{items => <>
    <div className="pd-card-head">
      <h3 className="pd-sub">会员权益 <span className="pd-count">{items.length} 项</span></h3>
      <div className="pd-actions">
        <button className="pd-btn" onClick={list.reload}>刷新</button>
        <button className="pd-btn primary" onClick={() => edit('new')}><Icon name="plus" />新增权益</button>
      </div>
    </div>
    {items.some(item => item.version === undefined) && <p className="pd-hint">部分权益缺少版本号，后端补齐版本后可编辑。</p>}
    {items.length ? <ul className="pd-crm-history">{items.map(item => <li key={item.id}>
      <div className="pd-entitlement">
        <div><b>{item.title}</b><p>已用 {item.used} / {item.total} 次　剩余 {item.total - item.used} 次</p></div>
        <span className={'pd-crm-status' + (item.serviceStatus === 'COMPLETED' ? ' approved' : '')}>{benefitStatuses[item.serviceStatus]}</span>
        <button className="pd-btn text" disabled={item.version === undefined} onClick={() => edit(item)}>编辑权益</button>
      </div>
    </li>)}</ul> : <Empty title="暂无会员权益" hint="可为此客户新增权益和履约计划。" />}
    {editing && <BenefitEditor customer={customer} current={editing === 'new' ? undefined : editing}
      close={() => edit(undefined)} done={conflict => {
        edit(undefined); list.reload();
        if (conflict) toast.push('err', '权益已变化，正在重新加载，请核对后再修改');
        else toast.push('ok', '已保存会员权益');
      }} />}
  </>}</Loaded>;
}

function BenefitEditor({ customer, current, close, done }: {
  customer: Customer; current?: Benefit; close: () => void; done: (conflict: boolean) => void;
}) {
  const [title, setTitle] = useState(current?.title ?? '');
  const [total, setTotal] = useState(String(current?.total ?? 1));
  const [status, setStatus] = useState(current?.serviceStatus ?? 'PENDING');
  const used = current?.used ?? 0;
  return <Editor title={(current ? '编辑权益' : '新增权益') + ' · ' + customer.name} close={close} submit="保存权益" save={async () => {
    try {
      await directory.saveBenefit(customer.id, { title, total: Number(total), serviceStatus: status }, current);
      done(false);
    } catch (error) {
      if (error instanceof ApiError && (error.httpStatus === 409 || error.code === 40901)) done(true);
      else throw error;
    }
  }}>
    <label>权益名称<input className="pd-input" required maxLength={200} value={title} onChange={event => setTitle(event.target.value)} /></label>
    <div className="pd-directory-grid">
      <label>总次数<input type="number" className="pd-input" required min={Math.max(1, used)} max={2147483647} step={1}
        value={total} onChange={event => setTotal(event.target.value)} /></label>
      <label>履约状态<select className="pd-select" value={status} onChange={event => setStatus(event.target.value)}>
        {Object.entries(benefitStatuses).map(([key, label]) => <option value={key} key={key}>{label}</option>)}
      </select></label>
    </div>
    <p className="pd-field-hint">已核销 {used} 次。修改履约状态不会改动已用次数。</p>
  </Editor>;
}

function Redemptions({ id }: { id: string }) {
  const result = useRecords((_, page) => directory.redemptions(id, page));
  return <Records result={result} headers={['权益 / 核销时间', '活动 / 备注', '操作人', '状态']} empty="暂无权益核销记录" row={item => [
    <div className="pd-member-copy"><b>{item.title}</b><small>{formatCrmTime(item.at)}</small></div>,
    <div className="pd-member-copy"><b>{item.activity || '—'}</b><small>{item.note}</small></div>,
    item.operator, item.corrected ? '已纠正' : '已核销',
  ]} />;
}
