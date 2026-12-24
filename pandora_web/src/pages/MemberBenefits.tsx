import { useState } from 'react';
import { benefitStatuses, directory, type Benefit, type Customer } from '../api/directory';
import { ApiError } from '../api/http';
import { Empty, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { Editor, Loaded, Records, useRecords } from './DirectoryView';
import { formatCrmTime } from './CrmView';
import { ProfileFooterActions } from './ProfileFooter';

export function CustomerBenefits({ customer }: { customer: Customer }) {
  // 不再嵌套第二排标签，改为在权益列表与核销历史之间切换。
  const [history, setHistory] = useState(false);
  return history
    ? <Redemptions id={customer.id} back={() => setHistory(false)} />
    : <Entitlements customer={customer} history={() => setHistory(true)} />;
}

function Entitlements({ customer, history }: { customer: Customer; history: () => void }) {
  const list = useAsync(() => directory.benefits(customer.id), [customer.id]);
  const [editing, edit] = useState<Benefit | 'new'>();
  const toast = useToast();
  return <Loaded result={list}>{items => <>
    <ProfileFooterActions>
      <button className="pd-btn" type="button" onClick={list.reload}>刷新</button>
      <button className="pd-btn" type="button" onClick={history}>核销历史</button>
      <button className="pd-btn primary" type="button" onClick={() => edit('new')}>新增权益</button>
    </ProfileFooterActions>
    {items.some(item => item.version === undefined) && <p className="pd-hint">部分权益缺少版本号，后端补齐版本后可编辑。</p>}
    {items.length ? <div className="pd-scroll-x"><table className="pd-table pd-crm-table pd-benefit-table">
      <thead><tr><th scope="col">权益名称</th><th scope="col">履约状态</th><th scope="col">使用进度</th><th scope="col">操作</th></tr></thead>
      <tbody>{items.map(item => {
        const remaining = Math.max(0, item.total - item.used);
        const percent = item.total > 0 ? Math.min(100, Math.max(0, Math.round(item.used / item.total * 100))) : 0;
        const statusTone = item.serviceStatus === 'COMPLETED' ? ' approved' : item.serviceStatus === 'CANCELLED' ? ' rejected' : item.serviceStatus === 'IN_PROGRESS' ? ' progress' : '';
        return <tr key={item.id}>
          <td><b>{item.title}</b></td>
          <td><span className={'pd-crm-status' + statusTone}>{benefitStatuses[item.serviceStatus] ?? item.serviceStatus}</span></td>
          <td><div className="pd-benefit-progress">
            <span>已用 {item.used} / {item.total} 次</span>
            <div className="pd-benefit-bar" role="progressbar" aria-label={item.title + ' 使用进度'}
              aria-valuemin={0} aria-valuemax={item.total} aria-valuenow={item.used}><span style={{ width: percent + '%' }} /></div>
            <small>剩余 {remaining} 次</small>
          </div></td>
          <td><button className="pd-btn text" disabled={item.version === undefined} onClick={() => edit(item)}>编辑</button></td>
        </tr>;
      })}</tbody>
    </table></div> : <Empty title="暂无会员权益" hint="可为此客户新增权益和履约计划。" />}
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

function Redemptions({ id, back }: { id: string; back: () => void }) {
  const result = useRecords((_, page) => directory.redemptions(id, page));
  return <>
    <ProfileFooterActions>
      <button className="pd-btn" type="button" onClick={back}>返回会员权益</button>
    </ProfileFooterActions>
    <Records result={result} headers={['权益 / 核销时间', '活动 / 备注', '操作人', '状态']} empty="暂无权益核销记录" row={item => [
      <div className="pd-member-copy"><b>{item.title}</b><small>{formatCrmTime(item.at)}</small></div>,
      <div className="pd-member-copy"><b>{item.activity || '—'}</b><small>{item.note}</small></div>,
      item.operator, item.corrected ? '已纠正' : '已核销',
    ]} />
  </>;
}
