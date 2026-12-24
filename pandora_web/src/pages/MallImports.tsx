import { useCallback, useEffect, useRef, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import { crm, IMPORT_FILE_LIMIT_MB, IMPORT_ROW_STATUSES, importIssueText, previewAuditConflictDetails, type ImportAudit, type ImportBatch, type ImportRow, type ImportRowStatus } from '../api/crm';
import { DEMO_IMPORT_MESSAGE } from '../api/demoCrm';
import { ApiError, isMock } from '../api/http';
import { Empty, Skeleton, useConfirm, useToast } from '../components/ui';
import { CrmPages, CrmProblem, errorMessage, formatFen, TemplateText } from './CrmView';
import { provided } from './DirectoryView';

// 上传页、预览页、待关联提示与错误提示统一使用这一会员备注规则说明。
export const MEMBER_NOTE_HINT = '请在 Excel 的「会员备注」列填写已有客户的姓名，系统将根据该姓名关联客户。备注为空、客户不存在或存在同名客户时，需要核对后重新导入。';
// 新规则仅按「会员备注」中的客户姓名匹配；保留旧批次结果的原始标识，但不再展示“按绑定/姓名电话推荐”口径。
const matchLabels: Record<string, string> = { MEMBER_NOTE: '会员备注匹配', MANUAL: '人工确认', VERIFIED_MEMBER: '旧会员绑定', CANDIDATE: '待核对候选', NONE: '无匹配' };

function matchHint(row: ImportRow) {
  // 同一依据可能同时出现在匹配类型和原因中，去重后展示。
  return Array.from(new Set([matchLabels[row.matchType] ?? row.matchType, ...row.matchReasons, row.message].filter(Boolean))).join(' · ');
}

type KeyedAsync<T> = { data: T | null; loading: boolean; error: string; reload: () => void };
// 与请求标识绑定的异步状态：批次版本、页码、筛选或刷新变化时立即视为未就绪，旧响应不会显示为新请求的结果。
function useKeyedAsync<T>(key: string, load: () => Promise<T>): KeyedAsync<T> {
  const [state, setState] = useState<{ key: string; data: T | null; loading: boolean; error: string }>({ key, data: null, loading: true, error: '' });
  const [tick, setTick] = useState(0);
  useEffect(() => {
    let alive = true;
    setState(previous => ({ key, data: previous.key === key ? previous.data : null, loading: true, error: '' }));
    load()
      .then(data => { if (alive) setState({ key, data, loading: false, error: '' }); })
      .catch(failure => { if (alive) setState({ key, data: null, loading: false, error: errorMessage(failure) }); });
    return () => { alive = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, tick]);
  const reload = useCallback(() => setTick(value => value + 1), []);
  return state.key === key ? { data: state.data, loading: state.loading, error: state.error, reload }
    : { data: null, loading: true, error: '', reload };
}

// 尚未解决的预览/核对冲突：记录发现冲突时的订单行及原查询条件（筛选状态、页码），刷新时按原条件复核。
type ConflictCheck = {
  key: string; rowId: string; rowNumber: number; orderNumber: string; message: string;
  status: ImportRowStatus | ''; page: number;
};
function conflictKey(status: ImportRowStatus | '', page: number, rowId: string) {
  return `${status}|${page}|${rowId}`;
}
function mergeChecks(base: ConflictCheck[], next: ConflictCheck[]) {
  if (!next.length) return base;
  const map = new Map(base.map(item => [item.key, item]));
  for (const item of next) map.set(item.key, item);
  return Array.from(map.values());
}
function queryLabel(status: ImportRowStatus | '', page: number) {
  return `第 ${page} 页${status ? '（' + IMPORT_ROW_STATUSES[status] + '）' : '（全部订单行）'}`;
}
// 刷新时不能用当前筛选结果替代原冲突查询：重新读取整批 READY 快照，并按冲突发现时的原查询条件读取普通预览逐行复核。
// 找不到原行、读取失败或仍不一致都保留为未解决冲突，禁止提交。
async function verifyUnresolvedChecks(batch: ImportBatch, checks: ConflictCheck[]): Promise<{ remaining: ConflictCheck[]; error: string }> {
  if (!checks.length) return { remaining: [], error: '' };
  let freshAudit: ImportAudit;
  try { freshAudit = await crm.auditImportRows(batch); }
  catch (failure) {
    return { remaining: checks, error: '刷新后重新核对整批订单失败，未解决冲突仍保持禁止提交：' + errorMessage(failure) };
  }
  const groups = new Map<string, ConflictCheck[]>();
  for (const check of checks) {
    const groupKey = conflictKey(check.status, check.page, '');
    const group = groups.get(groupKey);
    if (group) group.push(check); else groups.set(groupKey, [check]);
  }
  const remaining: ConflictCheck[] = [];
  let firstError = '';
  for (const group of groups.values()) {
    const { status: groupStatus, page: groupPage } = group[0];
    let data: Awaited<ReturnType<typeof crm.importRows>>;
    try { data = await crm.importRows(batch.id, groupStatus, groupPage); }
    catch (failure) {
      remaining.push(...group);
      firstError ||= `原冲突查询${queryLabel(groupStatus, groupPage)}读取失败，冲突仍未解除，请重试：${errorMessage(failure)}`;
      continue;
    }
    for (const check of group) {
      const row = data.items.find(item => item.id === check.rowId);
      if (!row) {
        remaining.push(check);
        firstError ||= `原冲突查询${queryLabel(groupStatus, groupPage)}未找到第 ${check.rowNumber} 行（订单 ${check.orderNumber || '未识别'}），冲突仍未解除`;
        continue;
      }
      const details = previewAuditConflictDetails(freshAudit, [row]);
      if (details.length) {
        remaining.push({ ...check, rowNumber: details[0].rowNumber, orderNumber: details[0].orderNumber || check.orderNumber, message: details[0].message });
      }
    }
  }
  return { remaining, error: firstError };
}

export function MallImports() {
  const [query, setQuery] = useSearchParams();
  const id = query.get('batch') ?? '';
  return <div className="pd-crm-page">
    {id ? <BatchPanel key={id} id={id} onNew={() => setQuery({ tab: 'import' })} /> : <UploadPanel onReady={batch => setQuery({ tab: 'import', batch: batch.id })} />}
  </div>;
}

function UploadPanel({ onReady }: { onReady: (batch: ImportBatch) => void }) {
  const demo = isMock();
  const [file, setFile] = useState<File | null>(null);
  const [error, setError] = useState('');
  const [uploading, setUploading] = useState(false);
  const pending = useRef(false);
  const preview = async () => {
    // 演示模式只保留固定示例批次，不能把任意上传伪装成解析结果。
    if (demo) { setError(DEMO_IMPORT_MESSAGE); return; }
    if (!file || pending.current) return;
    pending.current = true;
    setUploading(true);
    setError('');
    try { onReady(await crm.previewImport(file)); }
    catch (failure) { setError(errorMessage(failure)); }
    finally { pending.current = false; setUploading(false); }
  };
  return <section className="pd-card pd-crm-upload">
    <div className="pd-card-head"><h3 className="pd-sub">上传订单文件</h3></div>
    <form className="pd-form" onSubmit={event => { event.preventDefault(); preview(); }}>
      {demo && <p className="pd-notice" role="status">{DEMO_IMPORT_MESSAGE}</p>}
      <label>商城订单 Excel
        <input type="file" className="pd-input pd-crm-file" accept=".xlsx" disabled={uploading || demo} required onChange={event => {
          setFile(event.target.files?.[0] ?? null); setError('');
        }} aria-describedby="crm-upload-hint" />
      </label>
      <p id="crm-upload-hint" className="pd-hint">使用「宇宙大爆炸和星球大战订单」模板，选择不超过 {IMPORT_FILE_LIMIT_MB} MB 的 .xlsx 文件。{MEMBER_NOTE_HINT}</p>
      {error && <CrmProblem message={error} />}
      <div className="pd-actions"><button className="pd-btn primary" type="submit" disabled={!file || uploading || demo}>{uploading ? '正在解析…' : '上传并预览'}</button></div>
    </form>
  </section>;
}

function BatchPanel({ id, onNew }: { id: string; onNew: () => void }) {
  const [state, setState] = useState<{ batch: ImportBatch | null; loading: boolean; error: string }>({ batch: null, loading: true, error: '' });
  const seq = useRef(0);
  const loadInitial = useCallback(async () => {
    const current = ++seq.current;
    setState(previous => ({ ...previous, loading: !previous.batch, error: '' }));
    try {
      const next = await crm.importBatch(id);
      if (current !== seq.current) return;
      setState({ batch: next, loading: false, error: '' });
    } catch (failure) {
      if (current !== seq.current) return;
      setState(previous => ({ ...previous, loading: false, error: errorMessage(failure) }));
    }
  }, [id]);
  useEffect(() => {
    void loadInitial();
    return () => { seq.current += 1; };
  }, [loadInitial]);
  // 刷新批次详情时保留当前预览实例；详情失败或过期由预览页阻止提交并展示重试入口。
  const refreshDetail = useCallback(async () => {
    const current = ++seq.current;
    const next = await crm.importBatch(id);
    if (current !== seq.current) throw new Error('刷新结果已过期，请重新刷新批次');
    setState(previous => ({ ...previous, batch: next, loading: false, error: '' }));
    return next;
  }, [id]);
  const update = useCallback((value: ImportBatch) => {
    seq.current += 1;
    setState(previous => ({ ...previous, batch: value, loading: false, error: '' }));
  }, []);
  // 首次加载显示骨架；首次加载失败提供重试。
  if (!state.batch) {
    if (state.loading) return <section className="pd-card"><Skeleton rows={4} /></section>;
    return <section className="pd-card"><CrmProblem message={state.error || '批次加载失败'} retry={() => { void loadInitial(); }} /><button className="pd-btn" onClick={onNew}>重新选择文件</button></section>;
  }
  return <ImportPreview key={state.batch.status} initialBatch={state.batch} onNew={onNew} onUpdated={update} onRefresh={refreshDetail} />;
}

function ImportPreview({ initialBatch, onNew, onUpdated, onRefresh }: {
  initialBatch: ImportBatch; onNew: () => void; onUpdated: (value: ImportBatch) => void; onRefresh: () => Promise<ImportBatch>;
}) {
  const [status, setStatus] = useState<ImportRowStatus | ''>('');
  const [page, setPage] = useState(1);
  const [run, setRun] = useState<{ seq: number; batch: ImportBatch }>({ seq: 0, batch: initialBatch });
  const [loadTick, setLoadTick] = useState(0);
  const [refreshState, setRefreshState] = useState<'idle' | 'loading' | 'failed'>('idle');
  const [refreshError, setRefreshError] = useState('');
  const [committing, setCommitting] = useState(false);
  const [error, setError] = useState('');
  const [unresolved, setUnresolved] = useState<ConflictCheck[]>([]);
  const pending = useRef(false);
  const refreshing = useRef(false);
  const refreshSeq = useRef(0);
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    return () => { mounted.current = false; refreshSeq.current += 1; };
  }, []);
  const batchNow = run.batch;
  const committed = batchNow.status === 'COMMITTED';
  const skipped = batchNow.duplicate + batchNow.invalid + batchNow.unmatched;
  const demo = isMock();
  const rowsKey = `${batchNow.id}:${batchNow.version}:${status}:${page}:${loadTick}`;
  const rows = useKeyedAsync(rowsKey, () => crm.importRows(batchNow.id, status, page));
  // 整批校验独立于当前页码/状态筛选：必须拉取全部 READY 行并核对会员备注、客户归属与匹配依据。
  const auditEnabled = !committed && !demo && batchNow.ready > 0;
  const auditKey = `${batchNow.id}:${batchNow.version}:${batchNow.ready}:${auditEnabled ? 1 : 0}:${loadTick}`;
  const audit = useKeyedAsync(auditKey, () => auditEnabled ? crm.auditImportRows(batchNow) : Promise.resolve(null));
  const auditReport = audit.data;
  const issues = auditReport?.issues ?? [];
  const audited = !audit.loading && !audit.error && !!auditReport && auditReport.batchId === batchNow.id && auditReport.version === batchNow.version &&
    auditReport.ready === batchNow.ready && auditReport.checked === batchNow.ready && Array.isArray(auditReport.issues) &&
    Array.isArray(auditReport.rows) && auditReport.rows.length === batchNow.ready;
  const auditMismatch = !audit.loading && !audit.error && !!auditReport && !audited;
  // 当前页预览必须读取成功且完成加载；加载中或失败一律禁止提交。
  const previewReady = !rows.loading && !rows.error && !!rows.data;
  const pageData = rows.data;
  // 页面展示的可导入行必须与整批核对保留的快照逐项一致；两份独立响应有矛盾时禁止提交。
  const detectedChecks: ConflictCheck[] = audited && previewReady && pageData && auditReport
    ? previewAuditConflictDetails(auditReport, pageData.items).map(item => ({
        key: conflictKey(status, page, item.rowId), rowId: item.rowId, rowNumber: item.rowNumber,
        orderNumber: item.orderNumber, message: item.message, status, page,
      }))
    : [];
  const detectedSignature = JSON.stringify(detectedChecks.map(item => [item.key, item.message]));
  useEffect(() => {
    if (!detectedChecks.length) return;
    setUnresolved(previous => mergeChecks(previous, detectedChecks));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [detectedSignature]);
  const unresolvedRef = useRef<ConflictCheck[]>(unresolved);
  unresolvedRef.current = unresolved;
  const detectedRef = useRef<ConflictCheck[]>(detectedChecks);
  detectedRef.current = detectedChecks;
  // 未解决冲突按发现时的原查询条件保留，换页、筛选不会解除；只有刷新后按原条件重新核对一致才移除。
  const conflicts = Array.from(new Set(mergeChecks(unresolved, detectedChecks).map(item => item.message)));
  const blockedByConflict = conflicts.length > 0;
  // 刷新开始即禁止提交；必须等本次批次详情成功、且同一版本的行与整批核对全部完成后才可能恢复。
  const canCommit = refreshState === 'idle' && auditEnabled && audited && issues.length === 0 && previewReady && !blockedByConflict;
  // 确认弹窗期间页面状态可能变化，提交入口使用最新校验结果再检查一次。
  const gate = useRef({ canCommit, audit: auditReport, batch: batchNow });
  gate.current = { canCommit, audit: auditReport, batch: batchNow };
  const { confirm } = useConfirm();
  const toast = useToast();

  const runRefresh = async (clearError: boolean) => {
    if (refreshing.current || !mounted.current) return;
    refreshing.current = true;
    const token = ++refreshSeq.current;
    if (clearError) setError('');
    setRefreshError('');
    setRefreshState('loading');
    // 立即让当前行/整批核对进入加载态；刷新期间不沿用旧版本结果，也不提前恢复提交。
    setLoadTick(value => value + 1);
    let fresh: ImportBatch;
    try { fresh = await onRefresh(); }
    catch (failure) {
      if (token !== refreshSeq.current || !mounted.current) return;
      refreshing.current = false;
      setRefreshState('failed');
      setRefreshError('刷新批次失败，未完成核对前不能提交：' + errorMessage(failure));
      return;
    }
    if (token !== refreshSeq.current || !mounted.current) return;
    if (fresh.status === 'COMMITTED') {
      refreshing.current = false;
      setRun(previous => ({ seq: previous.seq + 1, batch: fresh }));
      setLoadTick(value => value + 1);
      setUnresolved([]);
      setRefreshState('idle');
      setRefreshError('');
      return;
    }
    // 批次详情成功后再按原冲突查询重新核对；不能用当前筛选后的结果与自身比对来解除原冲突。
    const pendingChecks = mergeChecks(unresolvedRef.current, detectedRef.current);
    let verified: { remaining: ConflictCheck[]; error: string };
    try { verified = await verifyUnresolvedChecks(fresh, pendingChecks); }
    catch (failure) {
      verified = { remaining: pendingChecks, error: '重新核对原冲突行失败，未解决冲突仍保持禁止提交：' + errorMessage(failure) };
    }
    if (token !== refreshSeq.current || !mounted.current) return;
    refreshing.current = false;
    setUnresolved(verified.remaining);
    setRun(previous => ({ seq: previous.seq + 1, batch: fresh }));
    // 详情成功后才对同一版本重新读取当前行与整批快照，上一轮提前返回的结果不能直接放行。
    setLoadTick(value => value + 1);
    if (verified.error) {
      setRefreshState('failed');
      setRefreshError(verified.error);
    } else {
      setRefreshState('idle');
      setRefreshError('');
    }
  };
  const refreshAll = () => {
    if (committing) return;
    void runRefresh(true);
  };

  const commit = async () => {
    if (pending.current || refreshing.current || !gate.current.canCommit || !gate.current.audit) return;
    pending.current = true;
    setCommitting(true); setError('');
    try {
      const expected = gate.current.batch;
      const expectedAudit = gate.current.audit;
      const answer = await confirm({ title: '确认导入 ' + expected.ready + ' 条订单？',
        desc: '已核对整批 ' + expected.ready + ' 条可导入订单的会员备注与客户姓名，当前预览与核对结果一致。' +
          (skipped ? '本次只导入可导入行，其余 ' + skipped + ' 条会跳过。请核对重复单、异常和待关联订单。' : '确认后由服务器把预览中的订单写入商城订单库。'),
        okText: '确认导入' });
      if (!answer) return;
      const current = gate.current;
      if (refreshing.current || !current.canCommit || !current.audit || current.batch.id !== expected.id || current.audit.version !== expectedAudit.version) {
        setError('核对状态已变化，已撤销本次确认，请重新核对后再次确认。');
        void runRefresh(false);
        return;
      }
      // 确认弹窗打开期间批次版本可能变化：提交前重新读取批次详情，版本不一致则撤销确认并重新核对，由用户再次确认。
      let latest: ImportBatch;
      try { latest = await crm.importBatch(expected.id); }
      catch (failure) {
        setError('确认前无法核对批次版本，已撤销本次确认，请重新核对后再次确认：' + errorMessage(failure));
        void runRefresh(false);
        return;
      }
      if (latest.id !== expected.id || latest.status !== 'PREVIEW' || latest.version !== expectedAudit.version || latest.ready !== expected.ready) {
        setError(latest.status !== 'PREVIEW'
          ? '批次状态已变化，已撤销本次确认并重新核对。'
          : `批次版本已变化（原版本 ${expectedAudit.version}，当前版本 ${latest.version}），已撤销本次确认，请重新核对后再次确认。`);
        void runRefresh(false);
        return;
      }
      if (refreshing.current || !gate.current.canCommit || !gate.current.audit || gate.current.batch.version !== expected.version) {
        setError('核对状态已变化，已撤销本次确认，请重新核对后再次确认。');
        void runRefresh(false);
        return;
      }
      onUpdated(await crm.commitImport(expected, expectedAudit));
    } catch (failure) {
      setError(errorMessage(failure));
      if (!(failure instanceof ApiError) || [0, 409].includes(failure.httpStatus)) {
        toast.push('err', errorMessage(failure));
        void runRefresh(false);
      }
    } finally { pending.current = false; setCommitting(false); }
  };

  const showMemberNote = !!pageData && pageData.items.some(row => provided(row, 'memberNote'));
  return <section className="pd-card">
    <div className="pd-card-head">
      <div><h3 className="pd-sub">{committed ? '导入结果' : '导入预览'}</h3><p className="pd-hint pd-crm-break">{batchNow.fileName}</p></div>
      <div className="pd-actions">
        <button className="pd-btn" type="button" disabled={committing || refreshState === 'loading'} onClick={refreshAll}>刷新批次</button>
        <button className="pd-btn" type="button" disabled={committing} onClick={onNew}>上传另一份</button>
      </div>
    </div>
    <dl className="pd-crm-metrics">
      <div><dt>订单行数</dt><dd>{batchNow.total}</dd></div><div><dt>{committed ? '已导入' : '可导入'}</dt><dd>{committed ? batchNow.imported : batchNow.ready}</dd></div>
      <div><dt>重复订单</dt><dd>{batchNow.duplicate}</dd></div><div><dt>数据异常</dt><dd>{batchNow.invalid}</dd></div><div><dt>待关联</dt><dd>{batchNow.unmatched}</dd></div>
    </dl>
    <p className="pd-hint">{MEMBER_NOTE_HINT}</p>
    {committed && <p className="pd-notice" role="status">服务器确认导入 {batchNow.imported} 条，跳过 {skipped} 条。修正跳过的订单后可重新上传。</p>}
    {demo && <p className="pd-notice" role="status">当前为演示模式示例批次，仅供查看，不是实际文件上传解析结果。{DEMO_IMPORT_MESSAGE}</p>}
    {!committed && !demo && <p className="pd-hint">重复订单会跳过。异常行请修正原文件再上传；待关联行请按上述会员备注说明核对后，修正原文件并重新上传预览。本页不提供绕过会员备注规则的手工指定客户。</p>}
    {refreshState === 'loading' && <p className="pd-hint" role="status">正在刷新批次并重新核对，核对完成前不能提交导入…</p>}
    {refreshState === 'failed' && <CrmProblem message={refreshError || '刷新批次失败，请重试。'} retry={refreshAll} />}
    {auditEnabled && <>
      {audit.loading && <p className="pd-hint" role="status">正在核对整批可导入订单的会员备注与客户姓名…</p>}
      {audit.error && <CrmProblem message={audit.error} retry={audit.reload} />}
      {auditMismatch && <CrmProblem message="整批核对结果与当前批次不一致，请刷新批次重新核对。" retry={refreshAll} />}
      {audited && issues.length > 0 && <div className="pd-inline-error" role="alert">
        <b>以下异常订单禁止导入：</b>
        <ul>{issues.map(issue => <li key={issue.rowId}>{importIssueText(issue)}</li>)}</ul>
      </div>}
      {audited && issues.length === 0 && !blockedByConflict && previewReady && refreshState === 'idle' &&
        <p className="pd-hint">已核对整批 {batchNow.ready} 条可导入订单：会员备注均非空且去除首尾空格后与关联客户姓名一致，当前预览与核对结果一致。</p>}
      {audited && issues.length === 0 && !blockedByConflict && !previewReady && refreshState === 'idle' &&
        <p className="pd-hint" role="status">整批核对已完成，需当前预览加载成功并核对一致后才能提交导入。</p>}
    </>}
    {blockedByConflict && <div className="pd-inline-error" role="alert">
      <b>预览数据与整批核对结果不一致，禁止导入：</b>
      <ul>{conflicts.map(message => <li key={message}>{message}</li>)}</ul>
      <button type="button" className="pd-btn" disabled={committing || refreshState === 'loading'} onClick={refreshAll}>刷新并重新核对</button>
    </div>}
    {!committed && batchNow.unmatched > 0 && <div className="pd-row">
      <button className="pd-btn" disabled={committing} onClick={() => { setStatus('UNMATCHED'); setPage(1); }}>查看待关联订单（{batchNow.unmatched}）</button>
      <span className="pd-hint">待关联订单请按会员备注说明核对客户姓名后重新导入；未确认的订单会跳过。</span>
    </div>}
    {error && <CrmProblem message={error} />}
    <div className="pd-crm-preview-bar">
      <label>按处理状态筛选
        <select className="pd-select" value={status} disabled={committing} onChange={event => { setStatus(event.target.value as ImportRowStatus | ''); setPage(1); }}>
          <option value="">全部订单行</option>
          {Object.entries(IMPORT_ROW_STATUSES).filter(([key]) => committed ? key !== 'READY' : key !== 'IMPORTED').map(([key, label]) =>
            <option key={key} value={key}>{label}</option>)}
        </select>
      </label>
      {!committed && !demo && <button className="pd-btn primary" type="button" disabled={committing || !canCommit} onClick={commit}>{committing ? '正在提交…' : '导入可用订单'}</button>}
    </div>
    {rows.loading ? <Skeleton rows={3} /> : rows.error ? <CrmProblem message={rows.error} retry={rows.reload} /> : pageData?.items.length ? <>
      <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
        <thead><tr><th scope="col">订单编号 / 表格行</th><th scope="col">用户名称</th>{showMemberNote && <th scope="col">会员备注</th>}<th scope="col">关联客户</th><th scope="col">实付金额</th><th scope="col">状态 / 匹配依据</th></tr></thead>
        <tbody>{pageData.items.map(row => <tr key={row.id}>
          <td><div className="pd-member-copy"><b>{row.orderNumber || '未识别订单编号'}</b><small>第 {row.rowNumber} 行</small></div></td>
          <td><div className="pd-member-copy"><b><TemplateText value={row.memberName} /></b></div></td>
          {showMemberNote && <td><div className="pd-member-copy"><TemplateText value={row.memberNote} /></div></td>}
          <td><div className="pd-member-copy"><b>{row.customerName || '未关联客户'}</b></div></td>
          <td>{row.paidAmountFen === null ? '—' : formatFen(row.paidAmountFen)}</td>
          <td><div className="pd-member-copy"><b>{IMPORT_ROW_STATUSES[row.status]}</b>{matchHint(row) && <small>{matchHint(row)}</small>}</div></td>
        </tr>)}</tbody>
      </table></div>
      <CrmPages page={pageData.page} total={pageData.total} onPage={setPage} />
    </> : <Empty title="没有符合条件的订单行" />}
  </section>;
}
