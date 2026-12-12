import { useState } from 'react';
import { contracts, type ContractFile } from '../api/contractReviewApi';
import { useAsync } from '../hooks/hooks';

export function ContractReviews() {
  const [page, setPage] = useState(1);
  const [notes, setNotes] = useState<Record<number, string>>({});
  const [busy, setBusy] = useState<number | null>(null);
  const [message, setMessage] = useState('');
  const list = useAsync(() => contracts.pending(page), [page]);

  async function review(file: ContractFile, decision: 'APPROVE' | 'REJECT') {
    const reason = (notes[file.id] ?? '').trim();
    if (decision === 'REJECT' && !reason) { setMessage('驳回时请填写补充材料要求'); return; }
    setBusy(file.id); setMessage('');
    try {
      await contracts.review(file, decision, reason);
      setMessage(decision === 'APPROVE' ? '材料已审核归档' : '已退回，请员工补充材料');
      list.reload();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : '审核失败');
      list.reload();
    } finally { setBusy(null); }
  }

  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>劳动合同材料审核</h2><p>核对员工上传的合同文件，审核通过后归档，驳回时说明需要补充的材料。</p></div></div>
    <section className="pd-card">
      <div className="pd-card-head"><h3 className="pd-sub">待审核材料 {list.data ? `(${list.data.total})` : ''}</h3>
        <button className="pd-btn" onClick={list.reload}>刷新</button></div>
      {message && <p role="status">{message}</p>}
      {list.loading && <p>正在加载…</p>}
      {list.error && <p role="alert">{list.error}</p>}
      {!list.loading && !list.error && !list.data?.items.length && <p>暂无待审核合同材料</p>}
      {list.data?.items.map(file => <article className="pd-card" key={file.id}>
        <h4>{file.fileName}</h4>
        <p>员工 ID：{file.employeeId} · 上传人：{file.uploadedByName} · 上传时间：{new Date(file.uploadedAt).toLocaleString('zh-CN')}</p>
        {contracts.fileUrl(file) && <p><a href={contracts.fileUrl(file)} target="_blank" rel="noopener noreferrer">查看/下载合同文件</a></p>}
        {!contracts.fileUrl(file) && <p>演示模式无真实文件</p>}
        <label>审核意见
          <textarea className="pd-input" maxLength={1000} value={notes[file.id] ?? ''}
            onChange={event => setNotes({ ...notes, [file.id]: event.target.value })}
            placeholder="驳回时填写需补充的材料" /></label>
        <div className="pd-actions">
          <button className="pd-btn primary" disabled={busy !== null} onClick={() => review(file, 'APPROVE')}>审核通过并归档</button>
          <button className="pd-btn" disabled={busy !== null} onClick={() => review(file, 'REJECT')}>驳回并要求补充</button>
        </div>
      </article>)}
      <div className="pd-actions">
        <button className="pd-btn" disabled={page <= 1} onClick={() => setPage(page - 1)}>上一页</button>
        <span>第 {page} 页</span>
        <button className="pd-btn" disabled={!list.data || page * 20 >= list.data.total} onClick={() => setPage(page + 1)}>下一页</button>
      </div>
    </section>
  </div>;
}
