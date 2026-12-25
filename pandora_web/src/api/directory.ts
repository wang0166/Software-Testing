import { CRM_PAGE_SIZE, get, post, pageOf, itemPath, idValue, isObject, isLabel, isCount } from './crm';
import { ApiError } from './http';

// 客户资料展示限定为商城订单模板已有字段；新增时只提交模板字段，编辑时由 existing 保留隐藏字段原值。
// name 是客户档案姓名（导入时按会员备注中的客户姓名匹配）；userName 是商城用户名称（模板 B 列），两者独立。
export interface CustomerDraft {
  name: string; userName?: string | null; memberNote?: string | null;
  memberExpiresAt?: string | null; remark?: string; maskedContact?: string; businessCreditCode?: string;
}
export interface Customer extends CustomerDraft {
  id: string; category: string; business: string; memberTier: string;
  ownerName: string; ownerId: number; ownerIds?: number[]; ownerNames?: string[];
  memberStatus?: string; memberJoinedAt?: string; lastFollowUpAt?: string | null;
  annualCardLimit?: number; annualCardUsed?: number;
  linkedMallMemberId?: string | null; linkedTicketCardId?: string | null;
  // 模板 B、D、E、F、G 列：接口返回时展示，未返回保持 undefined，不补造。
  userName?: string | null; memberNote?: string | null;
  savedAmountFen?: number | null; activityCount?: number | null; nonWinningCount?: number | null;
}
export interface Contact {
  id?: string; customerId?: string; name: string; position?: string; phone?: string; email?: string; note?: string;
  isPrimary: boolean; status: 'ACTIVE' | 'INACTIVE';
}
export interface Candidate { id: string; label: string; detail: string }
export type LinkType = 'MALL' | 'TICKET';
export interface Activity {
  id: string; kind: string; title: string; status: string; date: string; ownerName: string; note: string;
  nextPlan?: string; nextFollowUpDate?: string; participantNames?: string[];
}
export const benefitStatuses: Record<string, string> = { PENDING: '待处理', IN_PROGRESS: '进行中', COMPLETED: '已完成', CANCELLED: '已取消' };
export interface BenefitInput { title: string; total: number; serviceStatus: string }
export interface Benefit extends BenefitInput { id: string; customerId: string; used: number; version?: number }
export interface Reminder {
  activityId: string; customerId: string; customerName: string; title: string; dueDate: string;
  nextPlan?: string; ownerName?: string; status: string; bucket: 'OVERDUE' | 'TODAY' | 'UPCOMING';
}

function benefit(value: unknown, id: string): Benefit {
  if (!isObject(value) || !idValue(value.id) || idValue(value.customerId) !== id || !isLabel(value.title) ||
    !isCount(value.total) || !value.total || !isCount(value.used) || value.used > value.total ||
    !isLabel(value.serviceStatus) || !Object.prototype.hasOwnProperty.call(benefitStatuses, value.serviceStatus) ||
    (value.version != null && !isCount(value.version))) throw new Error('权益资料或客户归属异常');
  return { id: idValue(value.id), customerId: id, title: value.title, total: value.total, used: value.used,
    serviceStatus: value.serviceStatus, version: isCount(value.version) ? value.version : undefined };
}

export function chinaDate(now: Date) {
  return new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit' }).format(now);
}
function isDay(value: unknown): value is string {
  return typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(Date.parse(value)) &&
    new Date(value).toISOString().slice(0, 10) === value;
}
function matchesFollowUp(row: Customer, filters: Filters) {
  if (filters.withoutFollowUp === 'true') return row.lastFollowUpAt === null || row.lastFollowUpAt === '';
  if (!filters.followedWithinDays) return true;
  const date = row.lastFollowUpAt;
  if (!date || !Number.isFinite(Date.parse(date))) return false;
  const day = isDay(date) ? date : chinaDate(new Date(date));
  const age = (Date.parse(chinaDate(new Date())) - Date.parse(day)) / 86400000;
  return age >= 0 && age <= Number(filters.followedWithinDays);
}
export interface Ticket {
  cardId: string; status?: string; tier: string; validFrom: string; validUntil: string; remainingCount: number; totalCount: number; usedCount: number;
  history: { id: string; eventName: string; usedAt: string; venue?: string; status?: string }[];
}
export interface AuditEntry {
  customerId?: string; customerName?: string; operatorName?: string; createdAt: string; action: string; summary?: string; source: string;
  changes?: { field: string; before: string | null; after: string | null }[];
}
export interface MallMember {
  memberId: string; memberName: string;
  // 模板 B–G 列；会员编号仅供接口与关联使用，不作为姓名缺失时的显示值。
  userName?: string | null; memberExpiresAt?: string | null; memberNote?: string | null;
  savedAmountFen?: number | null; activityCount?: number | null; nonWinningCount?: number | null;
  customerId?: string; customerName?: string;
}
export interface MallOrder {
  id: string; orderNumber: string; productSummary: string; amountFen: number; status: string; orderedAt: string;
  customerId?: string; customerName?: string; memberId?: string; memberName?: string; paidAt?: string; batchId?: string;
  // 模板 B、D 与 I–T 列，缺值保持 null/undefined，不用订单金额或支付时间补齐。
  userName?: string | null; memberNote?: string | null; recipientName?: string | null; recipientPhone?: string | null;
  recipientAddress?: string | null; transactionNumber?: string | null; courierCompany?: string | null;
  trackingNumber?: string | null; paidAmountFen?: number | null; paymentStatus?: string | null;
}
type Filters = Record<string, string>;
const base = '/crm/customers';
const path = (id: string) => itemPath(base, id);
function query(filters: Filters) {
  const result = new URLSearchParams();
  for (const [key, value] of Object.entries(filters)) if (value.trim()) result.set(key, value.trim());
  return result;
}
const TEMPLATE_TEXT_KEYS = ['userName', 'memberNote', 'memberExpiresAt', 'memberExpiresOn', 'recipientName', 'recipientPhone',
  'recipientAddress', 'transactionNumber', 'courierCompany', 'trackingNumber', 'paymentStatus'] as const;
const TEMPLATE_COUNT_KEYS = ['savedAmountFen', 'activityCount', 'nonWinningCount', 'paidAmountFen'] as const;
function checkTemplateFields(row: Record<string, unknown>, message: string) {
  for (const key of TEMPLATE_TEXT_KEYS) {
    if (row[key] != null && typeof row[key] !== 'string') throw new Error(message);
  }
  for (const key of TEMPLATE_COUNT_KEYS) {
    if (row[key] != null && !isCount(row[key])) throw new Error(message);
  }
}
function providedField(row: object, key: string) {
  return Object.prototype.hasOwnProperty.call(row, key) && (row as Record<string, unknown>)[key] !== undefined;
}
function normalizedTemplateText(value: unknown) {
  if (typeof value !== 'string') return null;
  const text = value.trim();
  return text ? text : null;
}
function customer(row: unknown): Customer {
  if (!isObject(row) || !idValue(row.id) || !isLabel(row.name) || !['PERSON', 'COMPANY'].includes(String(row.category))
    || typeof row.business !== 'string' || typeof row.memberTier !== 'string') throw new Error('客户档案字段不完整');
  checkTemplateFields(row, '客户档案字段不完整');
  if (row.ownerIds != null && (!Array.isArray(row.ownerIds) || !Array.isArray(row.ownerNames) ||
      !row.ownerIds.every(isCount) || row.ownerNames.length !== row.ownerIds.length || row.ownerIds[0] !== row.ownerId)) {
    throw new Error('负责人分工不完整，请核对客户档案');
  }
  const result = { ...row, id: idValue(row.id) } as Customer;
  // 用户名称返回 null、空串或全空格时与未返回一样不展示、不补造、不提交；不能用客户姓名顶替。
  if (providedField(result, 'userName') && normalizedTemplateText(result.userName) === null) delete result.userName;
  return result;
}
function confirmCustomer(row: unknown, id: string) {
  const result = customer(row);
  if (result.id !== id) throw new Error('返回客户不一致，请刷新核对');
  return result;
}
function customers(filters: Filters, page: number) {
  const params = query(filters);
  return pageOf(base, params, page, value => {
    const row = customer(value);
    if ((['category', 'memberTier', 'memberStatus'] as const).some(key => params.has(key) && params.get(key) !== row[key]) ||
        (params.has('ownerId') && !(row.ownerIds ?? [row.ownerId]).some(id => String(id) === params.get('ownerId'))) ||
        !matchesFollowUp(row, filters)) {
      throw new Error('客户与筛选条件不符，请核对后端是否支持该筛选');
    }
    return row;
  });
}
export function isMasked(value?: string) { return /[*•]|隐藏|已脱敏/.test(value ?? ''); }
function contact(value: unknown, customerId: string): Contact {
  if (!isObject(value) || idValue(value.customerId) !== customerId || !idValue(value.id) || !isLabel(value.name)
    || typeof value.isPrimary !== 'boolean' || !['ACTIVE','INACTIVE'].includes(String(value.status))) throw new Error('联系人资料或客户归属异常');
  return { ...value, id: idValue(value.id), customerId } as Contact;
}
function activity(value: unknown, id: string): Activity {
  if (!isObject(value) || !idValue(value.id) || idValue(value.customerId) !== id || !isLabel(value.title) || !isLabel(value.kind)
    || (value.participantNames != null && !Array.isArray(value.participantNames))) throw new Error('业务记录或客户归属异常');
  const row = { ...value, id: idValue(value.id) } as Activity;
  if (row.kind === 'FOLLOW_UP' && typeof row.note === 'string') {
    const parts = /^跟进方式：([^\n]*)\n沟通内容：([^\n]*)\n客户反馈：([^\n]*)\n下次计划：([^\n]*)\n下次日期：([^\n]*)$/.exec(row.note.replace(/\r\n/g, '\n'));
    if (parts) {
      row.note = [parts[1], parts[2], parts[3] && '反馈：' + parts[3]].filter(Boolean).join(' · ');
      row.nextPlan ||= parts[4];
      row.nextFollowUpDate ||= parts[5];
    }
  }
  return row;
}
function order(value: unknown, customerId?: string): MallOrder {
  if (!isObject(value) || !idValue(value.id) || !isLabel(value.orderNumber) || !isLabel(value.productSummary)
    || !isCount(value.amountFen) || !isLabel(value.status) || !isLabel(value.orderedAt)) throw new Error('订单资料或金额无效');
  checkTemplateFields(value, '订单资料或金额无效');
  if ((customerId && idValue(value.customerId) !== customerId) || ((value.customerId != null || value.customerName) && !idValue(value.customerId))) throw new Error('订单客户归属不一致');
  return { ...value, id: idValue(value.id), customerId: idValue(value.customerId) } as MallOrder;
}
function candidate(row: unknown): Candidate {
  if (!isObject(row) || !idValue(row.id) || !isLabel(row.label)) throw new Error('候选资料不完整');
  return { id: idValue(row.id), label: row.label, detail: isLabel(row.detail) ? row.detail : '' };
}

function checkLinkedFilter(linked: string | undefined, customerId: string) {
  if ((linked === 'true' && !customerId) || (linked === 'false' && customerId)) {
    throw new Error('客户关联状态与筛选条件不符');
  }
}

export const directory = {
  customers,
  async duplicates(name: string, phone?: string, businessCreditCode?: string) {
    try {
      const data = await post<{ items: { customer?: { name: string }; matchedFields: string[] }[] }>(base + '/duplicate-check',
        { name: name.trim(), phone: phone || undefined, businessCreditCode: businessCreditCode || undefined });
      if (!Array.isArray(data?.items)) throw new Error('客户查重结果不完整');
      return { partial: false, items: data.items.map(row => ({
        name: isLabel(row.customer?.name) ? row.customer.name : '潜在重复客户（受限）',
        reason: Array.isArray(row.matchedFields) ? row.matchedFields.join('、') : '信息匹配',
      })) };
    } catch (error) {
      if (!(error instanceof ApiError) || ![404, 405, 501].includes(error.httpStatus)) throw error;
      const data = await customers({ keyword: name }, 1);
      return { partial: true, items: data.items.map(row => ({ name: row.name, reason: '关键词匹配' })) };
    }
  },
  async requestChange(current: Customer, name: string) {
    const result = await post<unknown>(path(current.id) + '/change-requests',
      { name: name.trim(), business: current.business, remark: current.remark ?? '' });
    if (!isObject(result) || !idValue(result.id) || idValue(result.customerId) !== current.id || result.status !== 'PENDING')
      throw new Error('服务器未确认审批申请，请刷新核对');
  },
  async saveCustomer(draft: CustomerDraft, current?: Customer) {
    const name = draft.name.trim();
    if (!name) throw new Error('请填写客户姓名');
    if (!current) {
      // 后端目前仍把业务类型、会员等级、分类列为新增必填；不提交虚构默认值，也不展示这些模板外字段。
      throw new Error('新增客户暂不可用：后端仍要求模板外的必填资料，暂不支持仅按客户姓名建档');
    }
    const remark = current.remark ?? '';
    const maskedContact = current.maskedContact ?? '';
    // 商城用户名称、会员备注属于商城模板字段：接口返回时才展示和提交，未返回时保持隐藏且不补造。
    const hasUserName = providedField(current, 'userName');
    let expectedUserName: string | null = null;
    const userName = hasUserName ? normalizedTemplateText(draft.userName === undefined ? current.userName : draft.userName) : undefined;
    if (hasUserName) expectedUserName = userName ?? null;
    const hasMemberNote = providedField(current, 'memberNote');
    let expectedMemberNote: string | null = null;
    const memberNote = hasMemberNote ? (draft.memberNote === undefined ? (current.memberNote ?? null) : (draft.memberNote ?? null)) : undefined;
    if (hasMemberNote) expectedMemberNote = normalizedTemplateText(memberNote);
    const body = {
      name, category: current.category, business: current.business, memberTier: current.memberTier,
      memberExpiresAt: draft.memberExpiresAt || null,
      // 以下字段页面不再展示，编辑时原样保留旧值，避免被清空。
      remark, maskedContact,
      linkedMallMemberId: current.linkedMallMemberId ?? null, linkedTicketCardId: current.linkedTicketCardId ?? null,
      ...(hasUserName ? { userName } : {}),
      ...(hasMemberNote ? { memberNote } : {}),
    };
    const result = confirmCustomer(await post(path(current.id), body, 'PUT'), current.id);
    if (result.name !== body.name || result.category !== body.category || result.business !== body.business ||
        result.memberTier !== body.memberTier || (result.memberExpiresAt ?? null) !== body.memberExpiresAt ||
        // 后端 optional() 会去除首尾空格，这里按其落库后的形态核对隐藏字段未被改写。
        (result.remark ?? '').trim() !== remark.trim() || (result.maskedContact ?? '').trim() !== maskedContact.trim() ||
        // 编辑商城用户名称时不能改写客户姓名；回执中商城字段也必须与提交值一致。
        (hasUserName && (!providedField(result, 'userName') || normalizedTemplateText(result.userName) !== expectedUserName)) ||
        (hasMemberNote && (!providedField(result, 'memberNote') || normalizedTemplateText(result.memberNote) !== expectedMemberNote))) {
      throw new Error('客户资料未完整确认，请刷新核对后再操作');
    }
    return result;
  },
  async contacts(id: string) {
    const result = await get<{ items: unknown[] }>(path(id) + '/contacts');
    if (!Array.isArray(result?.items)) throw new Error('联系人列表不完整');
    return result.items.map(row => contact(row, id));
  },
  async saveContact(id: string, draft: Contact, sensitive: boolean) {
    const url = path(id) + '/contacts';
    const { name, position, note, phone, email, status, isPrimary } = draft;
    if (!name.trim()) throw new Error('请填写联系人姓名');
    const body = { name: name.trim(), position, note, status, isPrimary: status === 'ACTIVE' && isPrimary,
      phone: sensitive && !isMasked(phone) ? phone?.trim() : undefined,
      email: sensitive && !isMasked(email) ? email?.trim() : undefined };
    const result = contact(await post(draft.id ? itemPath(url, draft.id) : url, body, draft.id ? 'PUT' : 'POST'), id);
    if ((draft.id && result.id !== draft.id) || result.status !== status || result.isPrimary !== body.isPrimary) throw new Error('联系人保存结果不一致，请刷新核对');
    return result;
  },
  candidates(id: string, type: LinkType | 'OWNER', keyword: string, page: number) {
    return pageOf(path(id) + '/candidates', query({ type, keyword }), page, candidate);
  },
  async owners(id: string, ids: string[], note = '', multiple = false) {
    const ownerIds = ids.map(Number);
    if (!ids.length || !ownerIds.every(n => isCount(n) && n > 0) || new Set(ownerIds).size !== ids.length) throw new Error('负责人无效或重复');
    // 多人变更仅提交有序名单，避免旧接口忽略协作人后仍改写主负责人。
    const payload = { ownerId: ownerIds.length === 1 && !multiple ? ownerIds[0] : undefined, ownerIds, handoverNote: note.trim() || undefined };
    const result = confirmCustomer(await post(path(id) + '/owner', payload, 'PUT'), id);
    if (result.ownerId !== ownerIds[0] || ((multiple || ids.length > 1 || result.ownerIds) && result.ownerIds?.join() !== ownerIds.join())) {
      throw new Error('负责人分工未完整确认，请刷新核对');
    }
    return result;
  },
  async link(id: string, type: LinkType, sourceId: string) {
    const result = confirmCustomer(await post(path(id) + '/links', { type, sourceId }), id);
    if ((type === 'MALL' ? result.linkedMallMemberId : result.linkedTicketCardId) !== sourceId) throw new Error('关联结果未确认，请刷新核对');
    return result;
  },
  async activities(id: string) {
    const data = await get<unknown>(path(id) + '/activities');
    if (!Array.isArray(data)) throw new Error('业务记录不完整');
    return data.map(row => activity(row, id));
  },
  async followUps(id: string, keyword: string, page: number) {
    try {
      return await pageOf(path(id) + '/follow-ups', query({ keyword }), page, row => {
        const item = activity(row, id);
        if (item.kind !== 'FOLLOW_UP') throw new Error('后端返回了非跟进记录');
        return item;
      });
    } catch (error) {
      if (!(error instanceof ApiError) || ![404, 405, 501].includes(error.httpStatus)) throw error;
      // 旧版只返回全量业务活动，无单独的跟进接口。
      const rows = (await directory.activities(id)).filter(row => row.kind === 'FOLLOW_UP' &&
        [row.title, row.note, row.date, row.ownerName, row.status].join(' ').includes(keyword.trim()));
      return { items: rows.slice((page - 1) * CRM_PAGE_SIZE, page * CRM_PAGE_SIZE), total: rows.length, page, size: CRM_PAGE_SIZE };
    }
  },
  async ownerOptions() {
    const data = await get<unknown>('/crm/owners?active=true');
    const rows = isObject(data) ? data.items : data;
    if (!Array.isArray(rows)) throw new Error('负责人列表不完整');
    return rows.map(candidate);
  },
  async createFollowUp(customerId: string, input: { title: string; date: string; note: string; nextPlan: string; nextFollowUpDate: string }) {
    const title = input.title.trim();
    if (!title || title.length > 200) throw new Error('跟进事项需为 1–200 字');
    if (!isDay(input.date) || (input.nextFollowUpDate && !isDay(input.nextFollowUpDate))) throw new Error('请核对跟进日期');
    if (input.nextPlan.length > 500 || input.note.length > 2000) throw new Error('跟进内容超出长度限制');
    const saved = activity(await post('/crm/activities', {
      customerId, kind: 'FOLLOW_UP', title, date: input.date, note: input.note.trim(),
      nextPlan: input.nextPlan.trim(), nextFollowUpDate: input.nextFollowUpDate || null,
    }), customerId);
    if (saved.kind !== 'FOLLOW_UP') throw new Error('跟进保存结果类型不正确，请刷新核对');
    return saved;
  },
  async reminders(now = new Date(), days = 3) {
    if (![3, 7, 30, 90].includes(days)) throw new Error('跟进提醒天数仅支持 3、7、30、90 天');
    const data = await get<unknown>('/crm/follow-ups/reminders?scope=authorized&days=' + days);
    const rows = isObject(data) ? data.items : data;
    if (!Array.isArray(rows)) throw new Error('跟进提醒列表不完整');
    const today = chinaDate(now);
    return rows.map((row): Reminder => {
      if (!isObject(row) || !idValue(row.activityId) || !idValue(row.customerId) || !isLabel(row.customerName) ||
        !isDay(row.dueDate) || !isLabel(row.title) || !isLabel(row.status)) throw new Error('跟进提醒字段不完整');
      return { activityId: idValue(row.activityId), customerId: idValue(row.customerId), customerName: row.customerName,
        title: row.title, dueDate: row.dueDate, status: row.status, ownerName: isLabel(row.ownerName) ? row.ownerName : '',
        nextPlan: isLabel(row.nextPlan) ? row.nextPlan : '',
        bucket: row.dueDate < today ? 'OVERDUE' : row.dueDate === today ? 'TODAY' : 'UPCOMING' };
    }).filter(row => !['COMPLETED', 'CANCELLED'].includes(row.status)).sort((a, b) => a.dueDate.localeCompare(b.dueDate));
  },
  async benefits(id: string) {
    const data = await get<unknown>(path(id) + '/benefits');
    if (!Array.isArray(data)) throw new Error('权益列表不完整');
    return data.map(row => benefit(row, id));
  },
  async saveBenefit(id: string, input: BenefitInput, current?: Benefit) {
    const title = input.title.trim();
    const { total, serviceStatus } = input;
    if (!title || title.length > 200) throw new Error('请填写 1 至 200 字的权益名称');
    if (!isCount(total) || total < 1 || total > 2147483647) throw new Error('权益次数必须为正整数且不超过 2147483647');
    if (!Object.prototype.hasOwnProperty.call(benefitStatuses, serviceStatus)) throw new Error('履约状态无效');
    if (current && idValue(current.customerId) !== id) throw new Error('权益客户归属不符');
    if (current && !isCount(current.version)) throw new Error('缺少权益版本，请刷新后核对');
    if (current && total < current.used) throw new Error('总次数不能低于已用次数');
    const url = path(id) + '/benefits';
    const response = await post(current ? itemPath(url, current.id) : url,
      { title, total, serviceStatus, version: current?.version }, current ? 'PUT' : 'POST');
    const saved = benefit(response, id);
    if (saved.version === undefined || saved.title !== title || saved.total !== total || saved.serviceStatus !== serviceStatus ||
        saved.used !== (current?.used ?? 0) || (current && (saved.id !== idValue(current.id) || saved.version <= current.version!))) {
      throw new Error('权益保存结果未确认，请刷新核对');
    }
    return saved;
  },
  redemptions(id: string, page: number) {
    return pageOf(path(id) + '/benefit-redemptions', new URLSearchParams(), page, row => {
      if (!isObject(row) || (row.customerId != null && idValue(row.customerId) !== id) || !idValue(row.id) || !idValue(row.benefitId) ||
          !isLabel(row.benefitTitle) || !isLabel(row.redeemedAt)) throw new Error('核销记录或客户归属异常');
      return { title: row.benefitTitle, at: row.redeemedAt, operator: isLabel(row.operatorName) ? row.operatorName : '—',
        activity: isLabel(row.activityTitle) ? row.activityTitle : '', note: isLabel(row.note) ? row.note : '',
        corrected: row.corrected === true };
    });
  },
  async ticket(id: string, cardId?: string | null) {
    const data = await get<Ticket | null>(path(id) + '/ticket-pass');
    if (data === null) return null;
    if (!data || !isLabel(data.cardId) || (cardId && data.cardId !== cardId) || !Array.isArray(data.history) || ![data.usedCount, data.totalCount, data.remainingCount].every(isCount)
      || data.totalCount !== data.usedCount + data.remainingCount) throw new Error('年卡资料与客户档案不一致，请核对');
    return data;
  },
  members(filters: Filters, page: number) {
    return pageOf('/crm/mall-members', query(filters), page, row => {
      if (!isObject(row) || !idValue(row.memberId) || (row.memberName != null && typeof row.memberName !== 'string') || (row.customerId != null && !idValue(row.customerId)) || (row.customerName && !idValue(row.customerId))) throw new Error('商城会员资料不完整');
      checkTemplateFields(row, '商城会员资料不完整');
      checkLinkedFilter(filters.linked, idValue(row.customerId));
      // 仅在后端确实返回到期日字段时归一化，避免把“未返回”误当成“已返回空值”。
      const hasExpires = Object.prototype.hasOwnProperty.call(row, 'memberExpiresAt') || Object.prototype.hasOwnProperty.call(row, 'memberExpiresOn');
      const result: Record<string, unknown> = { ...row, memberId: idValue(row.memberId), customerId: idValue(row.customerId) };
      if (hasExpires) result.memberExpiresAt = row.memberExpiresAt ?? row.memberExpiresOn ?? null;
      return result as unknown as MallMember;
    });
  },
  orders(filters: Filters, page: number, customerId?: string) {
    return pageOf(customerId ? path(customerId) + '/mall-orders' : '/crm/mall-orders', query(filters), page, row => {
      const item = order(row, customerId);
      checkLinkedFilter(filters.linked, item.customerId ?? '');
      return item;
    });
  },
  orderCandidates(id: string, keyword: string, page: number) {
    return pageOf(itemPath('/crm/mall-orders', id) + '/candidates', query({ keyword }), page, candidate);
  },
  async matchOrder(id: string, customerId: string) {
    const row = order(await post(itemPath('/crm/mall-orders', id) + '/customer', { customerId }, 'PUT'), customerId);
    if (row.id !== id) throw new Error('返回订单不一致，请刷新核对');
    return row;
  },
  async audits(filters: Filters, page: number, customerId?: string) {
    const params = query(filters);
    const result = await pageOf(customerId ? path(customerId) + '/audit' : '/crm/customer-audits', params, page, row => {
      if (!isObject(row) || !isLabel(row.createdAt) || !isLabel(row.action) || !isLabel(row.source)) throw new Error('客户操作记录不完整');
      if (customerId ? idValue(row.customerId) !== customerId : !idValue(row.customerId) || !isLabel(row.customerName)) {
        throw new Error('审计记录客户归属异常');
      }
      if (params.has('source') && params.get('source') !== row.source) throw new Error('审计来源与筛选条件不符');
      if (params.has('operator') && params.get('operator') !== row.operatorName) throw new Error('审计操作人与筛选条件不符');
      if (row.changes != null && (!Array.isArray(row.changes) || row.changes.some(change => !isObject(change) || !isLabel(change.field)
        || ![change.before, change.after].every(v => v === null || typeof v === 'string')))) throw new Error('审计变更字段格式错误');
      return row as unknown as AuditEntry;
    });
    // 旧后端忽略 actionGroup，保留原始分页供逐页查阅，不误报筛选总数。
    const items = filters.actionGroup === 'OWNER' ? result.items.filter(row => /OWNER|负责人/i.test(row.action)) : result.items;
    return { ...result, items, mixed: items.length !== result.items.length };
  },
};
