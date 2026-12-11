import { useEffect, useRef, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { api } from '../api/client';
import { contracts, CONTRACT_ACCESS, CONTRACT_NOTE_LIMIT, CONTRACT_PERMISSIONS, CONTRACT_STATES, type ContractDecision, type ContractEmployee, type ContractMaterial, type ContractState } from '../api/contracts';
import { CRM_PAGE_SIZE } from '../api/crm';
import { ApiError } from '../api/http';
import { Empty, Modal, Skeleton, useConfirm, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { CrmPages, CrmProblem, errorMessage, formatCrmTime } from './CrmView';

const firstFilter: { status: ContractState | ''; keyword: string; departmentId: string } = { status: 'PENDING_REVIEW', keyword: '', departmentId: '' };
const statusClass: Record<ContractState, string> = {
  WAITING_UPLOAD: 'waiting-upload', PENDING_REVIEW: 'pending', ARCHIVED: 'approved', NEEDS_SUPPLEMENT: 'rejected',
};
type SelectedContract = { employee: ContractEmployee; material: ContractMaterial };

function ContractStatus({ status }: { status: ContractState }) {
  return <span className={'pd-crm-status ' + statusClass[status]}>{CONTRACT_STATES[status]}</span>;
}
function dateRange(employee: ContractEmployee) {
  if (employee.contractStart && employee.contractEnd) return employee.contractStart + ' 至 ' + employee.contractEnd;
  if (employee.contractEnd) return '截止 ' + employee.contractEnd;
  if (employee.contractStart) return employee.contractStart + ' 起 · 截止日期未登记';
  return '未登记';
}

export function ContractReviewQueue() {
  const [draft, setDraft] = useState(firstFilter);
  const [filter, setFilter] = useState(firstFilter);
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<SelectedContract | null>(null);
  const departments = useAsync(() => contracts.departments());
  const queue = useAsync(() => contracts.queue({ ...filter, page }), [filter, page]);
  const total = queue.data?.total ?? 0;

  useEffect(() => {
    if (!queue.loading && !queue.error && queue.data && page > 1 && !queue.data.items.length) {
      setPage(Math.max(1, Math.ceil(total / CRM_PAGE_SIZE)));
    }
  }, [queue.loading, queue.error, queue.data, total, page]);

  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>劳动合同审核</h2><p>核对员工提交的材料，审核通过后归档。</p></div></div>
    <section className="pd-card">
      <div className="pd-card-head"><h3 className="pd-sub">合同材料{!queue.loading && !queue.error && <span className="pd-count">{total} 条</span>}</h3>
        <button className="pd-btn" disabled={queue.loading} type="button" onClick={queue.reload}>刷新</button>
      </div>
      <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); setPage(1); setFilter({ ...draft }); }}>
        <label>搜索员工<input className="pd-input" maxLength={80} placeholder="员工姓名或编号" value={draft.keyword} onChange={event => setDraft({ ...draft, keyword: event.target.value })} /></label>
        <label>所属部门<select className="pd-select" value={draft.departmentId} disabled={departments.loading || !!departments.error}
          onChange={event => setDraft({ ...draft, departmentId: event.target.value })}>
          <option value="">全部部门</option>
          {(departments.data ?? []).map(department => <option key={department.id} value={department.id}>{department.name}</option>)}
        </select></label>
        <label>材料状态<select className="pd-select" value={draft.status} onChange={event => setDraft({ ...draft, status: event.target.value as ContractState | '' })}>
          <option value="">全部状态</option>
          {Object.entries(CONTRACT_STATES).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
        </select></label>
        <div className="pd-actions"><button className="pd-btn primary" type="submit">查询</button>
          <button className="pd-btn" type="button" onClick={() => { setDraft(firstFilter); setFilter({ ...firstFilter }); setPage(1); }}>重置</button></div>
      </form>
      {departments.error && <div className="pd-row" role="status"><span className="pd-hint">部门筛选暂时不可用。</span>
        <button className="pd-btn text" type="button" onClick={departments.reload}>重试部门</button></div>}
      {queue.loading ? <Skeleton rows={4} /> : queue.error ? <CrmProblem message={queue.error} retry={queue.reload} /> : queue.data?.items.length ? <>
        <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
          <thead><tr><th scope="col">员工 / 材料</th><th scope="col">合同有效期</th><th scope="col">材料状态</th><th scope="col">提交时间</th></tr></thead>
          <tbody>{queue.data.items.map(({ employee, material }) => <tr key={employee.employeeId + ':' + (material?.id ?? 'empty')}>
            <td><div className="pd-member-copy"><b>{employee.employeeName}</b><small>{employee.departmentName || '未登记部门'}</small></div>
              {material ? <button type="button" className="pd-btn text pd-crm-row-action" onClick={() => setSelected({ employee, material })}>{material.fileName}</button>
                : <Link className="pd-btn text pd-crm-row-action" to={'/users/' + employee.employeeId + '/contracts'}>查看员工材料</Link>}</td>
            <td>{dateRange(employee)}</td><td><ContractStatus status={material?.archiveStatus ?? 'WAITING_UPLOAD'} /></td>
            <td>{material ? formatCrmTime(material.uploadedAt) : '—'}</td>
          </tr>)}</tbody>
        </table></div>
        <CrmPages page={page} total={total} onPage={setPage} />
      </> : <Empty title="没有符合条件的合同材料" />}
    </section>
    {selected && <ContractReviewDialog key={selected.employee.employeeId + ':' + selected.material.id} selection={selected}
      onClose={() => setSelected(null)} onChanged={queue.reload} />}
  </div>;
}

export function EmployeeContractMaterials() {
  const { employeeId } = useParams();
  return <EmployeeMaterials key={employeeId} employeeId={employeeId ?? ''} />;
}

function EmployeeMaterials({ employeeId }: { employeeId: string }) {
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<SelectedContract | null>(null);
  const result = useAsync(() => contracts.employeeMaterials(employeeId, page), [employeeId, page]);
  const verified = !result.loading && !result.error ? result.data : null;
  const access = api.permissions();
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>员工合同材料</h2><p>{verified ? verified.employee.employeeName + ' · ' + (verified.employee.departmentName || '未登记部门') : '查看合同有效期、提交的材料和审核结果。'}</p></div>
      <div className="pd-actions">
        {CONTRACT_ACCESS.queue.some(permission => access.includes(permission)) && <Link className="pd-btn" to="/contract-review">劳动合同审核</Link>}
        <Link className="pd-btn" to="/users">返回用户管理</Link>
      </div>
    </div>
    <section className="pd-card">
      <div className="pd-card-head"><h3 className="pd-sub">合同及材料</h3><button className="pd-btn" type="button" disabled={result.loading} onClick={result.reload}>刷新</button></div>
      {result.loading ? <Skeleton rows={4} /> : result.error ? <CrmProblem message={result.error} retry={result.reload} /> : verified && <>
        <dl className="pd-record-details">
          <div><dt>合同有效期</dt><dd>{dateRange(verified.employee)}</dd></div>
          <div><dt>最新材料状态</dt><dd><ContractStatus status={verified.employee.materialStatus} /></dd></div>
        </dl>
        {verified.materials.items.length ? <>
          <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
            <thead><tr><th scope="col">合同文件</th><th scope="col">材料状态</th><th scope="col">上传人 / 时间</th><th scope="col">审核意见</th></tr></thead>
            <tbody>{verified.materials.items.map(material => <tr key={material.id}>
              <td><button type="button" className="pd-btn text pd-crm-row-action" onClick={() => setSelected({ employee: verified.employee, material })}>{material.fileName}</button>
                {material.id === verified.employee.latestMaterialId && <small className="pd-hint">最新提交</small>}</td>
              <td><ContractStatus status={material.archiveStatus} /></td>
              <td><div className="pd-member-copy"><b>{material.uploadedByName}</b><small>{formatCrmTime(material.uploadedAt)}</small></div></td>
              <td>{material.reviewNote || '—'}</td>
            </tr>)}</tbody>
          </table></div>
          <CrmPages page={page} total={verified.materials.total} onPage={setPage} />
        </> : verified.materials.total ? <div className="pd-row"><span>本页暂无材料。</span><button type="button" className="pd-btn" onClick={() => setPage(1)}>返回第一页</button></div>
          : <Empty title="待上传合同材料" hint="员工上传后，材料和审核状态会显示在这里。" />}
      </>}
    </section>
    {selected && <ContractReviewDialog key={selected.material.id} selection={selected} onClose={() => setSelected(null)} onChanged={result.reload} />}
  </div>;
}

function ContractReviewDialog({ selection, onClose, onChanged }: { selection: SelectedContract; onClose: () => void; onChanged: () => void }) {
  const { employee, material } = selection;
  const detail = useAsync(() => contracts.detail(employee.employeeId, material.id), [employee.employeeId, material.id]);
  const permissions = api.permissions();
  const canPreview = permissions.includes(CONTRACT_PERMISSIONS.preview);
  const canDownload = permissions.includes(CONTRACT_PERMISSIONS.download);
  const [decision, setDecision] = useState<ContractDecision>('APPROVE');
  const [note, setNote] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState<'preview' | 'download' | 'review' | null>(null);
  const [preview, setPreview] = useState<{ url: string; type: string } | null>(null);
  const pending = useRef(false);
  const toast = useToast();
  const { confirm } = useConfirm();
  const item = !detail.loading && !detail.error ? detail.data : null;
  const canReview = permissions.includes(CONTRACT_PERMISSIONS.review) && item?.archiveStatus === 'PENDING_REVIEW';

  useEffect(() => () => { if (preview) URL.revokeObjectURL(preview.url); }, [preview]);

  const review = async () => {
    if (!item || !canReview || pending.current) return;
    if (decision === 'REJECT' && !note.trim()) { setError('请填写补充要求'); return; }
    pending.current = true;
    setBusy('review');
    setError('');
    const approve = decision === 'APPROVE';
    const label = approve ? '通过归档' : '驳回补充';
    try {
      const accepted = await confirm({ title: '确认' + label + '？', desc: employee.employeeName + ' · ' + item.fileName,
        okText: label, danger: !approve });
      if (!accepted) return;
      const result = await contracts.review(employee.employeeId, item.id, item.version, decision, note);
      detail.setData(result);
      setPreview(null);
      setNote('');
      onChanged();
      toast.push('ok', approve ? '合同已归档' : '已记录补充要求');
    } catch (failure) {
      setError(errorMessage(failure));
      if (!(failure instanceof ApiError) || [0, 409].includes(failure.httpStatus)) {
        detail.reload();
        onChanged();
      }
    } finally { pending.current = false; setBusy(null); }
  };

  const openFile = async (mode: 'preview' | 'download') => {
    if (!item || pending.current || (mode === 'preview' ? !canPreview : !canDownload)) return;
    pending.current = true;
    setBusy(mode);
    setError('');
    if (mode === 'preview') setPreview(null);
    try {
      const file = await contracts[mode](employee.employeeId, item.id);
      const url = URL.createObjectURL(file);
      if (mode === 'preview') {
        setPreview({ url, type: file.type });
      } else {
        const link = document.createElement('a');
        link.href = url;
        link.download = item.fileName;
        link.click();
        window.setTimeout(() => URL.revokeObjectURL(url), 1000);
      }
    } catch (failure) { setError(errorMessage(failure)); }
    finally { pending.current = false; setBusy(null); }
  };

  return <Modal title="劳动合同材料详情" onClose={() => !pending.current && onClose()}
    footer={<div className="pd-actions"><button className="pd-btn" type="button" disabled={!!busy} onClick={onClose}>返回</button>
      {canReview && <button type="submit" form="hr-contract-review-form" disabled={!!busy} className={'pd-btn ' + (decision === 'REJECT' ? 'danger' : 'primary')}>
        {busy === 'review' ? '提交流程中…' : decision === 'APPROVE' ? '通过归档' : '驳回补充'}
      </button>}
    </div>}>
    {detail.loading ? <Skeleton rows={4} /> : detail.error ? <CrmProblem message={detail.error} retry={detail.reload} /> : item && <>
      <dl className="pd-record-details">
        <div><dt>员工</dt><dd>{employee.employeeName} · {employee.departmentName || '未登记部门'}</dd></div>
        <div><dt>合同有效期</dt><dd>{dateRange(employee)}</dd></div>
        <div><dt>材料状态</dt><dd><ContractStatus status={item.archiveStatus} /></dd></div>
        <div><dt>合同文件</dt><dd>{item.fileName}</dd></div>
        <div><dt>上传人</dt><dd>{item.uploadedByName} · {formatCrmTime(item.uploadedAt)}</dd></div>
        {item.reviewedByName && <div><dt>审核人</dt><dd>{item.reviewedByName} · {formatCrmTime(item.reviewedAt!)}</dd></div>}
        {item.reviewNote && <div><dt>{item.archiveStatus === 'NEEDS_SUPPLEMENT' ? '补充要求' : '审核意见'}</dt><dd>{item.reviewNote}</dd></div>}
      </dl>
      <div className="pd-actions pd-crm-detail-section">
        {canPreview && <button className="pd-btn" type="button" disabled={!!busy} onClick={() => openFile('preview')}>{busy === 'preview' ? '正在获取预览…' : '查看材料'}</button>}
        {canDownload && <button className="pd-btn" type="button" disabled={!!busy} onClick={() => openFile('download')}>{busy === 'download' ? '正在下载…' : '下载原件'}</button>}
        {!canPreview && !canDownload && <p className="pd-hint">当前账号没有查看文件或下载原件的权限。</p>}
      </div>
      {preview && (preview.type === 'application/pdf'
        ? <div className="pd-notice"><a href={preview.url} target="_blank" rel="noopener noreferrer">打开合同预览 PDF</a></div>
        : <img className="pd-contract-preview" src={preview.url} alt="劳动合同材料预览" />)}
      {canReview && <form id="hr-contract-review-form" className="pd-crm-detail-section" noValidate onSubmit={event => { event.preventDefault(); review(); }}>
        <fieldset className="pd-form-section pd-form" disabled={!!busy}><legend>审核材料</legend>
          <label>处理结果<select className="pd-select" value={decision} onChange={event => { setDecision(event.target.value as ContractDecision); setError(''); }}>
            <option value="APPROVE">通过并归档</option><option value="REJECT">驳回并要求补充</option>
          </select></label>
          <label>{decision === 'REJECT' ? '补充要求' : '审核意见（选填）'}
            <textarea className="pd-input" maxLength={CONTRACT_NOTE_LIMIT} required={decision === 'REJECT'} value={note}
              onChange={event => { setNote(event.target.value); setError(''); }} />
          </label>
        </fieldset>
      </form>}
    </>}
    {error && <CrmProblem message={error} />}
  </Modal>;
}
