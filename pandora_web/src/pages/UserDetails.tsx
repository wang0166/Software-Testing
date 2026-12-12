import { useRef, useState, type ReactNode } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, type OrgUnit, type UserRow } from '../api/client';
import { CONTRACT_ACCESS } from '../api/contracts';
import { getEmployeeDisableCheck, startEmployeeHandover, type EmployeeDisableCheck } from '../api/employeeHandover';
import { Modal } from '../components/ui';
import { labelToCode } from '../constants/roles';
import { useAsync, useDebounce } from '../hooks/hooks';

interface UserDetailsProps {
  user: UserRow;
  departments: OrgUnit[];
  busy: boolean;
  demo: boolean;
  children: ReactNode;
  onClose: () => void;
  onToggleStatus: (description?: string) => Promise<void>;
  onResetPassword: () => void;
  onRemove: () => void;
}

export function UserDetails({ user, departments, busy, demo, children, onClose, onToggleStatus, onResetPassword, onRemove }: UserDetailsProps) {
  const navigate = useNavigate();
  const enabled = user.status === '启用';
  const role = labelToCode(user.role) ?? user.role;
  const supportsHandover = !demo && role !== 'ADMIN' && role !== 'FOUNDER';
  const permissions = api.permissions();
  const canReadContracts = !demo && role !== 'ADMIN' && CONTRACT_ACCESS.materials.some(permission => permissions.includes(permission));
  const [result, setResult] = useState<EmployeeDisableCheck | null>(null);
  const [error, setError] = useState('');
  const [working, setWorking] = useState<'check' | 'handover' | null>(null);
  const operationPending = useRef(false);
  const record = result?.handover;
  const waiting = record?.status === 'PENDING';
  const canStart = enabled && !!result && result.pendingTaskCount > 0 && !waiting;
  const blocked = busy || working !== null;

  const check = async (proceed: boolean) => {
    if (busy || operationPending.current) return;
    operationPending.current = true;
    setWorking('check');
    setError('');
    try {
      const latest = await getEmployeeDisableCheck(user.id);
      setResult(latest);
      if (proceed && latest.pendingTaskCount === 0 && latest.handover?.status !== 'PENDING') {
        const message = latest.handover?.status === 'COMPLETED' ? '任务已完成交接。' : '没有待交接的任务。';
        await onToggleStatus(`${message}停用后该账号无法登录，历史数据会保留。`);
      }
    } catch (failure) {
      setResult(null);
      setError(failure instanceof Error ? failure.message : '停用预检失败，请重试');
    } finally {
      operationPending.current = false;
      setWorking(null);
    }
  };

  const start = async (recipient: UserRow) => {
    if (!canStart || busy || operationPending.current) return;
    operationPending.current = true;
    setWorking('handover');
    setError('');
    try {
      const handover = await startEmployeeHandover(user.id, recipient.id);
      setResult({ pendingTaskCount: result.pendingTaskCount, handover: { ...handover, recipientName: recipient.name } });
    } catch (failure) {
      // 发起结果未知时重新查询服务端，避免重复提交交接。
      setResult(null);
      setError(failure instanceof Error ? failure.message : '发起交接失败，请重新检查');
    } finally {
      operationPending.current = false;
      setWorking(null);
    }
  };

  return <Modal title="用户详情" onClose={blocked ? undefined : onClose} footer={<div className="pd-detail-actions">
    {canReadContracts && <button className="pd-btn" type="button" disabled={blocked} onClick={() => navigate('/users/' + encodeURIComponent(user.id) + '/contracts')}>合同材料</button>}
    <button className="pd-btn" disabled={blocked} onClick={() => enabled && supportsHandover ? check(true) : onToggleStatus()}>{enabled ? '停用' : '启用'}</button>
    {supportsHandover && user.status === '停用' && <button className="pd-btn" disabled={blocked} onClick={() => check(false)}>查看交接记录</button>}
    <button className="pd-btn" disabled={blocked} onClick={onResetPassword}>重置密码</button>
    {demo && <button className="pd-btn text danger" disabled={blocked} onClick={onRemove}>移除</button>}
  </div>}>
    {children}
    {working === 'check' && <p role="status">正在检查待交接任务和交接状态…</p>}
    {working === 'handover' && <p role="status">正在发起交接…</p>}
    {error && <p className="pd-inline-error" role="alert">{error}</p>}
    {result && (record || canStart || !enabled) && <fieldset className="pd-form-section" disabled={blocked}>
      <legend>员工交接</legend>
      {enabled && <p>待交接任务 {result.pendingTaskCount} 项</p>}
      {record && <div className="pd-row">
        <span>接收人：{record.recipientName}</span><strong role="status">{waiting ? '待确认' : '已完成'}</strong>
        <small className="pd-field-hint">交接单号 {record.id}</small>
      </div>}
      {!enabled && !record && <p>暂无交接记录。</p>}
      {enabled && waiting && <p className="pd-field-hint">请接收人在手机端确认，完成后可停用此账号。</p>}
      {enabled && record && <button className="pd-btn" onClick={() => check(false)}>刷新状态</button>}
      {canStart && <RecipientPicker user={user} departments={departments} onStart={start} />}
    </fieldset>}
  </Modal>;
}

const RECIPIENT_PAGE_SIZE = 20;

function RecipientPicker({ user, departments, onStart }: { user: UserRow; departments: OrgUnit[]; onStart: (recipient: UserRow) => void }) {
  const [keyword, setKeyword] = useState('');
  const [page, setPage] = useState(1);
  const [recipientId, setRecipientId] = useState('');
  const search = useDebounce(keyword.trim());
  const company = departments.find(dept => dept.id === user.departmentId)?.parentId;
  const companies = useAsync(() => company ? api.listCompanies() : Promise.resolve([]), [company]);
  const users = useAsync(() => company
    ? api.listUsers({ keyword: search, status: '启用', page, size: RECIPIENT_PAGE_SIZE }) : Promise.resolve(null), [company, search, page]);
  const founderId = companies.data?.find(row => row.id === company)?.founderId;
  const companyDepartments = new Set(departments.filter(dept => dept.parentId === company).map(dept => dept.id));
  const candidates = (users.data?.items ?? []).filter(candidate => candidate.id !== user.id && candidate.status === '启用' &&
    (candidate.id === founderId || (!!candidate.departmentId && companyDepartments.has(candidate.departmentId))) && labelToCode(candidate.role) !== 'ADMIN');
  const loading = users.loading || companies.loading || search !== keyword.trim();
  const error = users.error || companies.error;
  const recipient = candidates.find(candidate => candidate.id === recipientId);
  const canStart = !loading && !error && !!recipient;
  const pages = Math.max(1, Math.ceil((users.data?.total ?? 0) / (users.data?.size ?? RECIPIENT_PAGE_SIZE)));
  const changePage = (next: number) => { setRecipientId(''); setPage(next); };

  if (!company) return <div className="pd-row"><p className="pd-field-hint">加载到员工的部门和公司归属后可选择接收人。</p><button className="pd-btn" disabled>发起交接</button></div>;
  return <form aria-label="发起员工交接" onSubmit={event => {
    event.preventDefault();
    if (canStart && recipient) onStart(recipient);
  }}>
    <div className="pd-row">
      <input className="pd-input" aria-label="搜索接收人" placeholder="搜索同公司员工" value={keyword} onChange={event => { setKeyword(event.target.value); changePage(1); }} />
      <select className="pd-select" aria-label="交接接收人" value={recipientId} disabled={loading || !!error} onChange={event => setRecipientId(event.target.value)}>
        <option value="">{loading ? '正在加载接收人…' : candidates.length ? '选择一名接收人' : '本页没有可选接收人'}</option>
        {candidates.map(candidate => <option key={candidate.id} value={candidate.id}>{candidate.name}（{candidate.username}）</option>)}
      </select>
      <button type="submit" className="pd-btn primary" disabled={!canStart}>发起交接</button>
    </div>
    {pages > 1 && <div className="pd-row"><span>接收人搜索第 {page} / {pages} 页</span>
      <button type="button" className="pd-btn" disabled={page <= 1 || loading} onClick={() => changePage(page - 1)}>上一页</button>
      <button type="button" className="pd-btn" disabled={page >= pages || loading} onClick={() => changePage(page + 1)}>下一页</button>
    </div>}
    {error && <div className="pd-row" role="alert"><span>{error}</span><button type="button" className="pd-btn" onClick={() => { companies.reload(); users.reload(); }}>重试</button></div>}
  </form>;
}
