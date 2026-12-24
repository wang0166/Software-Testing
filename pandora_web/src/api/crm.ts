import { ApiError, request, requestPage } from './http';

export { get, post, pageOf, itemPath, idValue, isObject, isLabel, isCount };

export const IMPORT_ROW_STATUSES = { READY: '可导入', DUPLICATE: '重复订单', INVALID: '数据异常', UNMATCHED: '待关联', IMPORTED: '已导入' } as const;
export const CRM_PAGE_SIZE = 20;
export const IMPORT_FILE_LIMIT_MB = 15;

export type ImportRowStatus = keyof typeof IMPORT_ROW_STATUSES;
export interface ImportBatch {
  id: string; fileName: string; status: 'PREVIEW' | 'COMMITTED'; version: number;
  total: number; ready: number; duplicate: number; invalid: number; unmatched: number; imported: number;
}
export interface ImportRow {
  id: string; rowNumber: number; orderNumber: string; memberName: string;
  // 会员备注（模板 D 列）：接口未返回时为 undefined，空单元格为 null 或空串。
  memberNote?: string | null; customerName: string | null;
  customerId: string; matchType: string; matchReasons: string[];
  paidAmountFen: number | null; status: ImportRowStatus; message: string;
}
export interface ImportRowIssue {
  rowId: string; rowNumber: number; orderNumber: string; reasons: string[];
}
// 整批核对时保留每个可导入行的关键字段快照，供预览查询逐行核对，避免两份独立响应互相矛盾。
export interface ImportAuditRow {
  id: string; rowNumber: number; orderNumber: string;
  hasMemberNote: boolean; memberNote: string | null;
  customerId: string; customerName: string | null; matchType: string;
}
export interface ImportAudit {
  batchId: string; version: number; ready: number; checked: number; issues: ImportRowIssue[];
  rows: ImportAuditRow[];
}
export function importIssueText(issue: ImportRowIssue) {
  return `第 ${issue.rowNumber} 行（订单 ${issue.orderNumber || '未识别'}）：${issue.reasons.join('；')}`;
}

const importPath = '/crm/mall-imports';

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
// 演示模式下由 http.request 转交 demoCrm 的本地示例数据；标准模式始终请求真实后端。
async function business<T>(operation: () => Promise<T>): Promise<T> {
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
    const position = isCount(value.rowNumber) ? `第 ${value.rowNumber} 行` : '可导入行';
    const order = typeof value.orderNumber === 'string' && value.orderNumber.trim() ? `（订单 ${value.orderNumber}）` : '';
    throw new Error(`${position}${order}缺少订单编号、实付金额或明确的客户归属`);
  }
  const hasMemberNote = Object.prototype.hasOwnProperty.call(value, 'memberNote');
  if (hasMemberNote && value.memberNote !== null && typeof value.memberNote !== 'string') throw new Error('导入预览行会员备注格式错误');
  return { id, rowNumber: value.rowNumber, orderNumber: value.orderNumber, memberName: value.memberName,
    memberNote: hasMemberNote ? value.memberNote as string | null : undefined,
    customerId: idValue(value.customerId), matchType: isLabel(value.matchType) ? value.matchType : '',
    matchReasons: matchReasons(value.matchReasons), customerName: value.customerName, paidAmountFen: value.paidAmountFen, status: value.status, message: value.message };
}

// 新规则仅按「会员备注」中的客户姓名匹配：可导入行必须备注非空、去首尾空格后与关联客户姓名一致，
// 归属明确（customerId + customerName），且匹配依据为 MEMBER_NOTE；前端只核对接口结果，不自行生成匹配。
function importRowIssues(row: ImportRow): string[] {
  const reasons: string[] = [];
  const noteReturned = row.memberNote !== undefined && row.memberNote !== null;
  const note = noteReturned ? row.memberNote!.trim() : '';
  if (!noteReturned) {
    reasons.push(row.memberNote === undefined ? '接口未返回会员备注' : '会员备注为空');
  } else if (!note) {
    reasons.push(row.memberNote === '' ? '会员备注为空' : '会员备注仅包含空白字符');
  }
  const customerName = row.customerName?.trim() ?? '';
  if (!row.customerId || !customerName) {
    reasons.push('缺少明确的客户归属');
  } else if (note && note !== customerName) {
    reasons.push(`会员备注「${note}」与关联客户姓名「${customerName}」不一致`);
  }
  if (row.matchType !== 'MEMBER_NOTE') {
    reasons.push(`匹配依据不是会员备注匹配${row.matchType ? '（' + row.matchType + '）' : '（未返回）'}`);
  }
  return reasons;
}
function auditRowOf(row: ImportRow): ImportAuditRow {
  return {
    id: row.id, rowNumber: row.rowNumber, orderNumber: row.orderNumber,
    hasMemberNote: row.memberNote !== undefined, memberNote: row.memberNote ?? null,
    customerId: row.customerId, customerName: row.customerName, matchType: row.matchType,
  };
}
function validAuditRow(value: unknown): value is ImportAuditRow {
  if (!isObject(value) || !idValue(value.id) || !isCount(value.rowNumber) || value.rowNumber < 2 ||
      typeof value.orderNumber !== 'string' || typeof value.hasMemberNote !== 'boolean' ||
      (value.memberNote !== null && typeof value.memberNote !== 'string') ||
      typeof value.customerId !== 'string' || !idValue(value.customerId) ||
      (value.customerName !== null && typeof value.customerName !== 'string') ||
      typeof value.matchType !== 'string') return false;
  return value.hasMemberNote || value.memberNote === null;
}
function validImportAudit(audit: unknown, batch: ImportBatch): audit is ImportAudit {
  if (!isObject(audit) || audit.batchId !== batch.id || audit.version !== batch.version ||
      audit.ready !== batch.ready || audit.checked !== batch.ready || !Array.isArray(audit.issues) ||
      !Array.isArray(audit.rows) || audit.rows.length !== batch.ready) return false;
  if (!audit.rows.every(validAuditRow)) return false;
  const ids = new Set(audit.rows.map(row => (row as ImportAuditRow).id));
  if (ids.size !== audit.rows.length) return false;
  return audit.issues.every(issue => isObject(issue) && typeof issue.rowId === 'string' && ids.has(issue.rowId) &&
    typeof issue.orderNumber === 'string' && Number.isSafeInteger(issue.rowNumber) && (issue.rowNumber as number) >= 2 &&
    Array.isArray(issue.reasons) && issue.reasons.length > 0 && issue.reasons.every(isLabel));
}
function noteState(value: string | null | undefined, provided: boolean) {
  if (!provided) return { provided: false, key: '', label: '未返回' };
  if (value === null) return { provided: true, key: '', label: '为空' };
  const text = (value ?? '').trim();
  return { provided: true, key: text, label: text ? `「${text}」` : '仅包含空白字符' };
}
// 预览查询与整批 READY 核对是两次独立请求；页面展示的可导入行必须与核对快照逐字段一致，
// 否则禁止提交（未出现在核对结果中的可导入行、状态冲突同样视为不一致）。非 READY 的跳过行不参与核对。
export interface ImportPreviewConflict {
  rowId: string; rowNumber: number; orderNumber: string; message: string;
}
export function previewAuditConflictDetails(audit: ImportAudit, rows: ImportRow[]): ImportPreviewConflict[] {
  const checkedRows = new Map(audit.rows.map(row => [row.id, row]));
  const conflicts: ImportPreviewConflict[] = [];
  const add = (row: ImportRow, message: string) => conflicts.push({ rowId: row.id, rowNumber: row.rowNumber, orderNumber: row.orderNumber, message });
  for (const row of rows) {
    const checked = checkedRows.get(row.id);
    const label = `第 ${row.rowNumber} 行（订单 ${row.orderNumber || checked?.orderNumber || '未识别'}）`;
    if (row.status !== 'READY') {
      if (checked) add(row, `${label}：预览状态为「${IMPORT_ROW_STATUSES[row.status]}」，整批核对结果为可导入，数据不一致`);
      continue;
    }
    if (!checked) {
      add(row, `${label}：预览显示为可导入，但不在整批核对结果中`);
      continue;
    }
    const changes: string[] = [];
    if (row.rowNumber !== checked.rowNumber) changes.push(`表格行号：预览第 ${row.rowNumber} 行，核对第 ${checked.rowNumber} 行`);
    if (row.orderNumber.trim() !== checked.orderNumber.trim()) changes.push(`订单编号：预览「${row.orderNumber}」，核对「${checked.orderNumber}」`);
    const previewNote = noteState(row.memberNote, row.memberNote !== undefined);
    const auditNote = noteState(checked.memberNote, checked.hasMemberNote);
    if (previewNote.provided !== auditNote.provided || previewNote.key !== auditNote.key) {
      changes.push(`会员备注：预览${previewNote.label}，核对${auditNote.label}`);
    }
    if (row.customerId !== checked.customerId) changes.push(`客户归属：预览「${row.customerId || '无'}」，核对「${checked.customerId || '无'}」`);
    if ((row.customerName ?? '').trim() !== (checked.customerName ?? '').trim()) {
      changes.push(`关联客户：预览「${(row.customerName ?? '').trim()}」，核对「${(checked.customerName ?? '').trim()}」`);
    }
    if (row.matchType.trim() !== checked.matchType.trim()) {
      changes.push(`匹配依据：预览「${row.matchType || '未返回'}」，核对「${checked.matchType || '未返回'}」`);
    }
    if (changes.length) add(row, `${label}：预览数据与整批核对结果不一致（${changes.join('；')}）`);
  }
  return conflicts;
}
export function previewAuditConflicts(audit: ImportAudit, rows: ImportRow[]): string[] {
  return previewAuditConflictDetails(audit, rows).map(item => item.message);
}

async function fetchImportRows(id: string, status: ImportRowStatus | '', page: number) {
  const query = new URLSearchParams();
  if (status) query.set('status', status);
  return pageOf(itemPath(importPath, id) + '/rows', query, page, value => {
    const row = importRow(value);
    if (status && row.status !== status) throw new Error('导入预览与筛选条件不一致');
    return row;
  });
}

// 逐页拉取全部可导入行并核对完整性；只检查当前页或筛选结果不能放行整批。
async function auditImportRows(batch: ImportBatch): Promise<ImportAudit> {
  if (batch.status !== 'PREVIEW') throw new Error('历史批次仅供只读查看，不能提交导入');
  if (!batch.ready) return { batchId: batch.id, version: batch.version, ready: batch.ready, checked: 0, issues: [], rows: [] };
  const pages = Math.ceil(batch.ready / CRM_PAGE_SIZE);
  const rows: ImportRow[] = [];
  const seenIds = new Map<string, ImportRow>();
  const seenOrderNumbers = new Map<string, ImportRow>();
  const seenRowNumbers = new Map<number, ImportRow>();
  for (let page = 1; page <= pages; page++) {
    let data: Awaited<ReturnType<typeof fetchImportRows>>;
    try {
      data = await fetchImportRows(batch.id, 'READY', page);
    } catch (error) {
      const detail = error instanceof Error && error.message ? '：' + error.message : '';
      throw new Error('无法确认完整批次，请重新核对后重试' + detail);
    }
    if (data.total !== batch.ready) throw new Error('无法确认完整批次，请重新核对后重试（可导入行统计不一致）');
    for (const row of data.items) {
      const sameId = seenIds.get(row.id);
      if (sameId) {
        throw new Error(`无法确认完整批次，请重新核对后重试（导入行 ${row.id} 重复出现在第 ${sameId.rowNumber} 行与第 ${row.rowNumber} 行）`);
      }
      seenIds.set(row.id, row);
      // 订单编号按去除首尾空格后的文本比较，保留前导零，不做数值化，也不能静默去重。
      const orderKey = row.orderNumber.trim();
      const sameOrder = seenOrderNumbers.get(orderKey);
      if (sameOrder) {
        throw new Error(`无法确认完整批次，请重新核对后重试（订单编号 ${orderKey} 重复出现在第 ${sameOrder.rowNumber} 行与第 ${row.rowNumber} 行）`);
      }
      seenOrderNumbers.set(orderKey, row);
      const sameRowNumber = seenRowNumbers.get(row.rowNumber);
      if (sameRowNumber) {
        throw new Error(`无法确认完整批次，请重新核对后重试（订单 ${sameRowNumber.orderNumber} 与订单 ${row.orderNumber} 均指向原表第 ${row.rowNumber} 行）`);
      }
      seenRowNumbers.set(row.rowNumber, row);
      rows.push(row);
    }
  }
  if (rows.length !== batch.ready) throw new Error('无法确认完整批次，请重新核对后重试（可导入行数量不一致）');
  const issues = rows.map(row => ({ rowId: row.id, rowNumber: row.rowNumber, orderNumber: row.orderNumber, reasons: importRowIssues(row) }))
    .filter(issue => issue.reasons.length > 0);
  return { batchId: batch.id, version: batch.version, ready: batch.ready, checked: rows.length, issues, rows: rows.map(auditRowOf) };
}

async function commitImport(batch: ImportBatch, audit?: ImportAudit) {
  if (batch.status !== 'PREVIEW' || !batch.ready) throw new Error('没有可导入的订单');
  const report = audit ?? await auditImportRows(batch);
  if (!validImportAudit(report, batch)) throw new Error('无法确认完整批次，请重新核对后重试');
  if (report.issues.length) throw new Error('存在异常订单，禁止导入：' + report.issues.map(importIssueText).join('；'));
  const data = importBatch(await post(itemPath(importPath, batch.id) + '/commit', { version: batch.version }), batch.id);
  if (data.status !== 'COMMITTED' || data.version <= batch.version || data.imported !== batch.ready) throw new Error('导入结果未能确认，请刷新批次核对');
  return data;
}

export const crm = {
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
  importRows: fetchImportRows,
  auditImportRows,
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
  commitImport,
};
