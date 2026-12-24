// 演示模式（仅在开发环境主动勾选演示模式时启用）的客户与商城示例数据。
// 真实模式下不会加载本模块数据，也不代表服务器上的真实记录。

type Row = Record<string, unknown>;

// 演示模式不解析真实文件，也不允许把固定示例批次当成本次上传结果返回。
export const DEMO_IMPORT_MESSAGE = '演示模式仅供查看示例数据，请切换标准模式进行实际导入';

function shanghaiDay(offsetDays = 0) {
  const now = new Date(Date.now() + offsetDays * 86400000);
  return new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit' }).format(now);
}

const owners = [
  { id: '1', label: '管理员', detail: '演示管理员' },
  { id: '2', label: '演示员工甲', detail: '客户服务' },
  { id: '3', label: '演示员工乙', detail: '商城运营' },
];

const customers: Row[] = [
  { id: 'c-1001', name: '林溪', category: 'PERSON', business: '线上商城', memberTier: '普通会员',
    ownerId: 1, ownerName: '管理员', ownerIds: [1], ownerNames: ['管理员'],
    remark: '演示档案备注，不作为会员备注展示', maskedContact: '138****0001',
    memberExpiresAt: '2027-06-30', userName: '海风小铺', memberNote: '林溪',
    savedAmountFen: 12800, activityCount: 3, nonWinningCount: 1,
    linkedMallMemberId: 'M-2001', linkedTicketCardId: 'T-3001', memberStatus: 'ACTIVE',
    lastFollowUpAt: '2026-12-22T10:00:00+08:00' },
  { id: 'c-1002', name: '周宁', category: 'PERSON', business: '线上商城', memberTier: '银卡会员',
    ownerId: 1, ownerName: '管理员', ownerIds: [1, 2], ownerNames: ['管理员', '演示员工甲'],
    remark: '', maskedContact: '138****0002',
    memberExpiresAt: '2027-03-15', userName: '周宁', memberNote: '周宁',
    savedAmountFen: 5600, activityCount: 2, nonWinningCount: 0,
    linkedMallMemberId: 'M-2002', linkedTicketCardId: null, memberStatus: 'ACTIVE',
    lastFollowUpAt: '2026-12-20T15:30:00+08:00' },
  { id: 'c-1003', name: '许禾', category: 'PERSON', business: '线上商城', memberTier: '普通会员',
    ownerId: 2, ownerName: '演示员工甲', ownerIds: [2], ownerNames: ['演示员工甲'],
    remark: '', maskedContact: '138****0003',
    memberExpiresAt: '2026-12-31', userName: '许禾', memberNote: '许禾',
    savedAmountFen: 0, activityCount: 0, nonWinningCount: 0,
    linkedMallMemberId: 'M-2003', linkedTicketCardId: null, memberStatus: 'ACTIVE',
    lastFollowUpAt: null },
  { id: 'c-1004', name: '许禾', category: 'PERSON', business: '线上商城', memberTier: '普通会员',
    ownerId: 3, ownerName: '演示员工乙', ownerIds: [3], ownerNames: ['演示员工乙'],
    remark: '', maskedContact: '138****0004',
    memberExpiresAt: '2027-01-20', userName: '许禾', memberNote: '许禾',
    savedAmountFen: 3000, activityCount: 1, nonWinningCount: 1,
    linkedMallMemberId: null, linkedTicketCardId: null, memberStatus: 'ACTIVE',
    lastFollowUpAt: null },
  { id: 'c-1005', name: '唐遥', category: 'PERSON', business: '线上商城', memberTier: '普通会员',
    ownerId: 1, ownerName: '管理员', ownerIds: [1], ownerNames: ['管理员'],
    remark: '', maskedContact: '',
    memberExpiresAt: null, userName: '唐遥', memberNote: null,
    savedAmountFen: null, activityCount: 0, nonWinningCount: null,
    linkedMallMemberId: null, linkedTicketCardId: null, memberStatus: 'ACTIVE',
    lastFollowUpAt: null },
];

const members: Row[] = [
  { memberId: 'M-2001', memberName: '海风小铺', userName: '海风小铺', memberExpiresAt: '2027-06-30', memberNote: '林溪',
    savedAmountFen: 12800, activityCount: 3, nonWinningCount: 1, customerId: 'c-1001', customerName: '林溪' },
  { memberId: 'M-2002', memberName: '周宁', userName: '周宁', memberExpiresAt: '2027-03-15', memberNote: '周宁',
    savedAmountFen: 5600, activityCount: 2, nonWinningCount: 0, customerId: 'c-1002', customerName: '周宁' },
  { memberId: 'M-2003', memberName: '许禾', userName: '许禾', memberExpiresAt: '2026-12-31', memberNote: '许禾',
    savedAmountFen: 0, activityCount: 0, nonWinningCount: 0, customerId: 'c-1003', customerName: '许禾' },
  { memberId: 'M-2004', memberName: '唐遥', userName: '唐遥', memberExpiresAt: null, memberNote: '唐遥',
    savedAmountFen: null, activityCount: 0, nonWinningCount: null, customerId: null },
  { memberId: 'M-2005', memberName: '商城小号', userName: '商城小号', memberExpiresAt: null, memberNote: '林溪',
    savedAmountFen: 0, activityCount: 1, nonWinningCount: 0, customerId: null },
];

const commonOrder = {
  status: '已完成', orderedAt: '2026-12-20T10:00:00+08:00', paymentStatus: '已支付',
  amountFen: 10000, courierCompany: '顺丰速运', batchId: 'demo-batch-1',
};

const orders: Row[] = [
  { ...commonOrder, id: 'o-1001', orderNumber: 'QA001', productSummary: '星球大战限定手办 ×1', paidAmountFen: 8000,
    customerId: 'c-1001', customerName: '林溪', userName: '周宁', memberNote: '林溪', recipientName: '周宁',
    recipientPhone: '138****0002', recipientAddress: '上海市浦东新区演示路 1 号',
    transactionNumber: '4200001234202612200000000001', trackingNumber: 'SF1234567890123' },
  { ...commonOrder, id: 'o-1002', orderNumber: 'QA002', productSummary: '星球大战主题徽章套装', paidAmountFen: 8000,
    customerId: 'c-1002', customerName: '周宁', userName: '周宁', memberNote: '周宁', recipientName: '林溪',
    recipientPhone: '138****0001', recipientAddress: '上海市徐汇区演示路 2 号',
    transactionNumber: '0202612200001234', courierCompany: '京东物流', trackingNumber: 'JD0001234567890' },
  { ...commonOrder, id: 'o-1003', orderNumber: 'QA003', productSummary: '宇宙大爆炸纪念海报', paidAmountFen: 0,
    customerId: 'c-1001', customerName: '林溪', userName: '商城小号', memberNote: ' 林溪 ', recipientName: '代收人',
    recipientPhone: '139****0003', recipientAddress: '上海市静安区演示路 3 号',
    transactionNumber: '4200001234202612200000000003', courierCompany: '中通快递', trackingNumber: 'ZT75312345678' },
  { ...commonOrder, id: 'o-1004', orderNumber: 'QA004', productSummary: '星球大战鼠标垫', paidAmountFen: 8000,
    userName: '林溪', memberNote: '', recipientName: '林溪', recipientPhone: '138****0001',
    recipientAddress: '上海市浦东新区演示路 1 号', transactionNumber: '4200001234202612200000000004',
    trackingNumber: 'SF1234567890124' },
  { ...commonOrder, id: 'o-1005', orderNumber: 'QA005', productSummary: '宇宙大爆炸主题 T 恤', paidAmountFen: 8000,
    userName: '周宁', memberNote: '唐遥', recipientName: '周宁', recipientPhone: '138****0002',
    recipientAddress: '上海市徐汇区演示路 2 号', transactionNumber: '4200001234202612200000000005',
    trackingNumber: 'SF1234567890125' },
  { ...commonOrder, id: 'o-1006', orderNumber: 'QA006', productSummary: '星球大战模型拼装套件', paidAmountFen: 8000,
    userName: '林溪', memberNote: '许禾', recipientName: '林溪', recipientPhone: '138****0001',
    recipientAddress: '上海市浦东新区演示路 1 号', transactionNumber: '4200001234202612200000000006',
    trackingNumber: 'SF1234567890126' },
  { ...commonOrder, id: 'o-1007', orderNumber: 'QA007', productSummary: '星球大战钥匙扣', paidAmountFen: null,
    userName: '林溪', memberNote: '林溪代收', recipientName: '林溪', recipientPhone: '138****0001',
    recipientAddress: '上海市浦东新区演示路 1 号', transactionNumber: '4200001234202612200000000007',
    trackingNumber: 'SF1234567890127' },
];

const demoBatch = {
  id: 'demo-batch-1', fileName: '线上商城订单导出模板（演示数据）.xlsx', status: 'PREVIEW',
  version: 1, total: 7, ready: 3, duplicate: 0, invalid: 0, unmatched: 4, imported: 0,
};

const reasonByOrder: Record<string, string> = {
  QA004: '会员备注为空', QA005: '未找到姓名对应的客户', QA006: '存在多个同名客户', QA007: '无完全匹配的客户姓名',
};

function batchRows(): Row[] {
  return orders.map((order, index) => {
    const orderNumber = String(order.orderNumber);
    const linked = !!order.customerId;
    return {
      id: 'r-' + (index + 2), rowNumber: index + 2, orderNumber,
      memberName: order.userName, memberNote: order.memberNote,
      customerId: linked ? order.customerId : '', customerName: linked ? order.customerName : null,
      matchType: linked ? 'MEMBER_NOTE' : 'NONE',
      matchReasons: linked ? ['会员备注匹配'] : [reasonByOrder[orderNumber] ?? '待核对'],
      paidAmountFen: order.paidAmountFen, status: linked ? 'READY' : 'UNMATCHED',
      message: linked ? '' : '请在「会员备注」列填写已有客户的姓名，核对后重新导入',
    };
  });
}

const contacts: Row[] = [
  { id: 'ct-7001', customerId: 'c-1001', name: '林溪', position: '本人', phone: '138****0001', email: 'lin**@demo.example', note: '主要联系人', isPrimary: true, status: 'ACTIVE' },
  { id: 'ct-7002', customerId: 'c-1001', name: '代收人', position: '家人', phone: '139****0003', email: '', note: '可代收快递', isPrimary: false, status: 'ACTIVE' },
  { id: 'ct-7003', customerId: 'c-1002', name: '周宁', position: '本人', phone: '138****0002', email: 'zhou**@demo.example', note: '主要联系人', isPrimary: true, status: 'ACTIVE' },
];

const benefits: Row[] = [
  { id: 'b-4001', customerId: 'c-1001', title: '演出年卡优先购', total: 5, used: 2, serviceStatus: 'IN_PROGRESS', version: 3 },
  { id: 'b-4002', customerId: 'c-1001', title: '专属客户参访', total: 2, used: 0, serviceStatus: 'PENDING', version: 1 },
  { id: 'b-4003', customerId: 'c-1002', title: '会员生日礼遇', total: 1, used: 0, serviceStatus: 'PENDING', version: 2 },
  { id: 'b-4004', customerId: 'c-1003', title: '商城满减权益', total: 3, used: 3, serviceStatus: 'COMPLETED', version: 4 },
];

const redemptions: Row[] = [
  { id: 'rd-8001', benefitId: 'b-4001', customerId: 'c-1001', benefitTitle: '演出年卡优先购',
    activityTitle: '星球大战主题演出', note: '已核销 1 次', operatorName: '管理员',
    redeemedAt: '2026-12-10T14:30:00+08:00', corrected: false },
];

const tickets: Record<string, Row> = {
  'c-1001': { cardId: 'T-3001', status: 'ACTIVE', tier: '标准年卡', validFrom: '2026-07-01', validUntil: '2027-06-30',
    totalCount: 10, usedCount: 3, remainingCount: 7,
    history: [{ id: 'th-1', eventName: '星球大战主题演出', usedAt: '2026-12-10T14:30:00+08:00', venue: '上海演示剧场' }] },
};

function activitiesFor(customerId: string): Row[] {
  if (customerId === 'c-1001') return [
    { id: 'a-6001', customerId: 'c-1001', kind: 'FOLLOW_UP', title: '电话回访：确认订单收货', status: 'PENDING',
      date: shanghaiDay(-1), ownerName: '管理员', note: '已电话联系，客户确认收到星球大战手办。',
      nextPlan: '确认会员权益使用计划', nextFollowUpDate: shanghaiDay(2) },
    { id: 'a-6002', customerId: 'c-1001', kind: 'FOLLOW_UP', title: '到店体验邀约', status: 'IN_PROGRESS',
      date: shanghaiDay(-5), ownerName: '管理员', note: '邀请客户参加线下体验活动。',
      nextPlan: '跟进是否到场', nextFollowUpDate: shanghaiDay(0) },
    { id: 'a-6003', customerId: 'c-1001', kind: 'MALL', title: '商城订单售后咨询', status: 'COMPLETED',
      date: shanghaiDay(-8), ownerName: '管理员', note: '已说明发货进度。' },
  ];
  if (customerId === 'c-1002') return [
    { id: 'a-6004', customerId: 'c-1002', kind: 'FOLLOW_UP', title: '权益使用提醒', status: 'PENDING',
      date: shanghaiDay(-3), ownerName: '演示员工甲', note: '提醒客户预约演出年卡场次。',
      nextPlan: '发送场次表', nextFollowUpDate: shanghaiDay(-2) },
  ];
  if (customerId === 'c-1003') return [
    { id: 'a-6005', customerId: 'c-1003', kind: 'FOLLOW_UP', title: '会员到期回访', status: 'PENDING',
      date: shanghaiDay(-1), ownerName: '演示员工甲', note: '会员即将到期，联系确认是否续期。',
      nextPlan: '确认续期意向', nextFollowUpDate: shanghaiDay(6) },
  ];
  return [];
}

const audits: Row[] = [
  { customerId: 'c-1001', customerName: '林溪', operatorName: '管理员', action: 'CUSTOMER_UPDATED', summary: '更新会员到期日',
    source: 'WEB', createdAt: '2026-12-23T09:30:00+08:00',
    changes: [{ field: 'memberExpiresAt', before: '2027-06-01', after: '2027-06-30' },
      { field: 'memberNote', before: '', after: '林溪' }, { field: 'remark', before: '旧档案备注', after: '新档案备注' }] },
  { customerId: 'c-1001', customerName: '林溪', operatorName: '系统同步', action: 'ACTIVITY_CREATED', summary: '新增业务记录',
    source: 'SYSTEM', createdAt: '2026-12-22T15:00:00+08:00',
    changes: [{ field: 'activityTitle', before: null, after: '商城订单售后咨询' }] },
  { customerId: 'c-1002', customerName: '周宁', operatorName: '管理员', action: 'BENEFIT_UPDATED', summary: '权益履约状态更新',
    source: 'WEB', createdAt: '2026-12-21T11:20:00+08:00',
    changes: [{ field: 'benefitStatus', before: 'PENDING', after: 'IN_PROGRESS' }] },
  { customerId: 'c-1005', customerName: '唐遥', operatorName: '管理员', action: 'CUSTOMER_UPDATED', summary: '编辑客户',
    source: 'MOBILE', createdAt: '2026-12-20T18:00:00+08:00',
    changes: [{ field: 'remark', before: '旧备注', after: '新备注' }] },
];

function pageSlice<T>(items: T[], params: URLSearchParams) {
  const page = Math.max(1, Number(params.get('page')) || 1);
  const size = Math.max(1, Number(params.get('size')) || 20);
  return { items: items.slice((page - 1) * size, page * size), page, size, total: items.length };
}

function includesKeyword(values: unknown[], keyword: string) {
  if (!keyword) return true;
  const lower = keyword.toLowerCase();
  return values.some(value => typeof value === 'string' && value.toLowerCase().includes(lower));
}

function filterAudits(list: Row[], params: URLSearchParams, customerId?: string) {
  const keyword = (params.get('keyword') ?? '').trim();
  const source = params.get('source') ?? '';
  const operator = params.get('operator') ?? '';
  const from = params.get('from') ?? '';
  const to = params.get('to') ?? '';
  return list.filter(row => {
    if (customerId && row.customerId !== customerId) return false;
    if (source && row.source !== source) return false;
    if (operator && row.operatorName !== operator) return false;
    const day = String(row.createdAt).slice(0, 10);
    if (from && day < from) return false;
    if (to && day > to) return false;
    return includesKeyword([row.customerName, row.operatorName, row.action, row.summary], keyword);
  });
}

function unsupported() {
  throw new Error('演示模式仅展示示例数据，不支持保存或提交；请切换标准模式连接真实后端');
}

/** 处理演示模式下 /crm 开头的请求，返回与真实接口一致的数据形态；未实现的操作明确失败。 */
export function demoCrmRequest(path: string, init: RequestInit = {}): unknown {
  const method = (init.method ?? 'GET').toUpperCase();
  const url = new URL(path, 'http://demo.local');
  const parts = url.pathname.split('/').filter(Boolean).map(part => decodeURIComponent(part));
  const params = url.searchParams;
  if (parts[0] !== 'crm') unsupported();
  if (method === 'GET' && parts[1] === 'customers') {
    if (parts.length === 2) {
      const keyword = (params.get('keyword') ?? '').trim();
      return pageSlice(customers.filter(row => includesKeyword([row.name, row.userName, row.memberNote], keyword)), params);
    }
    const customer = customers.find(row => row.id === parts[2]);
    if (!customer) throw new Error('演示数据中不存在该客户');
    if (parts.length === 3) return customer;
    if (parts[3] === 'contacts') return { items: contacts.filter(row => row.customerId === customer.id) };
    if (parts[3] === 'activities') return activitiesFor(String(customer.id));
    if (parts[3] === 'follow-ups') {
      const keyword = (params.get('keyword') ?? '').trim();
      const rows = activitiesFor(String(customer.id)).filter(row => row.kind === 'FOLLOW_UP' &&
        includesKeyword([row.title, row.note, row.date, row.ownerName, row.status], keyword));
      return pageSlice(rows, params);
    }
    if (parts[3] === 'benefits') return benefits.filter(row => row.customerId === customer.id);
    if (parts[3] === 'benefit-redemptions') return pageSlice(redemptions.filter(row => row.customerId === customer.id), params);
    if (parts[3] === 'ticket-pass') return tickets[String(customer.id)] ?? null;
    if (parts[3] === 'mall-orders') return pageSlice(orders.filter(row => row.customerId === customer.id), params);
    if (parts[3] === 'audit') return pageSlice(filterAudits(audits, params, String(customer.id)), params);
    if (parts[3] === 'candidates') {
      const type = params.get('type') ?? '';
      const keyword = (params.get('keyword') ?? '').trim();
      const list = type === 'OWNER' ? owners
        : type === 'MALL' ? members.map(member => ({ id: member.memberId, label: member.userName ?? member.memberName,
          detail: '已核验归属' }))
          : [{ id: 'T-3001', label: '标准年卡 T-3001', detail: '有效期至 2027-06-30' }];
      return pageSlice(list.filter(item => includesKeyword([item.label, item.detail], keyword)), params);
    }
  }
  if (method === 'GET' && parts[1] === 'owners' && parts.length === 2) return { items: owners };
  if (method === 'GET' && parts[1] === 'follow-ups' && parts[2] === 'reminders') {
    return customers.flatMap(customer => activitiesFor(String(customer.id))
      .filter(row => row.kind === 'FOLLOW_UP' && !['COMPLETED', 'CANCELLED'].includes(String(row.status)) &&
        typeof row.nextFollowUpDate === 'string' && row.nextFollowUpDate)
      .map(row => ({ activityId: row.id, customerId: customer.id, customerName: customer.name, title: row.title,
        dueDate: row.nextFollowUpDate, status: row.status, ownerName: row.ownerName, nextPlan: row.nextPlan })));
  }
  if (method === 'GET' && parts[1] === 'mall-members' && parts.length === 2) {
    const keyword = (params.get('keyword') ?? '').trim();
    const linked = params.get('linked') ?? '';
    const rows = members.filter(row => (linked === 'true' ? !!row.customerId : linked === 'false' ? !row.customerId : true) &&
      includesKeyword([row.userName, row.memberName, row.memberNote, row.customerName], keyword));
    return pageSlice(rows, params);
  }
  if (method === 'GET' && parts[1] === 'mall-orders') {
    if (parts.length === 2) {
      const keyword = (params.get('keyword') ?? '').trim();
      const linked = params.get('linked') ?? '';
      const rows = orders.filter(row => (linked === 'true' ? !!row.customerId : linked === 'false' ? !row.customerId : true) &&
        includesKeyword([row.orderNumber, row.productSummary, row.userName, row.memberNote, row.customerName], keyword));
      return pageSlice(rows, params);
    }
    if (parts[3] === 'candidates') {
      const keyword = (params.get('keyword') ?? '').trim();
      const list = customers.map(row => ({ id: row.id, label: row.name, detail: row.memberExpiresAt ? '会员到期日 ' + row.memberExpiresAt : '' }));
      return pageSlice(list.filter(item => includesKeyword([item.label], keyword)), params);
    }
  }
  if (method === 'GET' && parts[1] === 'mall-imports') {
    if (parts.length === 2) {
      const keyword = (params.get('keyword') ?? '').trim();
      return pageSlice([demoBatch].filter(row => includesKeyword([row.fileName, row.id], keyword)), params);
    }
    if (parts[2] !== demoBatch.id) throw new Error('演示数据中不存在该导入批次');
    if (parts.length === 3) return demoBatch;
    if (parts[3] === 'rows') {
      const status = params.get('status') ?? '';
      const rows = batchRows().filter(row => !status || row.status === status);
      return pageSlice(rows, params);
    }
  }
  if (method === 'POST' && parts[1] === 'mall-imports') throw new Error(DEMO_IMPORT_MESSAGE);
  if (method === 'GET' && parts[1] === 'customer-audits' && parts.length === 2) {
    return pageSlice(filterAudits(audits, params), params);
  }
  return unsupported();
}
