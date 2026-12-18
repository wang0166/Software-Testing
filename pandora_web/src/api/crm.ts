import { ApiError, isMock, request, requestPage } from './http';

export { get, post, pageOf, itemPath, idValue, isObject, isLabel, isCount };

export const IMPORT_ROW_STATUSES = { READY: '可导入', DUPLICATE: '重复订单', INVALID: '数据异常', UNMATCHED: '待关联', IMPORTED: '已导入' } as const;
export const CRM_PAGE_SIZE = 20;
export const IMPORT_FILE_LIMIT_MB = 15;

export type ImportRowStatus = keyof typeof IMPORT_ROW_STATUSES;
export interface RevenueSummary { month: string; totalAmountFen: number; orderCount: number; byBusinessFen: Record<string, number> }
export interface ImportBatch {
  id: string; fileName: string; status: 'PREVIEW' | 'COMMITTED'; version: number;
  total: number; ready: number; duplicate: number; invalid: number; unmatched: number; imported: number;
}
export interface ImportRow {
  id: string; rowNumber: number; orderNumber: string; memberName: string; customerName: string | null;
  customerId: string; matchType: string; matchReasons: string[];
  paidAmountFen: number | null; status: ImportRowStatus; message: string;
}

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
    if (error instanceof ApiError && (error.httpStatus === 403 || [40301, 40310, 40311, 40314].includes(error.code))) {
      throw new ApiError(error.httpStatus, error.code, '当前账号无权访问，请核对后台授权和客户范围。' + error.message, error.field);
    }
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
function matchReasons(value: unknown): string[] {
  if (value == null) return [];
  if (!Array.isArray(value) || !value.every(isLabel)) throw new Error('匹配依据格式错误');
  return value;
}
function importRow(value: unknown): ImportRow {
  if (!isObject(value) || !isCount(value.rowNumber) || value.rowNumber < 2 || typeof value.orderNumber !== 'string' ||
      typeof value.memberName !== 'string' || !hasKey(IMPORT_ROW_STATUSES, value.status) || typeof value.message !== 'string' ||
      (value.paidAmountFen !== null && !isCount(value.paidAmountFen)) || (value.customerName !== null && !isLabel(value.customerName))) {
    throw new Error('导入预览行格式不完整');
  }
  const id = idValue(value.id);
  if (!id) throw new Error('导入行编号无效');
  if (['READY', 'IMPORTED'].includes(value.status) && (!isLabel(value.orderNumber) || value.paidAmountFen === null || value.customerName === null || !idValue(value.customerId))) {
    throw new Error('可导入行缺少订单、实付金额或客户归属');
  }
  return { id, rowNumber: value.rowNumber, orderNumber: value.orderNumber, memberName: value.memberName,
    customerId: idValue(value.customerId), matchType: isLabel(value.matchType) ? value.matchType : '',
    matchReasons: matchReasons(value.matchReasons), customerName: value.customerName, paidAmountFen: value.paidAmountFen, status: value.status, message: value.message };
}

export const crm = {
  async revenue(month: string): Promise<RevenueSummary> {
    if (!REVENUE_MONTH.test(month)) throw new Error('请选择有效月份');
    const data = await get('/crm/revenue/summary?' + new URLSearchParams({ month }));
    if (!isObject(data) || data.month !== month || !isInteger(data.totalAmountFen) || !isCount(data.orderCount) ||
        !isObject(data.byBusinessFen) || !Object.values(data.byBusinessFen).every(isInteger)) throw new Error('服务器未返回所选月份的完整营收数据');
    return { month, totalAmountFen: data.totalAmountFen, orderCount: data.orderCount, byBusinessFen: data.byBusinessFen as Record<string, number> };
  },
  batches(keyword: string, page: number) {
    const params = new URLSearchParams();
    if (keyword.trim()) params.set('keyword', keyword.trim());
    return pageOf(importPath, params, page, value => importBatch(value));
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
      if (!isObject(value) || !idValue(value.id) || !isLabel(value.name) || (value.label != null && typeof value.label !== 'string')) throw new Error('客户候选资料不完整');
      const detail = value.detail === 'COMPANY' ? '企业' : value.detail === 'PERSON' ? '个人' : '';
      return { id: idValue(value.id), name: value.name, label: [detail, value.label].filter(Boolean).join(' · '), matchReasons: matchReasons(value.matchReasons) };
    });
  },
  async linkImportRow(batch: ImportBatch, rowId: string, customerId: string) {
    if (batch.status !== 'PREVIEW' || !batch.unmatched || !idValue(customerId)) throw new Error('批次或关联客户无效');
    const path = itemPath(itemPath(importPath, batch.id) + '/rows', rowId) + '/customer';
    const response = await post<unknown>(path, { customerId, version: batch.version }, 'PUT');
    const data = importBatch(response, batch.id);
    const linked = isObject(response) ? response.linkedRow : null;
    if (data.status !== 'PREVIEW' || data.version <= batch.version || data.total !== batch.total ||
        data.unmatched !== batch.unmatched - 1 || data.ready !== batch.ready + 1 ||
        !isObject(linked) || idValue(linked.id) !== rowId || idValue(linked.customerId) !== customerId || linked.status !== 'READY') {
      throw new Error('无法确认当前行的客户关联，请刷新批次核对');
    }
    return data;
  },
  async commitImport(batch: ImportBatch) {
    if (batch.status !== 'PREVIEW' || !batch.ready) throw new Error('没有可导入的订单');
    const data = importBatch(await post(itemPath(importPath, batch.id) + '/commit', { version: batch.version }), batch.id);
    if (data.status !== 'COMMITTED' || data.version <= batch.version || data.imported !== batch.ready) throw new Error('导入结果未能确认，请刷新批次核对');
    return data;
  },
};
