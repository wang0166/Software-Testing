import { CRM_PAGE_SIZE } from '../api/crm';

const currency = new Intl.NumberFormat('zh-CN', { style: 'currency', currency: 'CNY' });
const dateTime = new Intl.DateTimeFormat('zh-CN', { timeZone: 'Asia/Shanghai', dateStyle: 'short', timeStyle: 'short' });

export function formatFen(value: number) {
  return currency.format(value / 100);
}
export function formatCrmTime(value: string) {
  const instant = new Date(value);
  return Number.isNaN(instant.getTime()) ? value : dateTime.format(instant);
}
export function localMonth() {
  const parts = new Intl.DateTimeFormat('en', { timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit' }).formatToParts(new Date());
  return parts.find(part => part.type === 'year')!.value + '-' + parts.find(part => part.type === 'month')!.value;
}
export function errorMessage(error: unknown) {
  return error instanceof Error ? error.message : '操作失败，请稍后重试';
}
export function CrmProblem({ message, retry }: { message: string; retry?: () => void }) {
  return <div className="pd-inline-error pd-row" role="alert"><span>{message}</span>{retry && <button type="button" className="pd-btn" onClick={retry}>重试</button>}</div>;
}
export function CrmPages({ page, total, onPage }: { page: number; total: number; onPage: (page: number) => void }) {
  const pages = Math.max(1, Math.ceil(total / CRM_PAGE_SIZE));
  if (pages < 2 && page === 1) return null;
  return <div className="pd-pagination">
    <span>第 {page} / {pages} 页 · 共 {total} 条</span>
    <div className="pd-actions">
      <button type="button" className="pd-btn" disabled={page <= 1} onClick={() => onPage(page - 1)}>上一页</button>
      <button type="button" className="pd-btn" disabled={page >= pages} onClick={() => onPage(page + 1)}>下一页</button>
    </div>
  </div>;
}
