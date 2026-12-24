import { CRM_PAGE_SIZE } from '../api/crm';

const currency = new Intl.NumberFormat('zh-CN', { style: 'currency', currency: 'CNY' });
const dateTime = new Intl.DateTimeFormat('zh-CN', { timeZone: 'Asia/Shanghai', dateStyle: 'short', timeStyle: 'short' });

export function formatFen(value: number) {
  return currency.format(value / 100);
}
// 商城模板字段缺值统一显示「—」，不推算、不用其他字段补齐。
export function templateText(value?: string | null) {
  return value == null || value.trim() === '' ? '—' : value;
}
// 原文（如会员备注）保留首尾空格便于核对；空串/未返回显示「—」，仅空白给出明确提示。
export function originalText(value?: string | null) {
  if (value == null || value === '') return '—';
  if (value.trim() === '') return '（仅空格）';
  return value;
}
export function TemplateText({ value }: { value?: string | null }) {
  return <span style={{ whiteSpace: 'pre-wrap' }}>{originalText(value)}</span>;
}
export function formatCrmTime(value: string) {
  const instant = new Date(value);
  return Number.isNaN(instant.getTime()) ? value : dateTime.format(instant);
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
