import { ApiError, isMock, request, requestFile, requestPage } from './http';

export const CRM_ACCESS = {
  services: ['crm:service:review'],
  finance: ['crm:offline-order:review', 'crm:revenue:read'],
  imports: ['crm:mall-import:write'],
} as const;

export const SERVICE_TYPES = {
  BENEFIT_CONFIG: '权益补发',
  REDEMPTION_REVERSAL: '核销纠错',
  TICKET_RENEWAL: '年卡续期',
} as const;
export const REVIEW_STATUSES = { PENDING: '待审核', APPROVED: '已通过', REJECTED: '已驳回' } as const;
export const IMPORT_ROW_STATUSES = { READY: '可导入', DUPLICATE: '重复订单', INVALID: '数据异常', UNMATCHED: '待关联', IMPORTED: '已导入' } as const;
export const CRM_PAGE_SIZE = 20;
export const IMPORT_FILE_LIMIT_MB = 15;
export const REVIEW_NOTE_LIMIT = 200;

export type ReviewKind = 'service' | 'order';
export type ReviewType = keyof typeof SERVICE_TYPES;
export type ReviewStatus = keyof typeof REVIEW_STATUSES;
export type ReviewDecision = 'APPROVE' | 'REJECT';
export type ImportRowStatus = keyof typeof IMPORT_ROW_STATUSES;
type ReviewFilter = { page: number; keyword?: string; status?: ReviewStatus | ''; type?: ReviewType | '' };

export interface ReviewRow {
  id: string; title: string; customerName: string; submitterName: string; submittedAt: string;
  status: ReviewStatus; type: ReviewType | null; amountFen: number | null; orderNumber: string | null;
}
export interface ReviewDetail extends ReviewRow {
  version: number; reason: string; targetId?: string; targetSummary: string;
  history: { action: string; operatorName: string; at: string; note: string; source?: string }[];
  attachments: { id: string; fileName: string }[];
}
export interface RevenueSummary { month: string; totalAmountFen: number; orderCount: number; byBusinessFen: Record<string, number> }
export interface ImportBatch {
  id: string; fileName: string; status: 'PREVIEW' | 'COMMITTED'; version: number;
  total: number; ready: number; duplicate: number; invalid: number; unmatched: number; imported: number;
}
export interface ImportRow {
  id: string; rowNumber: number; orderNumber: string; memberName: string; customerName: string | null;
  paidAmountFen: number | null; status: ImportRowStatus; message: string;
}

const reviewPaths = { service: '/crm/service-requests', order: '/crm/offline-orders' };
const importPath = '/crm/mall-imports';
const REVENUE_MONTH = /^\d{4}-(0[1-9]|1[0-2])$/;

function isObject(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === 'object' && !Array.isArray(value);
}
function hasKey<T extends object>(values: T, key: unknown): key is keyof T {
  return typeof key === 'string' && Object.prototype.hasOwnProperty.call(values, key);
}
function isInteger(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value);
}
function isCount(value: unknown): value is number {
  return isInteger(value) && value >= 0;
}
function isLabel(value: unknown): value is string {
  return typeof value === 'string' && !!value.trim();
}
function idValue(value: unknown): string {
  if (typeof value !== 'string' && !isCount(value)) return '';
  const id = String(value);
  return /^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/.test(id) ? id : '';
}
function itemPath(base: string, id: string) {
  if (!idValue(id)) throw new Error('记录编号无效');
  return base + '/' + encodeURIComponent(id);
}
function requireRealMode() {
  if (isMock()) throw new Error('此业务功能需要连接真实后端，请用标准模式登录');
}
async function business<T>(operation: () => Promise<T>): Promise<T> {
  requireRealMode();
  try { return await operation(); }
  catch (error) {
    if (error instanceof ApiError && [404, 405, 501].includes(error.httpStatus)) {
      const hint = error.httpStatus === 404 ? '记录不存在或接口尚未部署' : '后端暂未支持此操作';
      throw new ApiError(error.httpStatus, error.code, hint + '，请核对业务接口版本。');
    }
    throw error;
  }
}
function post<T>(path: string, payload: unknown, method: 'POST' | 'PUT' = 'POST') {
  return business(() => request<T>(path, { method, body: JSON.stringify(payload) }));
}
function get<T>(path: string) {
  return business(() => request<T>(path, { cache: 'no-store' }));
}
async function pageOf<T>(path: string, query: URLSearchParams, page: number, map: (value: unknown) => T) {
  query.set('page', String(page));
  query.set('size', String(CRM_PAGE_SIZE));
  const data = await business(() => requestPage<unknown>(path + '?' + query, { cache: 'no-store' }));
  if (data.page !== page || data.size !== CRM_PAGE_SIZE || data.items.length !== Math.min(data.size, Math.max(0, data.total - (page - 1) * data.size))) {
    throw new Error('分页结果与请求不一致，请刷新重试');
  }
  return { ...data, items: data.items.map(map) };
}
function reviewRow(value: unknown, kind: ReviewKind): ReviewRow {
  if (!isObject(value) || !isLabel(value.title) || !isLabel(value.customerName) || !isLabel(value.submitterName) ||
      !isLabel(value.submittedAt) || !hasKey(REVIEW_STATUSES, value.status)) throw new Error('审核记录字段不完整');
  const id = idValue(value.id);
  if (!id) throw new Error('审核记录编号无效');
  if (kind === 'order') {
    if (!isLabel(value.orderNumber) || !isCount(value.amountFen)) throw new Error('线下订单缺少有效订单编号或金额');
    return { id, title: value.title, customerName: value.customerName, submitterName: value.submitterName,
      submittedAt: value.submittedAt, status: value.status, type: null, amountFen: value.amountFen, orderNumber: value.orderNumber };
  }
  if (!hasKey(SERVICE_TYPES, value.type)) throw new Error('客户服务申请类型无效');
  return { id, title: value.title, customerName: value.customerName, submitterName: value.submitterName,
    submittedAt: value.submittedAt, status: value.status, type: value.type, amountFen: null, orderNumber: null };
}
function reviewDetail(value: unknown, kind: ReviewKind, id: string): ReviewDetail {
  const item = reviewRow(value, kind);
  if (!isObject(value) || item.id !== id || !isCount(value.version) || !isLabel(value.targetSummary) ||
      typeof value.reason !== 'string' || !Array.isArray(value.history) || !Array.isArray(value.attachments)) throw new Error('审核详情与当前记录不一致或资料不完整');
  const history = value.history.map(entry => {
    if (!isObject(entry) || !isLabel(entry.action) || !isLabel(entry.operatorName) || !isLabel(entry.at) ||
        typeof entry.note !== 'string') throw new Error('审核记录格式不完整');
    return { action: entry.action, operatorName: entry.operatorName, at: entry.at, note: entry.note,
      source: isLabel(entry.source) ? entry.source : undefined };
  });
  const attachments = value.attachments.map(entry => {
    if (!isObject(entry) || !isLabel(entry.fileName)) throw new Error('附件资料不完整');
    const attachmentId = idValue(entry.id);
    if (!attachmentId) throw new Error('附件编号无效');
    return { id: attachmentId, fileName: entry.fileName };
  });
  return { ...item, version: value.version, targetId: typeof value.targetId === 'string' ? value.targetId : undefined,
    targetSummary: value.targetSummary, reason: value.reason, history, attachments };
}
function importBatch(value: unknown, id?: string): ImportBatch {
  const invalid = '导入批次的编号、状态或统计数据不完整，请重新核对';
  if (!isObject(value) || !isLabel(value.fileName) || (value.status !== 'PREVIEW' && value.status !== 'COMMITTED') ||
      !isCount(value.version) || !isCount(value.total) || !isCount(value.ready) || !isCount(value.duplicate) ||
      !isCount(value.invalid) || !isCount(value.unmatched) || !isCount(value.imported)) throw new Error(invalid);
  const batchId = idValue(value.id);
  if (!batchId || (id && batchId !== id) || value.ready + value.duplicate + value.invalid + value.unmatched !== value.total ||
      (value.status === 'PREVIEW' && value.imported !== 0) || (value.status === 'COMMITTED' && value.ready !== value.imported)) throw new Error(invalid);
  return { id: batchId, fileName: value.fileName, status: value.status, version: value.version,
    total: value.total, ready: value.ready, duplicate: value.duplicate, invalid: value.invalid, unmatched: value.unmatched, imported: value.imported };
}
function importRow(value: unknown): ImportRow {
  if (!isObject(value) || !isCount(value.rowNumber) || value.rowNumber < 2 || typeof value.orderNumber !== 'string' ||
      typeof value.memberName !== 'string' || !hasKey(IMPORT_ROW_STATUSES, value.status) || typeof value.message !== 'string' ||
      (value.paidAmountFen !== null && !isCount(value.paidAmountFen)) || (value.customerName !== null && !isLabel(value.customerName))) {
    throw new Error('导入预览行格式不完整');
  }
  const id = idValue(value.id);
  if (!id) throw new Error('导入行编号无效');
  if (['READY', 'IMPORTED'].includes(value.status) && (!isLabel(value.orderNumber) || value.paidAmountFen === null || value.customerName === null)) {
    throw new Error('可导入行缺少订单、实付金额或客户归属');
  }
  return { id, rowNumber: value.rowNumber, orderNumber: value.orderNumber, memberName: value.memberName,
    customerName: value.customerName, paidAmountFen: value.paidAmountFen, status: value.status, message: value.message };
}

export const crm = {
  async reviewList(kind: ReviewKind, filter: ReviewFilter) {
    const query = new URLSearchParams();
    if (filter.status) query.set('status', filter.status);
    if (filter.keyword?.trim()) query.set('keyword', filter.keyword.trim());
    if (kind === 'service' && filter.type) query.set('type', filter.type);
    return pageOf(reviewPaths[kind], query, filter.page, value => {
      const row = reviewRow(value, kind);
      if ((filter.status && row.status !== filter.status) || (kind === 'service' && filter.type && row.type !== filter.type)) {
        throw new Error('审核结果与筛选条件不一致，请核对后端筛选');
      }
      return row;
    });
  },
  async reviewDetail(kind: ReviewKind, id: string) {
    return reviewDetail(await get(itemPath(reviewPaths[kind], id)), kind, id);
  },
  async review(kind: ReviewKind, id: string, version: number, decision: ReviewDecision, note: string,
    details: { quantity?: number; benefitName?: string; validUntil?: string } = {}) {
    const reason = note.trim();
    if (decision === 'REJECT' && !reason) throw new Error('请填写驳回理由');
    if (reason.length > REVIEW_NOTE_LIMIT) throw new Error('审核意见最多 200 字');
    const result = await post<unknown>(itemPath(reviewPaths[kind], id) + '/review', { version, decision, reason, ...details });
    if (!isObject(result) || idValue(result.id) !== id || result.status !== (decision === 'APPROVE' ? 'APPROVED' : 'REJECTED') ||
        !isCount(result.version) || result.version <= version) throw new Error('审批结果未能确认，请刷新详情后核对');
  },
  reviewAttachment(kind: ReviewKind, id: string, attachmentId: string) {
    const path = itemPath(itemPath(reviewPaths[kind], id) + '/attachments', attachmentId) + '/content';
    return business(() => requestFile(path));
  },
  async revenue(month: string): Promise<RevenueSummary> {
    if (!REVENUE_MONTH.test(month)) throw new Error('请选择有效月份');
    const data = await get('/crm/revenue/summary?' + new URLSearchParams({ month }));
    if (!isObject(data) || data.month !== month || !isInteger(data.totalAmountFen) || !isCount(data.orderCount) ||
        !isObject(data.byBusinessFen) || !Object.values(data.byBusinessFen).every(isInteger)) throw new Error('服务器未返回所选月份的完整营收数据');
    return { month, totalAmountFen: data.totalAmountFen, orderCount: data.orderCount, byBusinessFen: data.byBusinessFen as Record<string, number> };
  },
  async previewImport(file: File) {
    if (!/\.xlsx$/i.test(file.name) || file.size === 0 || file.size > IMPORT_FILE_LIMIT_MB * 1024 ** 2) {
      throw new Error('请选择非空 .xlsx 文件，最大 15 MB');
    }
    const body = new FormData();
    body.append('file', file);
    const data = importBatch(await business(() => request(importPath, { method: 'POST', body })));
    if (data.status !== 'PREVIEW') throw new Error('服务器未返回有效导入预览');
    return data;
  },
  async importBatch(id: string) {
    return importBatch(await get(itemPath(importPath, id)), id);
  },
  async importRows(id: string, status: ImportRowStatus | '', page: number) {
    const query = new URLSearchParams();
    if (status) query.set('status', status);
    return pageOf(itemPath(importPath, id) + '/rows', query, page, value => {
      const row = importRow(value);
      if (status && row.status !== status) throw new Error('导入预览与筛选条件不一致');
      return row;
    });
  },
  async importCandidates(id: string, rowId: string, keyword: string, page: number) {
    const query = new URLSearchParams({ keyword: keyword.trim() });
    return pageOf(itemPath(itemPath(importPath, id) + '/rows', rowId) + '/candidates', query, page, value => {
      if (!isObject(value) || !idValue(value.id) || !isLabel(value.name) || typeof value.label !== 'string') throw new Error('客户候选资料不完整');
      return { id: idValue(value.id), name: value.name, label: value.label };
    });
  },
  async linkImportRow(batch: ImportBatch, rowId: string, customerId: string) {
    const path = itemPath(itemPath(importPath, batch.id) + '/rows', rowId) + '/customer';
    const data = importBatch(await post(path, { customerId, version: batch.version }, 'PUT'), batch.id);
    if (data.status !== 'PREVIEW' || data.version <= batch.version) throw new Error('关联结果未能确认，请刷新批次');
    return data;
  },
  async commitImport(batch: ImportBatch) {
    if (batch.status !== 'PREVIEW' || !batch.ready) throw new Error('没有可导入的订单');
    const data = importBatch(await post(itemPath(importPath, batch.id) + '/commit', { version: batch.version }), batch.id);
    if (data.status !== 'COMMITTED' || data.version <= batch.version || data.imported !== batch.ready) throw new Error('导入结果未能确认，请刷新批次核对');
    return data;
  },
};
