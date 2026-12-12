import { ApiError, isMock, request, requestFile, requestPage } from './http';
import { CRM_PAGE_SIZE } from './crm';

export const CONTRACT_PERMISSIONS = {
  review: 'hr:contract:review',
  preview: 'hr:contract:read',
  download: 'hr:contract:download',
} as const;
export const CONTRACT_ACCESS = {
  queue: [CONTRACT_PERMISSIONS.review],
  materials: ['hr:read', ...Object.values(CONTRACT_PERMISSIONS)],
} as const;

export const CONTRACT_STATES = {
  WAITING_UPLOAD: '待上传',
  PENDING_REVIEW: '待审核',
  ARCHIVED: '已归档',
  NEEDS_SUPPLEMENT: '需补充材料',
} as const;

export const CONTRACT_NOTE_LIMIT = 200;
export type ContractState = keyof typeof CONTRACT_STATES;
export type ContractDecision = 'APPROVE' | 'REJECT';
export interface ContractEmployee {
  employeeId: string; employeeName: string; departmentId: string | null; departmentName: string;
  contractStart: string | null; contractEnd: string | null;
  materialStatus: ContractState; latestMaterialId: string | null;
}
export interface ContractMaterial {
  id: string; employeeId: string; fileName: string; archiveStatus: Exclude<ContractState, 'WAITING_UPLOAD'>;
  uploadedByName: string; uploadedAt: string;
  reviewedByName: string | null; reviewedAt: string | null; reviewNote: string; version: number;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === 'object' && !Array.isArray(value);
}
function isText(value: unknown): value is string {
  return typeof value === 'string' && !!value.trim();
}
function isVersion(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0;
}
function idValue(value: unknown): string {
  const id = typeof value === 'string' || isVersion(value) ? String(value) : '';
  return /^[1-9]\d{0,19}$/.test(id) ? id : '';
}
function isState(value: unknown): value is ContractState {
  return typeof value === 'string' && Object.prototype.hasOwnProperty.call(CONTRACT_STATES, value);
}
function isDate(value: unknown): value is string | null {
  if (value === null) return true;
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(value + 'T00:00:00Z');
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}
function isTime(value: unknown): value is string {
  return typeof value === 'string' && /T.*(?:Z|[+-]\d{2}:\d{2})$/.test(value) && Number.isFinite(Date.parse(value));
}
function employeePath(id: string) {
  if (!idValue(id)) throw new Error('员工编号无效');
  return '/hr/employees/' + id;
}
function materialPath(employeeId: string, id: string) {
  if (!idValue(id)) throw new Error('合同文件编号无效');
  return employeePath(employeeId) + '/contracts/' + id;
}
async function contractRequest<T>(load: () => Promise<T>): Promise<T> {
  if (isMock()) throw new Error('劳动合同管理需要连接真实后端');
  try { return await load(); }
  catch (error) {
    if (error instanceof ApiError && [404, 405, 501].includes(error.httpStatus)) {
      throw new ApiError(error.httpStatus, error.code, '合同记录不可用或接口尚未部署，请核对后端版本。');
    }
    throw error;
  }
}
function get(path: string) {
  return contractRequest(() => request<unknown>(path, { cache: 'no-store' }));
}
async function getPage<T>(path: string, page: number, query: URLSearchParams, parse: (value: unknown) => T) {
  query.set('page', String(page));
  query.set('size', String(CRM_PAGE_SIZE));
  const response = await contractRequest(() => requestPage<unknown>(path + '?' + query, { cache: 'no-store' }));
  const itemsOnPage = Math.min(response.size, Math.max(0, response.total - (page - 1) * response.size));
  if (response.page !== page || response.size !== CRM_PAGE_SIZE || response.items.length !== itemsOnPage) {
    throw new Error('合同列表分页数据不一致，请刷新后重试');
  }
  return { ...response, items: response.items.map(parse) };
}

function parseEmployee(value: unknown): ContractEmployee {
  if (!isRecord(value) || !isText(value.employeeName) || typeof value.departmentName !== 'string' ||
      !isDate(value.contractStart) || !isDate(value.contractEnd) ||
      (value.contractStart && value.contractEnd && value.contractStart > value.contractEnd) ||
      !isState(value.materialStatus)) throw new Error('员工合同有效期或材料状态不完整');
  const employeeId = idValue(value.employeeId);
  const departmentId = value.departmentId === null ? null : idValue(value.departmentId);
  const latestMaterialId = value.latestMaterialId === null ? null : idValue(value.latestMaterialId);
  if (!employeeId || departmentId === '' || latestMaterialId === '' ||
      ((value.materialStatus === 'WAITING_UPLOAD') !== (latestMaterialId === null))) {
    throw new Error('员工合同材料状态与最新材料不一致');
  }
  return { employeeId, departmentId, latestMaterialId, employeeName: value.employeeName, departmentName: value.departmentName,
    contractStart: value.contractStart, contractEnd: value.contractEnd, materialStatus: value.materialStatus };
}

function parseMaterial(value: unknown, employeeId: string): ContractMaterial {
  if (!isRecord(value) || !isState(value.archiveStatus) || value.archiveStatus === 'WAITING_UPLOAD') {
    throw new Error('合同材料状态无效，请核对接口版本');
  }
  const id = idValue(value.id);
  if (!id || idValue(value.employeeId) !== employeeId || !isText(value.fileName) || !isText(value.uploadedByName) ||
      !isTime(value.uploadedAt) || !isVersion(value.version)) {
    throw new Error('合同材料资料不完整或与当前员工不一致');
  }
  const reviewed = value.archiveStatus !== 'PENDING_REVIEW';
  if (typeof value.reviewNote !== 'string' ||
      (reviewed ? !isText(value.reviewedByName) || !isTime(value.reviewedAt) : value.reviewedByName !== null || value.reviewedAt !== null) ||
      (value.archiveStatus === 'NEEDS_SUPPLEMENT' && !value.reviewNote.trim())) {
    throw new Error('合同审核信息与材料状态不一致');
  }
  return { id, employeeId, fileName: value.fileName, archiveStatus: value.archiveStatus, uploadedByName: value.uploadedByName,
    uploadedAt: value.uploadedAt, reviewedByName: reviewed ? value.reviewedByName as string : null,
    reviewedAt: reviewed ? value.reviewedAt as string : null, reviewNote: value.reviewNote, version: value.version };
}

export const contracts = {
  async departments() {
    const result = await get('/hr/contracts/review-departments');
    if (!Array.isArray(result)) throw new Error('合同审核部门列表格式无效');
    return result.map(value => {
      if (!isRecord(value) || !idValue(value.id) || !isText(value.name)) throw new Error('合同审核部门资料不完整');
      return { id: idValue(value.id), name: value.name };
    });
  },
  async queue(filter: { page: number; status?: ContractState | ''; keyword?: string; departmentId?: string }) {
    const query = new URLSearchParams();
    if (filter.keyword?.trim()) query.set('keyword', filter.keyword.trim());
    if (filter.status) query.set('status', filter.status);
    if (filter.departmentId) query.set('departmentId', filter.departmentId);
    return getPage('/hr/contracts/review-queue', filter.page, query, value => {
      if (!isRecord(value)) throw new Error('合同审核列表资料不完整');
      const employee = parseEmployee(value.employee);
      const material = value.material === null ? null : parseMaterial(value.material, employee.employeeId);
      if (!material && employee.materialStatus !== 'WAITING_UPLOAD') throw new Error('合同列表缺少对应材料');
      const state = material?.archiveStatus ?? 'WAITING_UPLOAD';
      if ((filter.status && filter.status !== state) || (filter.departmentId && employee.departmentId !== filter.departmentId)) {
        throw new Error('合同审核列表与筛选条件不一致');
      }
      return { employee, material };
    });
  },
  async employeeMaterials(employeeId: string, page: number) {
    const base = employeePath(employeeId);
    const [summary, materials] = await Promise.all([
      get(base + '/contract-summary'),
      getPage(base + '/contracts', page, new URLSearchParams(), value => parseMaterial(value, employeeId)),
    ]);
    const employee = parseEmployee(summary);
    const latest = materials.items[0];
    if (employee.employeeId !== employeeId ||
        ((employee.materialStatus === 'WAITING_UPLOAD') !== (materials.total === 0)) ||
        (page === 1 && latest && (latest.id !== employee.latestMaterialId || latest.archiveStatus !== employee.materialStatus))) {
      throw new Error('员工档案与合同材料列表不一致，请刷新后重试');
    }
    return { employee, materials };
  },
  async detail(employeeId: string, id: string) {
    const detail = parseMaterial(await get(materialPath(employeeId, id)), employeeId);
    if (detail.id !== id) throw new Error('服务器返回的材料不是当前选中的合同');
    return detail;
  },
  async review(employeeId: string, id: string, version: number, decision: ContractDecision, value: string) {
    const note = value.trim();
    if (decision === 'REJECT' && !note) throw new Error('请填写补充要求');
    if (note.length > CONTRACT_NOTE_LIMIT) throw new Error('审核意见最多 200 字');
    if (!isVersion(version)) throw new Error('合同版本无效，请刷新详情');
    const raw = await contractRequest(() => request<unknown>(materialPath(employeeId, id) + '/review', {
      method: 'POST', body: JSON.stringify({ version, decision, note }),
    }));
    if (!isRecord(raw) || idValue(raw.employeeId) !== employeeId || idValue(raw.id) !== id || !isVersion(raw.version) ||
        raw.version <= version || raw.archiveStatus !== (decision === 'APPROVE' ? 'ARCHIVED' : 'NEEDS_SUPPLEMENT')) {
      throw new Error('合同审核结果未能确认，请刷新后核对');
    }
    return parseMaterial(raw, employeeId);
  },
  async preview(employeeId: string, id: string) {
    const file = await contractRequest(() => requestFile(materialPath(employeeId, id) + '/preview'));
    if (!['application/pdf', 'image/png', 'image/jpeg'].includes(file.type)) throw new Error('服务器返回的文件不支持安全预览格式');
    return file;
  },
  download(employeeId: string, id: string) {
    return contractRequest(() => requestFile(materialPath(employeeId, id) + '/content'));
  },
};
