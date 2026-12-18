import { useRef, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import { crm, IMPORT_FILE_LIMIT_MB, IMPORT_ROW_STATUSES, type ImportBatch, type ImportRow, type ImportRowStatus } from '../api/crm';
import { ApiError } from '../api/http';
import { Empty, Modal, Skeleton, useConfirm, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { CrmPages, CrmProblem, errorMessage, formatFen } from './CrmView';

const matchLabels: Record<string, string> = { VERIFIED_MEMBER: '已核验会员', MANUAL: '人工确认', CANDIDATE: '待核对候选', NONE: '无匹配' };

function matchHint(row: ImportRow) {
  return [matchLabels[row.matchType], ...row.matchReasons, row.message].filter(Boolean).join(' · ');
}

export function MallImports() {
  const [query, setQuery] = useSearchParams();
  const id = query.get('batch') ?? '';
  return <div className="pd-crm-page">
    {id ? <BatchPanel key={id} id={id} onNew={() => setQuery({ tab: 'import' })} /> : <UploadPanel onReady={batch => setQuery({ tab: 'import', batch: batch.id })} />}
  </div>;
}

function UploadPanel({ onReady }: { onReady: (batch: ImportBatch) => void }) {
  const [file, setFile] = useState<File | null>(null);
  const [error, setError] = useState('');
  const [uploading, setUploading] = useState(false);
  const pending = useRef(false);
  const preview = async () => {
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
      <label>商城订单 Excel
        <input type="file" className="pd-input pd-crm-file" accept=".xlsx" disabled={uploading} required onChange={event => {
          setFile(event.target.files?.[0] ?? null); setError('');
        }} aria-describedby="crm-upload-hint" />
      </label>
      <p id="crm-upload-hint" className="pd-hint">使用「宇宙大爆炸和星球大战订单」模板，选择不超过 {IMPORT_FILE_LIMIT_MB} MB 的 .xlsx 文件。预览时系统根据已有会员绑定匹配客户，姓名和电话只用于推荐候选，待关联订单需人工确认。</p>
      {error && <CrmProblem message={error} />}
      <div className="pd-actions"><button className="pd-btn primary" type="submit" disabled={!file || uploading}>{uploading ? '正在解析…' : '上传并预览'}</button></div>
    </form>
  </section>;
}

function BatchPanel({ id, onNew }: { id: string; onNew: () => void }) {
  const batch = useAsync(() => crm.importBatch(id), [id]);
  if (batch.loading) return <section className="pd-card"><Skeleton rows={4} /></section>;
  if (batch.error) return <section className="pd-card"><CrmProblem message={batch.error} retry={batch.reload} /><button className="pd-btn" onClick={onNew}>重新选择文件</button></section>;
  if (!batch.data) return null;
  return <ImportPreview key={batch.data.status} batch={batch.data} onNew={onNew} onUpdated={value => batch.setData(value)} onRefresh={batch.reload} />;
}

function ImportPreview({ batch, onNew, onUpdated, onRefresh }: {
  batch: ImportBatch; onNew: () => void; onUpdated: (value: ImportBatch) => void; onRefresh: () => void;
}) {
  const [status, setStatus] = useState<ImportRowStatus | ''>('');
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<ImportRow | null>(null);
  const [committing, setCommitting] = useState(false);
  const [error, setError] = useState('');
  const pending = useRef(false);
  const rows = useAsync(() => crm.importRows(batch.id, status, page), [batch.id, batch.version, status, page]);
  const { confirm } = useConfirm();
  const toast = useToast();
  const committed = batch.status === 'COMMITTED';
  const skipped = batch.duplicate + batch.invalid + batch.unmatched;
  const canCommit = !committed && !!batch.ready && !!rows.data && !rows.loading && !rows.error;

  const commit = async () => {
    if (pending.current || !canCommit || selected) return;
    pending.current = true;
    setCommitting(true); setError('');
    try {
      const answer = await confirm({ title: '确认导入 ' + batch.ready + ' 条订单？',
        desc: skipped ? '本次只导入可导入行，其余 ' + skipped + ' 条会跳过。请核对重复单、异常和待关联订单。' : '确认后由服务器把预览中的订单写入商城订单库。',
        okText: '确认导入' });
      if (!answer) return;
      onUpdated(await crm.commitImport(batch));
    } catch (failure) {
      setError(errorMessage(failure));
      if (!(failure instanceof ApiError) || [0, 409].includes(failure.httpStatus)) {
        toast.push('err', errorMessage(failure));
        onRefresh();
      }
    } finally { pending.current = false; setCommitting(false); }
  };

  return <section className="pd-card">
    <div className="pd-card-head">
      <div><h3 className="pd-sub">{committed ? '导入结果' : '导入预览'}</h3><p className="pd-hint pd-crm-break">{batch.fileName}</p></div>
      <div className="pd-actions">
        <button className="pd-btn" type="button" disabled={committing} onClick={onRefresh}>刷新批次</button>
        <button className="pd-btn" type="button" disabled={committing} onClick={onNew}>上传另一份</button>
      </div>
    </div>
    <dl className="pd-crm-metrics">
      <div><dt>订单行数</dt><dd>{batch.total}</dd></div><div><dt>{committed ? '已导入' : '可导入'}</dt><dd>{committed ? batch.imported : batch.ready}</dd></div>
      <div><dt>重复订单</dt><dd>{batch.duplicate}</dd></div><div><dt>数据异常</dt><dd>{batch.invalid}</dd></div><div><dt>待关联</dt><dd>{batch.unmatched}</dd></div>
    </dl>
    {committed ? <p className="pd-notice" role="status">服务器确认导入 {batch.imported} 条，跳过 {skipped} 条。修正跳过的订单后可重新上传。</p>
      : <p className="pd-hint">重复订单会跳过。异常行请修正原文件再上传，待关联行可在下方逐条确认客户。</p>}
    {!committed && batch.unmatched > 0 && <div className="pd-row">
      <button className="pd-btn" disabled={committing} onClick={() => { setStatus('UNMATCHED'); setPage(1); }}>核对待关联订单（{batch.unmatched}）</button>
      <span className="pd-hint">未确认的订单会跳过</span>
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
      {!committed && <button className="pd-btn primary" type="button" disabled={committing || !canCommit} onClick={commit}>{committing ? '正在提交…' : '导入可用订单'}</button>}
    </div>
    {rows.loading ? <Skeleton rows={3} /> : rows.error ? <CrmProblem message={rows.error} retry={rows.reload} /> : rows.data?.items.length ? <>
      <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
        <thead><tr><th scope="col">订单 / 表格行</th><th scope="col">会员 / 客户</th><th scope="col">实付</th><th scope="col">状态 / 匹配依据</th></tr></thead>
        <tbody>{rows.data.items.map(row => <tr key={row.id}>
          <td><div className="pd-member-copy"><b>{row.orderNumber || '未识别订单编号'}</b><small>第 {row.rowNumber} 行</small></div>
            {!committed && row.status === 'UNMATCHED' && <button type="button" className="pd-btn text" disabled={committing} onClick={() => setSelected(row)}>关联客户</button>}
          </td>
          <td><div className="pd-member-copy"><b>{row.memberName || '—'}</b><small>{row.customerName ? row.customerName + (row.customerId ? '（' + row.customerId + '）' : '') : '未关联客户'}</small></div></td>
          <td>{row.paidAmountFen === null ? '—' : formatFen(row.paidAmountFen)}</td>
          <td><div className="pd-member-copy"><b>{IMPORT_ROW_STATUSES[row.status]}</b>{matchHint(row) && <small>{matchHint(row)}</small>}</div></td>
        </tr>)}</tbody>
      </table></div>
      <CrmPages page={page} total={rows.data.total} onPage={setPage} />
    </> : <Empty title="没有符合条件的订单行" />}
    {selected && <MatchCustomer batch={batch} row={selected} onClose={() => setSelected(null)} onUpdated={value => {
      setSelected(null);
      setError('');
      if (status === 'UNMATCHED') {
        if (!value.unmatched) setStatus('');
        if (rows.data?.items.length === 1 && page > 1) setPage(page - 1);
      }
      onUpdated(value);
    }} onConflict={() => { setSelected(null); onRefresh(); }} />}
  </section>;
}

function MatchCustomer({ batch, row, onClose, onUpdated, onConflict }: {
  batch: ImportBatch; row: ImportRow; onClose: () => void; onUpdated: (batch: ImportBatch) => void; onConflict: () => void;
}) {
  const [keyword, setKeyword] = useState('');
  const [applied, setApplied] = useState('');
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState('');
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const pending = useRef(false);
  const toast = useToast();
  const result = useAsync(() => crm.importCandidates(batch.id, row.id, applied, page), [batch.id, row.id, applied, page]);
  const canLink = keyword.trim() === applied && selected && !result.loading && !result.error && result.data?.items.some(candidate => candidate.id === selected);

  const link = async () => {
    if (!canLink || pending.current) return;
    pending.current = true;
    setSaving(true); setError('');
    try {
      const updated = await crm.linkImportRow(batch, row.id, selected);
      toast.push('ok', '第 ' + row.rowNumber + ' 行已确认客户，提交导入后生效');
      onUpdated(updated);
    }
    catch (failure) {
      setError(errorMessage(failure));
      if (!(failure instanceof ApiError) || [0, 409].includes(failure.httpStatus)) {
        toast.push('err', errorMessage(failure));
        onConflict();
      }
    } finally { pending.current = false; setSaving(false); }
  };

  return <Modal title="关联订单客户" onClose={() => !pending.current && onClose()} footer={<div className="pd-actions">
    <button className="pd-btn" type="button" disabled={saving} onClick={onClose}>取消</button>
    <button className="pd-btn primary" type="button" disabled={!canLink || saving} onClick={link}>{saving ? '关联中…' : '确认关联'}</button>
  </div>}>
    <p className="pd-hint">订单 {row.orderNumber || '未识别编号'} · 模板第 {row.rowNumber} 行</p>
    <div className="pd-notice pd-crm-break">
      <b>商城用户　{row.memberName || '未提供'}</b>
      <p>{matchHint(row) || '尚无可信的会员绑定，请核实下单客户。'}</p>
      <p>收货人可能代收。确认只关联这笔订单，不会绑定整个商城会员。</p>
    </div>
    <form className="pd-crm-filters" onSubmit={event => {
      event.preventDefault(); setSelected('');
      if (keyword.trim() === applied && page === 1) result.reload();
      else { setApplied(keyword.trim()); setPage(1); }
    }}>
      <label>搜索候选客户<input className="pd-input" maxLength={80} value={keyword} disabled={saving} onChange={event => { setSelected(''); setKeyword(event.target.value); }} /></label>
      <button className="pd-btn" type="submit" disabled={saving}>查询候选</button>
    </form>
    {result.loading ? <Skeleton rows={3} /> : result.error ? <CrmProblem message={result.error} retry={result.reload} /> : result.data?.items.length ? <>
      <fieldset className="pd-form-section pd-crm-candidates" disabled={saving}><legend>{applied ? '搜索结果' : '候选客户与匹配依据'}</legend>
        {result.data.items.map(candidate => <label key={candidate.id}>
          <input type="radio" name="import-customer" checked={selected === candidate.id} onChange={() => setSelected(candidate.id)} />
          <span>{candidate.name}（{candidate.id}）<small>{[candidate.label, ...candidate.matchReasons].filter(Boolean).join(' · ') || '请核对客户身份'}</small></span>
        </label>)}
      </fieldset>
      {!saving && <CrmPages page={page} total={result.data.total} onPage={value => { setSelected(''); setPage(value); }} />}
    </> : <Empty title="没有可关联客户" hint="可按客户名称或编号查询。尚未建档时，请先在客户管理中查重建档，再从导入批次继续核对。" />}
    {error && <CrmProblem message={error} />}
  </Modal>;
}
