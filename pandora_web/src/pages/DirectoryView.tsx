import { useRef, useState, type ReactNode } from 'react';
import { Empty, Modal, Skeleton } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { CrmPages, CrmProblem, errorMessage } from './CrmView';
import type { Candidate } from '../api/directory';

type Filters = Record<string, string>;
type Page<T> = { items: T[]; page: number; total: number };
type Result<T> = ReturnType<typeof useAsync<T>>;
export function useRecords<T>(load: (filters: Filters, page: number) => Promise<Page<T>>) {
  const [filters, setFilters] = useState<Filters>({});
  const [page, setPage] = useState(1);
  const result = useAsync(() => load(filters, page), [filters, page]);
  return { ...result, setPage, search: (values: Filters) => { setPage(1); setFilters(values); } };
}

export function FiltersBar({ search, placeholder, children }: {
  search: (filters: Filters) => void; placeholder?: string; children?: ReactNode;
}) {
  const [error, setError] = useState('');
  return <>
    <form className="pd-crm-filters" onSubmit={event => {
      event.preventDefault();
      const filters = Object.fromEntries(new FormData(event.currentTarget)) as Filters;
      if (filters.from && filters.to && filters.from > filters.to) { setError('开始日期不能晚于结束日期'); return; }
      setError(''); search(filters);
    }} onReset={() => { setError(''); search({}); }}>
      {placeholder && <label>关键词<input className="pd-input" name="keyword" placeholder={placeholder} maxLength={200} /></label>}
      {children}
      <div className="pd-actions"><button className="pd-btn primary">查询</button><button className="pd-btn" type="reset">重置</button></div>
    </form>
    {error && <CrmProblem message={error} />}
  </>;
}

export function Switch({ labels, active, change, title }: {
  labels: Record<string, string>; active: string; change: (key: string) => void; title: string;
}) {
  return <div role="group" aria-label={title} className="pd-crm-switch">
    {Object.entries(labels).map(([key, label]) => <button type="button" key={key}
      className={'pd-btn' + (active === key ? ' primary' : '')} aria-pressed={active === key} onClick={() => change(key)}>{label}</button>)}
  </div>;
}

export function Loaded<T>({ result, children }: { result: Result<T>; children: (value: T) => ReactNode }) {
  if (result.loading) return <Skeleton rows={3} />;
  if (result.error) return <CrmProblem message={result.error} retry={result.reload} />;
  return result.data == null ? null : <>{children(result.data)}</>;
}

export function Records<T>({ result, headers, row, empty }: {
  result: Result<Page<T>> & { setPage: (n: number) => void }; headers: string[]; row: (item: T) => ReactNode[]; empty: string;
}) {
  return <Loaded result={result}>{data => <>
    {data.items.length ? <div className="pd-scroll-x"><table className="pd-table pd-crm-table pd-directory-table">
      <thead><tr>{headers.map(label => <th key={label} scope="col">{label}</th>)}</tr></thead>
      <tbody>{data.items.map((item, index) => <tr key={index}>{row(item).map((value, i) => <td key={i}>{value ?? '—'}</td>)}</tr>)}</tbody>
    </table></div> : <Empty title={empty} />}
    <CrmPages page={data.page} total={data.total} onPage={result.setPage} />
  </>}</Loaded>;
}

export function Facts({ values }: { values: Record<string, ReactNode> }) {
  return <dl className="pd-record-details">{Object.entries(values).map(([label, value]) =>
    <div key={label}><dt>{label}</dt><dd>{value === '' || value == null ? '—' : value}</dd></div>)}</dl>;
}

export function Editor({ title, close, save, submit, children }: {
  title: string; close: () => void; save: () => Promise<void>; submit: string; children: ReactNode;
}) {
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const pending = useRef(false);
  return <Modal title={title} onClose={busy ? undefined : close}>
    <form className="pd-form" onChange={() => setError('')} onSubmit={async event => {
      event.preventDefault();
      if (pending.current) return;
      pending.current = true; setBusy(true); setError('');
      try { await save(); } catch (e) { setError(errorMessage(e)); }
      finally { pending.current = false; setBusy(false); }
    }}>
      <fieldset className="pd-editor-fields" disabled={busy}>{children}</fieldset>
      {error && <CrmProblem message={error} />}
      <div className="pd-actions"><button type="button" className="pd-btn" onClick={close} disabled={busy}>取消</button>
        <button className="pd-btn primary" disabled={busy}>{busy ? '处理中…' : submit}</button></div>
    </form>
  </Modal>;
}

export function Candidates({ load, selected, choose }: {
  load: (keyword: string, page: number) => Promise<Page<Candidate>>; selected: Candidate[]; choose: (value: Candidate) => void;
}) {
  const [keyword, setKeyword] = useState('');
  const [page, setPage] = useState(1);
  const result = useAsync(() => load(keyword, page), [keyword, page]);
  return <>
    <label>搜索候选项<input className="pd-input" maxLength={100} value={keyword} onKeyDown={e => { if (e.key === 'Enter') e.preventDefault(); }}
      onChange={e => { setPage(1); setKeyword(e.target.value); }} /></label>
    <Loaded result={result}>{data => <>
      <div className="pd-directory-choices">
        {data.items.map(item => <button type="button" key={item.id} aria-pressed={selected.some(s => s.id === item.id)}
          onClick={() => choose(item)}>{item.label} <small>{item.detail} · {item.id}</small></button>)}
        {!data.items.length && <p className="pd-hint">没有符合条件的候选项</p>}
      </div>
      <CrmPages page={page} total={data.total} onPage={setPage} />
    </>}</Loaded>
  </>;
}
