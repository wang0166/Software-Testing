import { classifyCrmFailure, CRM_PAGE_SIZE, type CrmFailureKind } from '../api/crm';

const currency = new Intl.NumberFormat('zh-CN', { style: 'currency', currency: 'CNY' });
const dateTime = new Intl.DateTimeFormat('zh-CN', { timeZone: 'Asia/Shanghai', dateStyle: 'short', timeStyle: 'short' });

export function formatFen(value: number) {
  return currency.format(value / 100);
}
export function formatCrmTime(value: string) {
  const instant = new Date(value);
  return Number.isNaN(instant.getTime()) ? value : dateTime.format(instant);
}
export function formatCrmDate(value: string | null) {
  if (!value) return '—';
  const instant = new Date(value);
  return Number.isNaN(instant.getTime()) ? value : new Intl.DateTimeFormat('zh-CN', { timeZone: 'Asia/Shanghai', dateStyle: 'medium' }).format(instant);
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

// 403 无权限与 404 未部署必须分开说明，不能合成一句“记录不存在或接口尚未部署”。
const FAILURES: Record<CrmFailureKind, { title: string; hint: string; showDetail: boolean }> = {
  permission: {
    title: '当前账号缺少此页面的权限',
    hint: '这不是“没有数据”。请让后端为 ADMIN 补齐对应权限（如 crm:read、crm:benefit:write、crm:revenue:read），或核对管理员数据范围后重试。',
    showDetail: false,
  },
  missing: {
    title: '该接口尚未部署',
    hint: '后端暂未提供此接口，页面先不展示数据；接口上线后无需前端改版即可使用。',
    showDetail: false,
  },
  conflict: {
    title: '数据已被其他操作修改',
    hint: '请刷新后核对最新内容，再用新版本重新提交。',
    showDetail: true,
  },
  offline: {
    title: '网络异常，未取得结果',
    hint: '请检查网络或后端服务是否可用，再重试。',
    showDetail: true,
  },
  other: {
    title: '未能加载数据',
    hint: '请稍后重试；若持续失败，请把下方提示发给后端核对。',
    showDetail: true,
  },
};

/** 局部状态说明：不占满整页，筛选和已加载区域保持可用。 */
export function CrmState({ error, context, retry }: { error: unknown; context: string; retry?: () => void }) {
  const kind = classifyCrmFailure(error);
  const text = FAILURES[kind];
  return <div className={'pd-crm-state ' + kind} role="status">
    <div className="pd-crm-state-copy">
      <b>{context}：{text.title}</b>
      <p>{text.hint}</p>
      {text.showDetail && <p className="pd-hint">{errorMessage(error)}</p>}
    </div>
    {retry && <button type="button" className="pd-btn" onClick={retry}>重试</button>}
  </div>;
}
