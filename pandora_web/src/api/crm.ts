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

export const CUSTOMER_CATEGORIES = { PERSON: '个人', COMPANY: '企业' } as const;
export const MEMBER_STATUSES = { ACTIVE: '有效', EXPIRED: '已过期', INACTIVE: '未激活', DISABLED: '已停用' } as const;
export const BENEFIT_STATUSES = { PENDING: '待履约', IN_PROGRESS: '履约中', COMPLETED: '已完成', CANCELLED: '已取消' } as const;
export const CONTACT_STATUSES = { ACTIVE: '有效', INACTIVE: '已停用' } as const;
export const CANDIDATE_TYPES = { OWNER: '负责人', MALL: '商城会员', TICKET: '年卡' } as const;
export const AUDIT_SOURCES = { MOBILE: '移动端', APP: '移动端', WEB: 'Web 管理端', SYSTEM: '系统' } as const;
export const FOLLOW_UP_DAYS = [7, 30, 90] as const;
export const AUDIT_FIELDS = { owner: '负责人', ownerIds: '负责人分工', name: '客户名称', phone: '联系电话', businessCreditCode: '统一社会信用代码', memberTier: '会员等级', benefit: '会员权益', link: '业务关联', remark: '备注', contact: '联系人' } as const;

export type CustomerCategory = keyof typeof CUSTOMER_CATEGORIES;
export type MemberStatus = keyof typeof MEMBER_STATUSES;
export type BenefitStatus = keyof typeof BENEFIT_STATUSES;
export type ContactStatus = keyof typeof CONTACT_STATUSES;
export type CandidateType = keyof typeof CANDIDATE_TYPES;
/** 403 无权限、404/405/501 未部署要分开呈现，不能混成同一句提示。 */
export type CrmFailureKind = 'permission' | 'missing' | 'conflict' | 'offline' | 'other';

export interface OwnerOption { id: string; label: string; detail: string }
export interface Customer {
  id: string; name: string; category: CustomerCategory; business: string;
  memberTier: string; memberExpiresAt: string | null; maskedContact: string | null; remark: string;
  ownerId: string | null; ownerName: string | null; ownerIds: string[]; ownerNames: string[];
  linkedMallMemberId: string | null; linkedTicketCardId: string | null; businessCreditCode: string | null;
  lastFollowUpAt: string | null; memberJoinedAt: string | null; memberStatus: MemberStatus | '';
  annualCardUsed: number | null; annualCardLimit: number | null;
}
export interface CustomerFilter {
  keyword?: string; category?: CustomerCategory | ''; business?: string; memberTier?: string;
  ownerId?: string; memberStatus?: MemberStatus | ''; followedWithinDays?: number | ''; withoutFollowUp?: boolean;
}
export interface CustomerInput {
  name: string; category: CustomerCategory; business: string; memberTier: string;
  memberExpiresAt: string | null; businessCreditCode: string; remark: string;
  duplicateCheckPhone?: string; duplicateOverrideReason?: string;
}
export interface DuplicateHit { customer: { id: string; name: string } | null; matchedFields: string[]; reason: string }
export interface Contact {
  id: string; customerId: string; name: string; position: string;
  phone: string | null; email: string | null; note: string; isPrimary: boolean; status: ContactStatus;
}
export interface ContactInput { name: string; position: string; phone: string; email: string; note: string; isPrimary: boolean; status: ContactStatus }
export interface Candidate { id: string; label: string; detail: string }
export interface Benefit {
  id: string; customerId: string; title: string; total: number; used: number;
  serviceStatus: BenefitStatus; version: number | null;
}
export interface BenefitInput { title: string; total: number; serviceStatus: BenefitStatus }
export interface Redemption {
  id: string; benefitId: string; benefitTitle: string; redeemedAt: string;
  operatorName: string; activityTitle: string; note: string; corrected: boolean;
}
export interface Activity {
  id: string; customerId: string; kind: string; title: string; date: string;
  ownerName: string; participantNames: string[]; status: string; note: string;
  nextPlan: string; nextFollowUpDate: string | null;
}
export interface FollowUpReminder {
  activityId: string; customerId: string; customerName: string; title: string;
  dueDate: string; nextPlan: string; status: string; ownerName: string;
}
export interface TicketPass {
  cardId: string; tier: string; validFrom: string; validUntil: string;
  totalCount: number; usedCount: number; remainingCount: number;
  history: { id: string; eventName: string; usedAt: string }[];
}
export interface CustomerOrder {
  id: string; orderNumber: string; productSummary: string; orderedAt: string;
  amountFen: number; paidAmountFen: number | null; status: string; paymentStatus: string;
}
export interface MallMember {
  memberId: string; memberName: string; memberTier: string; maskedContact: string;
  registeredAt: string; customerId: string | null; customerName: string | null;
}
export interface MallOrder {
  id: string; orderNumber: string; productSummary: string; amountFen: number; status: string;
  orderedAt: string; paidAt: string | null; memberId: string | null; memberName: string;
  customerId: string | null; customerName: string | null; batchId: string | null;
}
export interface CustomerAuditEntry {
  id: string; customerId: string; customerName: string; action: string; operatorName: string;
  createdAt: string; summary: string; source: string; changes: { field: string; before: string | null; after: string | null }[];
}
export interface CustomerAuditFilter { keyword?: string; operator?: string; source?: string; from?: string; to?: string }

export function classifyCrmFailure(error: unknown): CrmFailureKind {
  if (error instanceof ApiError) {
    if (error.httpStatus === 403 || [40301, 40310, 40311, 40314].includes(error.code)) return 'permission';
    if ([404, 405, 501].includes(error.httpStatus)) return 'missing';
    if (error.httpStatus === 409) return 'conflict';
    if (error.httpStatus === 0) return 'offline';
  }
  return 'other';
}

function benefitPayload(input: BenefitInput) {
  const title = input.title.trim();
  if (!title || title.length > 200) throw new Error('权益名称需为 1–200 字');
  if (!isInteger(input.total) || input.total < 1 || input.total > 2147483647) throw new Error('权益次数需为 1–2147483647 的整数');
  if (!hasKey(BENEFIT_STATUSES, input.serviceStatus)) throw new Error('履约状态无效');
  return { title, total: input.total, serviceStatus: input.serviceStatus };
}

function textOf(value: unknown) { return typeof value === 'string' ? value : ''; }
function nullableText(value: unknown) { return typeof value === 'string' && value.trim() ? value : null; }
function nullableId(value: unknown) { return value == null ? null : idValue(value) || null; }
function stringList(value: unknown) { return Array.isArray(value) ? value.filter(isLabel) : []; }

function customerItem(value: unknown): Customer {
  if (!isObject(value) || !isLabel(value.name) || !hasKey(CUSTOMER_CATEGORIES, value.category)) throw new Error('客户档案字段不完整，请核对后端返回');
  const id = idValue(value.id);
  if (!id) throw new Error('客户编号无效');
  if (!isLabel(value.business)) throw new Error('客户业务类型缺失，请核对后端档案字段');
  return {
    id, name: value.name, category: value.category, business: value.business,
    memberTier: textOf(value.memberTier), memberExpiresAt: nullableText(value.memberExpiresAt),
    maskedContact: nullableText(value.maskedContact), remark: textOf(value.remark),
    ownerId: nullableId(value.ownerId), ownerName: nullableText(value.ownerName),
    ownerIds: Array.isArray(value.ownerIds) ? value.ownerIds.map(idValue).filter(Boolean) : [],
    ownerNames: stringList(value.ownerNames),
    linkedMallMemberId: nullableId(value.linkedMallMemberId), linkedTicketCardId: nullableId(value.linkedTicketCardId),
    businessCreditCode: nullableText(value.businessCreditCode),
    lastFollowUpAt: nullableText(value.lastFollowUpAt), memberJoinedAt: nullableText(value.memberJoinedAt),
    memberStatus: hasKey(MEMBER_STATUSES, value.memberStatus) ? value.memberStatus : '',
    annualCardUsed: isCount(value.annualCardUsed) ? value.annualCardUsed : null,
    annualCardLimit: isCount(value.annualCardLimit) ? value.annualCardLimit : null,
  };
}

function ownerItem(value: unknown): OwnerOption {
  if (!isObject(value) || !isLabel(value.label)) throw new Error('负责人候选资料不完整');
  const id = idValue(value.id);
  if (!id) throw new Error('负责人编号无效');
  return { id, label: value.label, detail: textOf(value.detail) };
}

function duplicateHit(value: unknown): DuplicateHit {
  if (!isObject(value) || !Array.isArray(value.matchedFields) || !value.matchedFields.every(isLabel)) throw new Error('查重结果格式不完整');
  let customer: DuplicateHit['customer'] = null;
  if (value.customer != null) {
    if (!isObject(value.customer) || !idValue(value.customer.id) || !isLabel(value.customer.name)) throw new Error('疑似重复客户资料不完整');
    customer = { id: idValue(value.customer.id), name: value.customer.name };
  }
  if (!customer && !isLabel(value.reason) && !value.matchedFields.length) throw new Error('查重结果缺少可比对依据');
  return { customer, matchedFields: value.matchedFields, reason: textOf(value.reason) };
}

function contactItem(value: unknown, customerId: string): Contact {
  if (!isObject(value) || !isLabel(value.name) || !hasKey(CONTACT_STATUSES, value.status) || typeof value.isPrimary !== 'boolean') {
    throw new Error('联系人资料不完整');
  }
  const id = idValue(value.id);
  if (!id) throw new Error('联系人编号无效');
  if (value.customerId != null && idValue(value.customerId) !== customerId) throw new Error('联系人归属与当前客户不一致');
  return {
    id, customerId, name: value.name, position: textOf(value.position),
    phone: nullableText(value.phone), email: nullableText(value.email), note: textOf(value.note),
    isPrimary: value.isPrimary, status: value.status,
  };
}

function candidateItem(value: unknown): Candidate {
  if (!isObject(value) || !isLabel(value.label)) throw new Error('客户候选资料不完整');
  const id = idValue(value.id);
  if (!id) throw new Error('客户候选编号无效');
  return { id, label: value.label, detail: textOf(value.detail) };
}

function benefitItem(value: unknown, customerId: string): Benefit {
  if (!isObject(value) || !isLabel(value.title) || !isCount(value.total) || !isCount(value.used) ||
      value.used > value.total || !hasKey(BENEFIT_STATUSES, value.serviceStatus)) throw new Error('会员权益资料不完整');
  const id = idValue(value.id);
  if (!id) throw new Error('权益编号无效');
  if (value.customerId != null && idValue(value.customerId) !== customerId) throw new Error('权益归属与当前客户不一致');
  return {
    id, customerId, title: value.title, total: value.total, used: value.used,
    serviceStatus: value.serviceStatus, version: isCount(value.version) ? value.version : null,
  };
}

function redemptionItem(value: unknown): Redemption {
  if (!isObject(value) || !isLabel(value.benefitTitle) || !isLabel(value.redeemedAt) || !isLabel(value.operatorName)) {
    throw new Error('核销记录资料不完整');
  }
  const id = idValue(value.id), benefitId = idValue(value.benefitId);
  if (!id) throw new Error('核销记录编号无效');
  return {
    id, benefitId: benefitId || '', benefitTitle: value.benefitTitle, redeemedAt: value.redeemedAt,
    operatorName: value.operatorName, activityTitle: textOf(value.activityTitle),
    note: textOf(value.note), corrected: value.corrected === true,
  };
}

function activityItem(value: unknown, customerId?: string): Activity {
  if (!isObject(value) || !isLabel(value.title) || !isLabel(value.date) || !isLabel(value.kind)) throw new Error('业务记录资料不完整');
  const id = idValue(value.id);
  if (!id) throw new Error('业务记录编号无效');
  const owner = customerId ?? (idValue(value.customerId) || '');
  if (customerId && value.customerId != null && idValue(value.customerId) !== customerId) throw new Error('业务记录归属与当前客户不一致');
  return {
    id, customerId: owner, kind: value.kind, title: value.title, date: value.date,
    ownerName: textOf(value.ownerName), participantNames: stringList(value.participantNames),
    status: textOf(value.status), note: textOf(value.note),
    nextPlan: textOf(value.nextPlan), nextFollowUpDate: nullableText(value.nextFollowUpDate),
  };
}

function reminderItem(value: unknown): FollowUpReminder {
  if (!isObject(value) || !isLabel(value.customerName) || !isLabel(value.title) ||
      !isLabel(value.dueDate) || !isLabel(value.activityId)) throw new Error('跟进提醒资料不完整');
  const customerId = idValue(value.customerId), activityId = idValue(value.activityId);
  if (!customerId) throw new Error('跟进提醒客户编号无效');
  return {
    activityId, customerId, customerName: value.customerName, title: value.title,
    dueDate: value.dueDate, nextPlan: textOf(value.nextPlan), status: textOf(value.status), ownerName: textOf(value.ownerName),
  };
}

function ticketPassItem(value: unknown): TicketPass | null {
  if (value == null) return null;
  if (!isObject(value) || !isLabel(value.cardId) || !isCount(value.totalCount) || !isCount(value.usedCount) ||
      !isCount(value.remainingCount) || !Array.isArray(value.history)) throw new Error('年卡资料不完整');
  const history = value.history.map(entry => {
    if (!isObject(entry) || !isLabel(entry.eventName) || !isLabel(entry.usedAt)) throw new Error('年卡使用记录不完整');
    return { id: idValue(entry.id) || '', eventName: entry.eventName, usedAt: entry.usedAt };
  });
  return {
    cardId: value.cardId, tier: textOf(value.tier), validFrom: textOf(value.validFrom), validUntil: textOf(value.validUntil),
    totalCount: value.totalCount, usedCount: value.usedCount, remainingCount: value.remainingCount, history,
  };
}

function customerOrderItem(value: unknown, customerId: string): CustomerOrder {
  if (!isObject(value) || !isLabel(value.orderNumber) || !isCount(value.amountFen) || !isLabel(value.orderedAt)) {
    throw new Error('客户订单资料不完整');
  }
  const id = idValue(value.id);
  if (!id) throw new Error('订单编号无效');
  if (value.customerId != null && idValue(value.customerId) !== customerId) throw new Error('订单归属与当前客户不一致');
  return {
    id, orderNumber: value.orderNumber, productSummary: textOf(value.productSummary), orderedAt: value.orderedAt,
    amountFen: value.amountFen, paidAmountFen: isCount(value.paidAmountFen) ? value.paidAmountFen : null,
    status: textOf(value.status), paymentStatus: textOf(value.paymentStatus),
  };
}

function mallMemberItem(value: unknown): MallMember {
  if (!isObject(value) || !isLabel(value.memberName)) throw new Error('商城会员资料不完整');
  const memberId = idValue(value.memberId);
  if (!memberId) throw new Error('商城会员编号无效');
  return {
    memberId, memberName: value.memberName, memberTier: textOf(value.memberTier), maskedContact: textOf(value.maskedContact),
    registeredAt: textOf(value.registeredAt), customerId: nullableId(value.customerId), customerName: nullableText(value.customerName),
  };
}

function mallOrderItem(value: unknown): MallOrder {
  if (!isObject(value) || !isLabel(value.orderNumber) || !isCount(value.amountFen) || !isLabel(value.orderedAt)) {
    throw new Error('商城订单资料不完整');
  }
  const id = idValue(value.id);
  if (!id) throw new Error('商城订单编号无效');
  return {
    id, orderNumber: value.orderNumber, productSummary: textOf(value.productSummary), amountFen: value.amountFen,
    status: textOf(value.status), orderedAt: value.orderedAt, paidAt: nullableText(value.paidAt),
    memberId: nullableId(value.memberId), memberName: textOf(value.memberName),
    customerId: nullableId(value.customerId), customerName: nullableText(value.customerName),
    batchId: nullableId(value.batchId),
  };
}

function customerAuditItem(value: unknown): CustomerAuditEntry {
  if (!isObject(value) || !isLabel(value.action) || !isLabel(value.operatorName) || !isLabel(value.createdAt)) {
    throw new Error('客户操作记录资料不完整');
  }
  const id = idValue(value.id);
  if (!id) throw new Error('客户操作记录编号无效');
  const customerId = idValue(value.customerId);
  if (!customerId) throw new Error('客户操作记录缺少客户编号');
  const changes = Array.isArray(value.changes) ? value.changes.map(change => {
    if (!isObject(change) || !isLabel(change.field)) throw new Error('客户操作变更明细不完整');
    return { field: change.field, before: nullableText(change.before), after: nullableText(change.after) };
  }) : [];
  return {
    id, customerId, customerName: textOf(value.customerName), action: value.action,
    operatorName: value.operatorName, createdAt: value.createdAt, summary: textOf(value.summary),
    source: textOf(value.source), changes,
  };
}

export const crm = {
  async customers(filter: CustomerFilter, page: number) {
    const query = new URLSearchParams();
    if (filter.keyword?.trim()) query.set('keyword', filter.keyword.trim());
    if (filter.category) query.set('category', filter.category);
    if (filter.business?.trim()) query.set('business', filter.business.trim());
    if (filter.memberTier?.trim()) query.set('memberTier', filter.memberTier.trim());
    if (filter.ownerId) query.set('ownerId', filter.ownerId);
    if (filter.memberStatus) query.set('memberStatus', filter.memberStatus);
    if (filter.followedWithinDays) query.set('followedWithinDays', String(filter.followedWithinDays));
    if (filter.withoutFollowUp) query.set('withoutFollowUp', 'true');
    return pageOf('/crm/customers', query, page, value => {
      const row = customerItem(value);
      if ((filter.category && row.category !== filter.category) || (filter.memberStatus && row.memberStatus !== filter.memberStatus) ||
          (filter.ownerId && row.ownerId !== filter.ownerId && !row.ownerIds.includes(filter.ownerId))) {
        throw new Error('客户列表与筛选条件不一致，请核对后端筛选');
      }
      return row;
    });
  },
  async saveCustomer(id: string | null, input: CustomerInput) {
    const name = input.name.trim(), business = input.business.trim(), memberTier = input.memberTier.trim();
    if (!name || name.length > 200) throw new Error('客户名称需为 1–200 字');
    if (!business || business.length > 64) throw new Error('业务类型需为 1–64 字');
    if (memberTier.length > 64) throw new Error('会员等级最多 64 字');
    if (input.remark.length > 1000) throw new Error('备注最多 1000 字');
    if (input.memberExpiresAt && !/^\d{4}-\d{2}-\d{2}$/.test(input.memberExpiresAt)) throw new Error('会员到期日格式不正确');
    const override = input.duplicateOverrideReason?.trim() ?? '';
    if (override && (override.length < 4 || override.length > 200)) throw new Error('覆盖查重的理由需为 4–200 字');
    const payload: Record<string, unknown> = {
      name, category: input.category, business, memberTier, memberExpiresAt: input.memberExpiresAt || null,
      businessCreditCode: input.businessCreditCode.trim(), remark: input.remark.trim(),
    };
    if (id) {
      const saved = customerItem(await post(itemPath('/crm/customers', id), payload, 'PUT'));
      if (saved.id !== id) throw new Error('保存结果与当前客户不一致，请刷新核对');
      return saved;
    }
    if (input.duplicateCheckPhone?.trim()) payload.duplicateCheckPhone = input.duplicateCheckPhone.trim();
    if (override) payload.duplicateOverrideReason = override;
    const saved = customerItem(await post('/crm/customers', payload));
    return saved;
  },
  async duplicateCheck(name: string, phone: string, businessCreditCode: string) {
    const trimmed = name.trim();
    if (!trimmed) throw new Error('请先填写客户名称');
    const payload: Record<string, string> = { name: trimmed };
    if (phone.trim()) payload.phone = phone.trim();
    if (businessCreditCode.trim()) payload.businessCreditCode = businessCreditCode.trim();
    const data = await post<unknown>('/crm/customers/duplicate-check', payload);
    if (!isObject(data) || !Array.isArray(data.items)) throw new Error('查重结果格式不完整');
    return (data.items as unknown[]).map(duplicateHit);
  },
  async owners() {
    const data = await get<unknown>('/crm/owners?active=true');
    if (!Array.isArray(data)) throw new Error('负责人列表格式不正确');
    return data.map(ownerItem);
  },
  async contacts(customerId: string) {
    const data = await get<unknown>(itemPath('/crm/customers', customerId) + '/contacts');
    if (!isObject(data) || !Array.isArray(data.items)) throw new Error('联系人列表格式不正确');
    return { items: data.items.map(value => contactItem(value, customerId)) };
  },
  async saveContact(customerId: string, contactId: string | null, input: ContactInput) {
    const name = input.name.trim();
    if (!name || name.length > 64) throw new Error('联系人姓名需为 1–64 字');
    if (input.position.length > 64) throw new Error('职务最多 64 字');
    if (input.phone.trim() && !/^\d{6,20}$/.test(input.phone.trim())) throw new Error('联系人电话格式不正确');
    if (input.email.trim() && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(input.email.trim())) throw new Error('联系人邮箱格式不正确');
    if (input.note.length > 500) throw new Error('联系人备注最多 500 字');
    const payload = { name, position: input.position.trim(), phone: input.phone.trim(), email: input.email.trim(), note: input.note.trim(), isPrimary: input.isPrimary, status: input.status };
    const path = itemPath('/crm/customers', customerId) + '/contacts';
    const saved = contactItem(contactId
      ? await post(itemPath(path, contactId), payload, 'PUT')
      : await post(path, payload), customerId);
    if (contactId && saved.id !== contactId) throw new Error('保存结果与当前联系人不一致，请刷新核对');
    return saved;
  },
  async candidates(customerId: string, type: CandidateType, keyword: string, page: number) {
    const query = new URLSearchParams({ type });
    if (keyword.trim()) query.set('keyword', keyword.trim());
    return pageOf(itemPath('/crm/customers', customerId) + '/candidates', query, page, candidateItem);
  },
  async assignOwners(customerId: string, ownerIds: string[], handoverNote: string) {
    const unique = [...new Set(ownerIds.map(idValue).filter(Boolean))];
    if (!unique.length) throw new Error('请至少选择一位负责人');
    if (unique.length !== ownerIds.length) throw new Error('负责人名单存在重复项，请重新选择');
    if (handoverNote.length > 200) throw new Error('分工说明最多 200 字');
    const payload: Record<string, unknown> = { ownerIds: unique, ownerId: unique[0] };
    if (handoverNote.trim()) payload.handoverNote = handoverNote.trim();
    const data = await post<unknown>(itemPath('/crm/customers', customerId) + '/owner', payload, 'PUT');
    if (!isObject(data) || !Array.isArray(data.ownerIds)) throw new Error('负责人保存结果缺少回执名单，请刷新核对');
    const saved = data.ownerIds.map(idValue).filter(Boolean);
    if (saved.length !== unique.length || saved.some((id, index) => id !== unique[index])) throw new Error('负责人保存结果与提交顺序不一致，请刷新核对');
    return { ownerIds: saved, ownerNames: stringList(data.ownerNames) };
  },
  async link(customerId: string, type: 'MALL' | 'TICKET', sourceId: string) {
    const saved = customerItem(await post(itemPath('/crm/customers', customerId) + '/links', { type, sourceId }));
    if (saved.id !== customerId) throw new Error('关联结果与当前客户不一致，请刷新核对');
    return saved;
  },
  async customerOrders(customerId: string, page: number) {
    return pageOf(itemPath('/crm/customers', customerId) + '/mall-orders', new URLSearchParams(), page,
      value => customerOrderItem(value, customerId));
  },
  async ticketPass(customerId: string) {
    return ticketPassItem(await get(itemPath('/crm/customers', customerId) + '/ticket-pass'));
  },
  async benefits(customerId: string) {
    const data = await get<unknown>(itemPath('/crm/customers', customerId) + '/benefits');
    if (!Array.isArray(data)) throw new Error('会员权益列表格式不正确');
    return data.map(value => benefitItem(value, customerId));
  },
  async createBenefit(customerId: string, input: BenefitInput) {
    const payload = benefitPayload(input);
    const saved = benefitItem(await post(itemPath('/crm/customers', customerId) + '/benefits', payload), customerId);
    if (saved.used !== 0) throw new Error('新增权益的已用次数应为 0，请刷新核对');
    return saved;
  },
  async updateBenefit(customerId: string, benefitId: string, version: number, input: BenefitInput) {
    const payload = { ...benefitPayload(input), version };
    const saved = benefitItem(await post(itemPath(itemPath('/crm/customers', customerId) + '/benefits', benefitId), payload, 'PUT'), customerId);
    if (saved.id !== benefitId) throw new Error('保存结果与当前权益不一致，请刷新核对');
    if (saved.version !== null && saved.version <= version) throw new Error('权益版本未更新，请刷新后重试');
    return saved;
  },
  async redemptions(customerId: string, page: number) {
    return pageOf(itemPath('/crm/customers', customerId) + '/benefit-redemptions', new URLSearchParams(), page, redemptionItem);
  },
  async activities(customerId: string) {
    const data = await get<unknown>(itemPath('/crm/customers', customerId) + '/activities');
    if (!Array.isArray(data)) throw new Error('客户业务记录格式不正确');
    return data.map(value => activityItem(value, customerId));
  },
  async followUps(customerId: string, keyword: string, page: number) {
    const query = new URLSearchParams();
    if (keyword.trim()) query.set('keyword', keyword.trim());
    return pageOf(itemPath('/crm/customers', customerId) + '/follow-ups', query, page, value => {
      const row = activityItem(value, customerId);
      if (row.kind !== 'FOLLOW_UP') throw new Error('跟进列表包含非跟进记录，请核对后端筛选');
      return row;
    });
  },
  async createFollowUp(customerId: string, input: { title: string; date: string; note: string; nextPlan: string; nextFollowUpDate: string }) {
    const title = input.title.trim();
    if (!title || title.length > 200) throw new Error('跟进事项需为 1–200 字');
    if (!/^\d{4}-\d{2}-\d{2}$/.test(input.date)) throw new Error('请选择跟进日期');
    if (input.nextFollowUpDate && !/^\d{4}-\d{2}-\d{2}$/.test(input.nextFollowUpDate)) throw new Error('下次跟进日期格式不正确');
    if (input.nextPlan.length > 500 || input.note.length > 2000) throw new Error('跟进内容超出长度限制');
    const payload = {
      customerId, kind: 'FOLLOW_UP', title, date: input.date, note: input.note.trim(),
      nextPlan: input.nextPlan.trim(), nextFollowUpDate: input.nextFollowUpDate || null,
    };
    const saved = activityItem(await post('/crm/activities', payload), customerId);
    if (saved.kind !== 'FOLLOW_UP') throw new Error('跟进保存结果类型不正确，请刷新核对');
    return saved;
  },
  async reminders(days: number) {
    if (!FOLLOW_UP_DAYS.includes(days as 7 | 30 | 90)) throw new Error('跟进提醒天数仅支持 7、30、90 天');
    const data = await get<unknown>('/crm/follow-ups/reminders?scope=authorized&days=' + days);
    const items = Array.isArray(data) ? data : isObject(data) && Array.isArray(data.items) ? data.items : null;
    if (!items) throw new Error('跟进提醒列表格式不正确');
    return items.map(reminderItem);
  },
  async customerAudit(customerId: string, actionGroup: 'OWNER' | '', page: number) {
    const query = new URLSearchParams();
    if (actionGroup) query.set('actionGroup', actionGroup);
    return pageOf(itemPath('/crm/customers', customerId) + '/audit', query, page, value => {
      const row = customerAuditItem(value);
      if (row.customerId !== customerId) throw new Error('操作记录归属与当前客户不一致');
      if (actionGroup === 'OWNER' && !/OWNER|负责人/.test(row.action)) throw new Error('负责人变更记录与筛选条件不一致');
      return row;
    });
  },
  async customerAudits(filter: CustomerAuditFilter, page: number) {
    const query = new URLSearchParams();
    if (filter.keyword?.trim()) query.set('keyword', filter.keyword.trim());
    if (filter.operator?.trim()) query.set('operator', filter.operator.trim());
    if (filter.source) query.set('source', filter.source);
    if (filter.from) query.set('from', filter.from);
    if (filter.to) query.set('to', filter.to);
    return pageOf('/crm/customer-audits', query, page, value => {
      const row = customerAuditItem(value);
      if (filter.source && row.source !== filter.source) throw new Error('客户操作记录来源与筛选条件不一致');
      if (filter.operator?.trim() && row.operatorName !== filter.operator.trim()) throw new Error('客户操作记录操作人与筛选条件不一致');
      return row;
    });
  },
  async mallMembers(query: { keyword: string; linked: '' | 'true' | 'false' }, page: number) {
    const search = new URLSearchParams();
    if (query.keyword.trim()) search.set('keyword', query.keyword.trim());
    if (query.linked) search.set('linked', query.linked);
    return pageOf('/crm/mall-members', search, page, value => {
      const row = mallMemberItem(value);
      if (query.linked === 'true' && !row.customerId) throw new Error('已关联筛选返回了未关联会员');
      if (query.linked === 'false' && row.customerId) throw new Error('未关联筛选返回了已关联会员');
      return row;
    });
  },
  async mallOrders(query: { keyword: string; linked: '' | 'true' | 'false' }, page: number) {
    const search = new URLSearchParams();
    if (query.keyword.trim()) search.set('keyword', query.keyword.trim());
    if (query.linked) search.set('linked', query.linked);
    return pageOf('/crm/mall-orders', search, page, value => {
      const row = mallOrderItem(value);
      if (query.linked === 'true' && !row.customerId) throw new Error('已关联筛选返回了未关联订单');
      if (query.linked === 'false' && row.customerId) throw new Error('未关联筛选返回了已关联订单');
      return row;
    });
  },
  async mallOrderCandidates(orderId: string, keyword: string, page: number) {
    const search = new URLSearchParams();
    if (keyword.trim()) search.set('keyword', keyword.trim());
    return pageOf('/crm/mall-orders/' + encodeURIComponent(orderId) + '/candidates', search, page, candidateItem);
  },
  async linkMallOrder(orderId: string, customerId: string) {
    const saved = mallOrderItem(await post('/crm/mall-orders/' + encodeURIComponent(orderId) + '/customer', { customerId }, 'PUT'));
    if (saved.id !== orderId || saved.customerId !== customerId) throw new Error('订单关联结果未能确认，请刷新核对');
    return saved;
  },
  async importBatches(keyword: string, page: number) {
    const search = new URLSearchParams();
    if (keyword.trim()) search.set('keyword', keyword.trim());
    return pageOf(importPath, search, page, value => importBatch(value));
  },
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
