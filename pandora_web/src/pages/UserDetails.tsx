import { useEffect, useRef, useState, type ReactNode } from 'react';
import { api, type OrgUnit, type UserRow } from '../api/client';
import { getEmployeeHandover, isHandoverId, startEmployeeHandover } from '../api/employeeHandover';
import { API_BASE } from '../api/http';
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
  onToggleStatus: () => void;
  onResetPassword: () => void;
  onRemove: () => void;
}

export function UserDetails({ user, departments, busy, demo, children, onClose, onToggleStatus, onResetPassword, onRemove }: UserDetailsProps) {
  const enabled = user.status === '启用';
  const role = labelToCode(user.role) ?? user.role;
  const supportsHandover = !demo && role !== 'ADMIN' && role !== 'FOUNDER';
  const requiresHandover = supportsHandover && enabled;
  const storageKey = 'pandora-web-employee-handover:' + JSON.stringify([API_BASE, api.currentUser(), user.id]);
  const [reference, setReference] = useState(() => supportsHandover ? readReference(storageKey) : '');
  const [lookup, setLookup] = useState(reference);
  const [submitError, setSubmitError] = useState('');
  const [starting, setStarting] = useState(false);
  const startPending = useRef(false);
  const result = useAsync(() => reference ? getEmployeeHandover(reference, user.id) : Promise.resolve(null), [reference, user.id]);
  const record = result.data?.id === reference ? result.data : null;
  const verified = !result.loading && !result.error ? record : null;

  useEffect(() => {
    if (verified) rememberReference(storageKey, verified.id);
  }, [storageKey, verified]);

  const start = async (recipientId: string) => {
    if (startPending.current) return;
    startPending.current = true;
    setStarting(true);
    setSubmitError('');
    try {
      const handover = await startEmployeeHandover(user.id, recipientId);
      rememberReference(storageKey, handover.id);
      setLookup(handover.id);
      setReference(handover.id);
    } catch (error) {
      setSubmitError(error instanceof Error ? error.message : '发起交接失败');
    } finally {
      startPending.current = false;
      setStarting(false);
    }
  };

  return <Modal title="用户详情" onClose={() => { if (!starting) onClose(); }} footer={<div className="pd-detail-actions">
    <button className="pd-btn" disabled={busy || starting || (requiresHandover && (!verified || verified.status !== 'COMPLETED'))} onClick={onToggleStatus}>{enabled ? '停用' : '启用'}</button>
    <button className="pd-btn" disabled={busy || starting} onClick={onResetPassword}>重置密码</button>
    {demo && <button className="pd-btn text danger" onClick={onRemove}>移除</button>}
  </div>}>
    {children}
    {supportsHandover && <fieldset className="pd-form-section" disabled={starting || busy}>
      <legend>员工交接</legend>
      {record && <div className="pd-row">
        <span>交接单号 {record.id}</span><span>接收人编号 {record.recipientId}</span>
        {verified && <strong role="status">{record.status === 'COMPLETED' ? '已完成' : '待确认'}</strong>}
      </div>}
      {reference && <div className="pd-row">
        <button className="pd-btn" disabled={result.loading} onClick={result.reload}>刷新状态</button>
        {result.loading && <span role="status">正在查询交接状态…</span>}
      </div>}
      {(result.error || submitError) && <p className="pd-inline-error" role="alert">{result.error || submitError}</p>}
      {!verified && (!reference || result.error) && <>
        {enabled && <RecipientPicker user={user} departments={departments} onStart={start} />}
        <form className="pd-row" onSubmit={event => {
          event.preventDefault();
          const id = lookup.trim();
          if (!isHandoverId(id)) return;
          setSubmitError('');
          if (id === reference) result.reload();
          else setReference(id);
        }}>
          <input className="pd-input" aria-label="交接单号" placeholder="已有交接单号" inputMode="numeric" value={lookup} onChange={event => setLookup(event.target.value)} />
          <button className="pd-btn" disabled={!isHandoverId(lookup.trim())} type="submit">查询交接</button>
        </form>
      </>}
      {requiresHandover && verified?.status === 'PENDING' && <p className="pd-field-hint">请接收人在手机端确认，完成后可停用此账号。</p>}
    </fieldset>}
  </Modal>;
}

const RECIPIENT_PAGE_SIZE = 20;

function RecipientPicker({ user, departments, onStart }: { user: UserRow; departments: OrgUnit[]; onStart: (id: string) => void }) {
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
  const canStart = !loading && !error && candidates.some(candidate => candidate.id === recipientId);
  const pages = Math.max(1, Math.ceil((users.data?.total ?? 0) / (users.data?.size ?? RECIPIENT_PAGE_SIZE)));
  const changePage = (next: number) => { setRecipientId(''); setPage(next); };

  if (!company) return <div className="pd-row"><p className="pd-field-hint">加载到员工的部门和公司归属后可选择接收人。</p><button className="pd-btn" disabled>发起交接</button></div>;
  return <form aria-label="发起员工交接" onSubmit={event => {
    event.preventDefault();
    if (canStart) onStart(recipientId);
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

function readReference(key: string) {
  try {
    const id = localStorage.getItem(key) ?? '';
    return isHandoverId(id) ? id : '';
  } catch { return ''; }
}

function rememberReference(key: string, id: string) {
  // 浏览器只记录单号，交接状态始终由服务器返回。
  try { localStorage.setItem(key, id); } catch { /* 可用单号手动查询。 */ }
}
