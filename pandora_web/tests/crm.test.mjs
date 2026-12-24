import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { build } from 'esbuild';
import { resolve } from 'node:path';

await build({ stdin: { contents: "export * from './src/api/crm'; export * from './src/api/directory'; export { setTokens } from './src/api/http';", resolveDir: process.cwd() },
  bundle: true, platform: 'node', format: 'esm', outfile: resolve('dist/tests/crm-bundle.mjs'),
  define: { 'import.meta.env': '{"DEV":false,"VITE_API_BASE":"/api"}' } });
const { crm, directory, setTokens, previewAuditConflicts, previewAuditConflictDetails } = await import('../dist/tests/crm-bundle.mjs');
const memory = new Map();
globalThis.localStorage = { getItem: key => memory.get(key) ?? null, setItem(key, value) { memory.set(key, value); }, removeItem(key) { memory.delete(key); } };
globalThis.window = new EventTarget();
beforeEach(() => { memory.clear(); globalThis.fetch = async () => { throw new Error('测试不能联网'); }; });

const reply = (data, status = 200) => new Response(JSON.stringify({ data, code: status === 200 ? 0 : status, message: status === 409 ? '状态已变化' : 'ok' }), { status });
const preview = { id: 'batch-a', fileName: '模板.xlsx', status: 'PREVIEW', version: 1, total: 4, ready: 1, duplicate: 1, invalid: 1, unmatched: 1, imported: 0 };

test('业务接口尚未部署或拒绝访问，页面客户端保留真实失败', async () => {
  globalThis.fetch = async () => reply(null, 404);
  await assert.rejects(directory.benefits('5'), /接口尚未部署/);
  globalThis.fetch = async () => reply(null, 403);
  await assert.rejects(directory.benefits('5'), error => error.httpStatus === 403);
});

test('Excel 按 multipart 上传且保留鉴权，整批核对后提交只认同一批次的服务端回执', async () => {
  setTokens('test-token');
  const file = new File(['fixture'], '模板.xlsx');
  const readyRow = { id: 'r1', rowNumber: 2, orderNumber: 'A1', memberName: '商城名', memberNote: '林溪',
    customerId: '5', customerName: '林溪', matchType: 'MEMBER_NOTE', matchReasons: ['会员备注匹配'],
    paidAmountFen: 0, status: 'READY', message: '' };
  let result = preview;
  globalThis.fetch = async (path, options) => {
    assert.equal(options.headers.Authorization, 'Bearer test-token');
    if (path === '/api/crm/mall-imports') {
      assert.equal(options.headers['Content-Type'], undefined);
      assert.equal(options.body.get('file').name, '模板.xlsx');
      return reply(result);
    }
    if (path.startsWith('/api/crm/mall-imports/batch-a/rows?')) {
      const query = new URL(path, 'http://fixture').searchParams;
      assert.equal(query.get('status'), 'READY');
      assert.equal(query.get('page'), '1');
      assert.equal(query.get('size'), '20');
      return reply({ items: [readyRow], total: 1, page: 1, size: 20 });
    }
    assert.equal(path, '/api/crm/mall-imports/batch-a/commit');
    assert.deepEqual(JSON.parse(options.body), { version: 1 });
    return reply(result);
  };
  assert.deepEqual(await crm.previewImport(file), preview);
  await assert.rejects(crm.previewImport(new File(['fixture'], '模板.xls')), /xlsx/);
  const audit = await crm.auditImportRows(preview);
  assert.equal(audit.checked, 1);
  assert.deepEqual(audit.issues, []);
  // 服务端仍返回未提交状态时不得当成功。
  await assert.rejects(crm.commitImport(preview, audit), /导入/);
  result = { ...preview, status: 'COMMITTED', version: 2, imported: 1 };
  assert.equal((await crm.commitImport(preview, audit)).imported, 1);
  await assert.rejects(crm.commitImport(preview, { ...audit, version: 2 }), /完整批次/);
});

const customer = { id: 5, name: '客户甲', category: 'COMPANY', business: '商城', memberTier: '企业客户',
  linkedMallMemberId: 'M1', linkedTicketCardId: null, maskedContact: '138****0000', ownerId: 7, ownerName: '员工甲', remark: '' };
const list = items => reply({ items, total: items.length, page: 1, size: 20 });

test('Web 跟进带来源和计划，拒绝跨客户回执，按选择的天数请求提醒', async () => {
  const form = { title: '回访', date: '2026-12-18', note: '已联系', nextPlan: '复访', nextFollowUpDate: '2026-12-20' };
  let customerId = 5;
  globalThis.fetch = async (path, init) => {
    assert.equal(init.headers['X-Client-Source'], 'WEB');
    assert.equal(path, '/api/crm/activities');
    assert.equal(init.method, 'POST');
    assert.deepEqual(JSON.parse(init.body), { ...form, customerId: '5', kind: 'FOLLOW_UP' });
    return reply({ ...form, customerId, kind: 'FOLLOW_UP', id: 3 });
  };
  assert.equal((await directory.createFollowUp('5', form)).nextPlan, '复访');
  customerId = 6;
  await assert.rejects(directory.createFollowUp('5', form), /归属/);
  globalThis.fetch = async path => {
    assert.equal(path, '/api/crm/follow-ups/reminders?scope=authorized&days=90');
    return reply({ items: [] });
  };
  assert.deepEqual(await directory.reminders(new Date(), 90), []);
});

test('拒绝商城关联状态、客户审计操作人与请求不符的结果', async () => {
  globalThis.fetch = async () => list([{ memberId: 'M1', memberName: '甲', customerId: null }]);
  await assert.rejects(directory.members({ linked: 'true' }, 1), /关联状态/);
  globalThis.fetch = async () => list([{ id: 8, orderNumber: 'A', status: 'PAID', orderedAt: '2026-12-18', productSummary: '商品', amountFen: 0, customerId: 5 }]);
  await assert.rejects(directory.orders({ linked: 'false' }, 1), /关联状态/);
  globalThis.fetch = async () => list([{ customerId: 5, customerName: '甲', operatorName: '乙', action: '编辑', createdAt: '2026-12-18', source: 'WEB' }]);
  await assert.rejects(directory.audits({ operator: '丙' }, 1), /操作人/);
});

test('Excel 候选兼容新版客户分类和缺少联系方式的客户', async () => {
  globalThis.fetch = async () => list([{ id: 5, name: '甲', label: null, detail: 'COMPANY' }]);
  const candidates = await crm.importCandidates('1', '2', '', 1);
  assert.equal(candidates.items[0].label, '企业');
});

test('客户分页拒绝忽略等级的旧响应，编辑保留已核验关联且不提交敏感代码', async () => {
  globalThis.fetch = async path => {
    assert.equal(new URL(path, 'http://fixture').searchParams.get('memberTier'), '金卡会员');
    return list([customer]);
  };
  await assert.rejects(directory.customers({ memberTier: '金卡会员' }, 1), /筛选/);
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/customers/5');
    const body = JSON.parse(init.body);
    assert.equal(body.linkedMallMemberId, 'M1');
    assert.ok(!('ownerId' in body || 'businessCreditCode' in body));
    return reply({ ...customer, id: 6 });
  };
  await assert.rejects(directory.saveCustomer(customer, customer), /核对/);
});

test('查重仅在接口缺失时回退名称，拒绝访问不得回退', async () => {
  globalThis.fetch = async path => path.endsWith('duplicate-check') ? reply(null, 405) : list([customer]);
  const result = await directory.duplicates(customer.name);
  assert.equal(result.partial, true);
  assert.equal(result.items.length, 1);
  globalThis.fetch = async () => reply(null, 403);
  await assert.rejects(directory.duplicates(customer.name), e => e.httpStatus === 403);
});

test('联系人更新不把掩码写回，不接受其他客户的联系人', async () => {
  const contact = { id: 'C7', customerId: 5, name: '联系人', isPrimary: true, status: 'ACTIVE', phone: '138****0000', email: 'a***@b.com' };
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/customers/5/contacts/C7');
    const body = JSON.parse(init.body);
    assert.ok(!('phone' in body || 'email' in body));
    return reply({ ...contact, customerId: 6 });
  };
  await assert.rejects(directory.saveContact('5', contact, true), /归属/);
});

test('协作分配不接受只变更主负责人的旧回执，拒绝重复负责人', async () => {
  let sent = 0;
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/customers/5/owner');
    assert.deepEqual(JSON.parse(init.body).ownerIds, [7, 9]);
    assert.ok(!('ownerId' in JSON.parse(init.body)));
    sent++;
    return reply(customer);
  };
  await assert.rejects(directory.owners('5', ['7','7']), /重复/);
  await assert.rejects(directory.owners('5', ['7','9']), /核对/);
  assert.equal(sent, 1);
});

test('商城订单与客户审计均核对归属，金额必须为整数分', async () => {
  const order = { id: 8, customerId: 6, orderNumber: 'A', productSummary: '商品', status: 'PAID', orderedAt: '2026-12-18', amountFen: 0 };
  globalThis.fetch = async () => list([order]);
  await assert.rejects(directory.orders({}, 1, '5'), /归属/);
  order.customerId = 5;
  assert.equal((await directory.orders({}, 1, '5')).items[0].amountFen, 0);
  order.amountFen = 0.1;
  await assert.rejects(directory.orders({}, 1, '5'), /金额/);
  globalThis.fetch = async () => list([{ customerId: 6, action: '编辑', createdAt: '2026-12-18', source: 'WEB' }]);
  await assert.rejects(directory.audits({}, 1, '5'), /归属/);
});

test('商城批次列表逐条校验，客户关联必须与服务器回执一致', async () => {
  globalThis.fetch = async () => list([{ ...preview, imported: 2 }]);
  await assert.rejects(crm.batches('', 1), /批次/);
  globalThis.fetch = async () => reply(customer);
  await assert.rejects(directory.link('5', 'MALL', 'M9'), /核对/);
});

test('跟进接口缺失时只展示当前客户的跟进，权限不足和归属异常均拒绝展示', async () => {
  const record = { id: 3, customerId: 5, title: '复访', kind: 'FOLLOW_UP' };
  globalThis.fetch = async path => path.includes('follow-ups') ? reply(null, 404) : reply([record, { ...record, kind: 'MALL' }]);
  assert.deepEqual((await directory.followUps('5', '复访', 1)).items.map(row => row.kind), ['FOLLOW_UP']);
  globalThis.fetch = async () => reply(null, 403);
  await assert.rejects(directory.followUps('5', '', 1), e => e.httpStatus === 403);
  globalThis.fetch = async () => list([{ ...record, customerId: 4 }]);
  await assert.rejects(directory.followUps('5', '', 1), /归属/);
});

const benefit = { id: 8, customerId: 5, title: '参访', total: 5, used: 2, serviceStatus: 'IN_PROGRESS', version: 3 };
test('权益编辑不发送已用次数，不允许减少到已用以下或拿旧版本当成功', async () => {
  let calls = 0, result = { ...benefit, version: 4 };
  globalThis.fetch = async (path, init) => {
    calls++;
    assert.equal(path, '/api/crm/customers/5/benefits/8');
    assert.equal(init.method, 'PUT');
    assert.deepEqual(JSON.parse(init.body), { title: '参访', total: 5, serviceStatus: 'IN_PROGRESS', version: 3 });
    return reply(result);
  };
  await assert.rejects(directory.saveBenefit('5', { ...benefit, total: 1 }, benefit), /已用/);
  await assert.rejects(directory.saveBenefit('5', benefit, { ...benefit, version: undefined }), /版本/);
  assert.equal(calls, 0);
  assert.equal((await directory.saveBenefit('5', benefit, benefit)).version, 4);
  result = benefit;
  await assert.rejects(directory.saveBenefit('5', benefit, benefit), /核对/);
  result = { ...benefit, customerId: 6, version: 5 };
  await assert.rejects(directory.saveBenefit('5', benefit, benefit), /归属/);
});

test('新增权益校验次数和回执，核销记录不可跨客户', async () => {
  const input = { title: '参访', total: 3, serviceStatus: 'PENDING' };
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/customers/5/benefits');
    assert.equal(init.method, 'POST');
    return reply({ ...benefit, ...input, used: 0, version: 0 });
  };
  await assert.rejects(directory.saveBenefit('5', { ...input, total: 0.5 }), /次数/);
  assert.equal((await directory.saveBenefit('5', input)).used, 0);
  globalThis.fetch = async () => list([{ id: 7, benefitId: 8, customerId: 6, benefitTitle: '参访', redeemedAt: '2026-12-18' }]);
  await assert.rejects(directory.redemptions('5', 1), /归属/);
});

test('客户筛选支持协作负责人，不接受后端忽略会员状态和跟进条件', async () => {
  const item = { ...customer, ownerIds: [7, 9], ownerNames: ['甲', '乙'], memberStatus: 'ACTIVE', lastFollowUpAt: null };
  globalThis.fetch = async () => list([item]);
  assert.equal((await directory.customers({ ownerId: '9', memberStatus: 'ACTIVE', withoutFollowUp: 'true' }, 1)).total, 1);
  for (const filter of [{ownerId: '3'}, {memberStatus: 'EXPIRED'}, {followedWithinDays:'7'}]) {
    await assert.rejects(directory.customers(filter, 1), /筛选/);
  }
  globalThis.fetch = async () => list([customer]);
  await assert.rejects(directory.customers({ withoutFollowUp: 'true' }, 1), /筛选/);
});

test('跟进提醒按北京时间分组，排除已完成及取消，拒绝无效日期', async () => {
  const items = ['2026-12-17', '2026-12-18', '2026-12-19', '2026-12-17', '2026-12-17'].map((dueDate,i) =>
    ({ activityId: i+1, customerId: 5, customerName: '甲', title: '回访', dueDate, status: ['PENDING','IN_PROGRESS','PLANNED','CANCELLED','COMPLETED'][i] }));
  globalThis.fetch = async path => { assert.equal(path, '/api/crm/follow-ups/reminders?scope=authorized&days=30'); return reply({items}); };
  assert.deepEqual((await directory.reminders(new Date('2026-12-17T16:01:00Z'))).map(r => r.bucket), ['OVERDUE', 'TODAY', 'UPCOMING']);
  items[0].dueDate = '2026-02-30';
  await assert.rejects(directory.reminders(), /提醒/);
});

test('Excel 预览展示候选依据，已确认行必须绑定客户，关联核对批次、行及客户', async () => {
  const row = {id: 'r1', rowNumber: 2, orderNumber: 'A', memberName: '会员', customerName: null,
    paidAmountFen: 0, status: 'UNMATCHED', message: '', matchReasons: ['姓名相似']};
  globalThis.fetch = async () => list([row]);
  assert.deepEqual((await crm.importRows(preview.id, '', 1)).items[0].matchReasons, ['姓名相似']);
  row.status = 'READY'; row.customerName = '甲';
  await assert.rejects(crm.importRows(preview.id, '', 1), /归属/);
  let linkedRow = { id:'r1', customerId:5, status:'READY' };
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/mall-imports/batch-a/rows/r1/customer');
    assert.deepEqual(JSON.parse(init.body), { customerId:'5', version:1 });
    return reply({ ...preview, ready:2, unmatched:0, version:2, linkedRow });
  };
  assert.equal((await crm.linkImportRow(preview, 'r1', '5')).ready, 2);
  linkedRow.customerId = 9;
  await assert.rejects(crm.linkImportRow(preview, 'r1', '5'), /关联/);
  linkedRow = {id:'r2',customerId:5,status:'READY'};
  await assert.rejects(crm.linkImportRow(preview, 'r1', '5'), /关联/);
});

test('旧审计接口混合返回时只展示负责人变化，跨客户记录先拒绝', async () => {
  const audit = { customerId: 5, action: 'OWNER_ASSIGNED', source: 'MOBILE', createdAt: '2026-12-18' };
  globalThis.fetch = async () => list([{ ...audit, action:'CUSTOMER_UPDATED' }, audit]);
  const changes = await directory.audits({ actionGroup:'OWNER' }, 1, '5');
  assert.equal(changes.mixed, true);
  assert.equal(changes.total, 2);
  assert.deepEqual(changes.items, [audit]);
  globalThis.fetch = async () => list([{ ...audit, customerId: 6, action:'CUSTOMER_UPDATED' }]);
  await assert.rejects(directory.audits({ actionGroup:'OWNER' }, 1, '5'), /归属/);
});

test('保留手机跟进中的下次日期及计划，年卡明细未返回时不伪造使用记录', async () => {
  const note = ['跟进方式：电话','沟通内容：复访','客户反馈：待定','下次计划：安排到访','下次日期：2026-12-20'].join('\n');
  globalThis.fetch = async () => list([{ id: 1, customerId: 5, title: '复访', kind: 'FOLLOW_UP', note }]);
  const record = (await directory.followUps('5', '', 1)).items[0];
  assert.equal(record.nextPlan, '安排到访');
  assert.equal(record.nextFollowUpDate, '2026-12-20');
  globalThis.fetch = async () => reply(null);
  assert.equal(await directory.ticket('5','T1'), null);
  globalThis.fetch = async () => reply({cardId:'T2', history:[], usedCount:0, totalCount:3, remainingCount:3});
  await assert.rejects(directory.ticket('5','T1'), /不一致/);
});

test('导入预览保留会员备注原文，区分未返回与空值，拒绝非文本备注', async () => {
  const base = { id: 'r1', rowNumber: 2, orderNumber: 'A', memberName: '商城名', customerName: null, paidAmountFen: 0, status: 'UNMATCHED', message: '', matchReasons: [] };
  let row = { ...base, memberNote: ' 林溪 ' };
  globalThis.fetch = async () => list([row]);
  assert.equal((await crm.importRows(preview.id, '', 1)).items[0].memberNote, ' 林溪 ');
  row = { ...base, memberNote: null };
  assert.equal((await crm.importRows(preview.id, '', 1)).items[0].memberNote, null);
  row = { ...base };
  assert.equal((await crm.importRows(preview.id, '', 1)).items[0].memberNote, undefined);
  row = { ...base, memberNote: 123 };
  await assert.rejects(crm.importRows(preview.id, '', 1), /会员备注/);
});

test('客户、会员与订单保留模板字段的真实零值与空值，并拒绝错误类型', async () => {
  const full = { ...customer, userName: '商城名', memberNote: '会员甲', savedAmountFen: 0, activityCount: 0, nonWinningCount: 0 };
  globalThis.fetch = async () => list([full]);
  const item = (await directory.customers({}, 1)).items[0];
  assert.equal(item.savedAmountFen, 0);
  assert.equal(item.memberNote, '会员甲');
  globalThis.fetch = async () => list([{ ...customer, activityCount: -1 }]);
  await assert.rejects(directory.customers({}, 1), /客户档案/);

  globalThis.fetch = async () => list([{ memberId: 'M1', memberName: '甲', memberExpiresOn: '2027-01-01', memberNote: '', savedAmountFen: 0 }]);
  const member = (await directory.members({}, 1)).items[0];
  assert.equal(member.memberExpiresAt, '2027-01-01');
  assert.equal(member.memberNote, '');
  globalThis.fetch = async () => list([{ memberId: 'M1', memberName: '甲' }]);
  assert.equal((await directory.members({}, 1)).items[0].memberExpiresAt, undefined);
  globalThis.fetch = async () => list([{ memberId: 'M1', memberName: '甲', memberNote: 2 }]);
  await assert.rejects(directory.members({}, 1), /商城会员/);

  const orderRow = { id: 8, customerId: 5, customerName: '甲', orderNumber: 'A', productSummary: '商品', status: 'PAID', orderedAt: '2026-12-18',
    amountFen: 0, paidAmountFen: null, userName: '商城名', memberNote: '会员甲', recipientName: '收货人', recipientPhone: '138****0000',
    recipientAddress: '地址', transactionNumber: 'T1', courierCompany: '快递', trackingNumber: 'N1', paymentStatus: '已支付' };
  globalThis.fetch = async () => list([orderRow]);
  const order = (await directory.orders({}, 1, '5')).items[0];
  assert.equal(order.paidAmountFen, null);
  assert.equal(order.memberNote, '会员甲');
  orderRow.paidAmountFen = 0;
  assert.equal((await directory.orders({}, 1, '5')).items[0].paidAmountFen, 0);
  orderRow.paidAmountFen = 0.1;
  await assert.rejects(directory.orders({}, 1, '5'), /订单/);
  orderRow.paidAmountFen = null; orderRow.recipientPhone = 138;
  await assert.rejects(directory.orders({}, 1, '5'), /订单/);
});

test('编辑客户保留不再展示的旧值并核对回执，新增客户因后端必填暂不可用而不提交虚构值', async () => {
  let calls = 0;
  globalThis.fetch = async () => { calls++; throw new Error('不应发起请求'); };
  await assert.rejects(directory.saveCustomer({ name: '新客户' }), /新增客户暂不可用/);
  assert.equal(calls, 0);

  const current = { ...customer, id: '5', remark: ' 旧档案备注 ', maskedContact: ' 138****0000 ' };
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/customers/5');
    assert.equal(init.method, 'PUT');
    const body = JSON.parse(init.body);
    assert.equal(body.name, '客户甲');
    assert.deepEqual({ remark: body.remark, maskedContact: body.maskedContact, category: body.category, business: body.business, memberTier: body.memberTier },
      { remark: ' 旧档案备注 ', maskedContact: ' 138****0000 ', category: 'COMPANY', business: '商城', memberTier: '企业客户' });
    assert.ok(!('ownerId' in body || 'businessCreditCode' in body));
    // 模拟后端去除首尾空格后落库返回
    return reply({ ...current, remark: '旧档案备注', maskedContact: '138****0000', memberExpiresAt: null });
  };
  const saved = await directory.saveCustomer({ name: ' 客户甲 ', memberExpiresAt: '' }, current);
  assert.equal(saved.name, '客户甲');

  globalThis.fetch = async () => reply({ ...current, remark: '被改写', maskedContact: '138****0000', memberExpiresAt: null });
  await assert.rejects(directory.saveCustomer({ name: '客户甲', memberExpiresAt: '' }, current), /核对/);
  globalThis.fetch = async () => reply({ ...current, remark: '旧档案备注', maskedContact: '', memberExpiresAt: null });
  await assert.rejects(directory.saveCustomer({ name: '客户甲', memberExpiresAt: '' }, current), /核对/);
});

test('客户姓名与商城用户名称分开提交和核对，不把客户姓名冒充用户名称', async () => {
  const current = { ...customer, id: '5', name: '林溪', userName: '海风小铺', memberNote: '林溪', remark: '', maskedContact: '' };
  let sent;
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/customers/5');
    assert.equal(init.method, 'PUT');
    sent = JSON.parse(init.body);
    assert.equal(sent.name, '林溪');
    assert.equal(sent.userName, '新商城名');
    assert.equal(sent.memberNote, '林溪');
    return reply({ ...current, userName: '新商城名', memberExpiresAt: null });
  };
  const saved = await directory.saveCustomer({ name: '林溪', userName: ' 新商城名 ', memberExpiresAt: '' }, current);
  assert.equal(saved.name, '林溪');
  assert.equal(saved.userName, '新商城名');
  assert.equal(sent.name, '林溪');

  // 后端若把用户名称写回客户姓名或忽略用户名称更新，必须拒绝成功。
  globalThis.fetch = async () => reply({ ...current, name: '新商城名', userName: '新商城名', memberExpiresAt: null });
  await assert.rejects(directory.saveCustomer({ name: '林溪', userName: '新商城名', memberExpiresAt: '' }, current), /核对/);
  globalThis.fetch = async () => reply({ ...current, userName: '海风小铺', memberExpiresAt: null });
  await assert.rejects(directory.saveCustomer({ name: '林溪', userName: '新商城名', memberExpiresAt: '' }, current), /核对/);

  // 接口未返回商城字段时不提交、不补造，也不因隐藏字段缺失阻止客户姓名/到期日保存。
  const legacy = { ...customer, id: '5' };
  globalThis.fetch = async (path, init) => {
    const body = JSON.parse(init.body);
    assert.ok(!('userName' in body || 'memberNote' in body));
    return reply({ ...legacy, memberExpiresAt: null });
  };
  await directory.saveCustomer({ name: '客户甲', memberExpiresAt: '' }, legacy);

  let calls = 0;
  globalThis.fetch = async () => { calls++; throw new Error('不应发起请求'); };
  await assert.rejects(directory.saveCustomer({ name: '   ' }, current), /请填写客户姓名/);
  assert.equal(calls, 0);
});

const readyImportRow = (n, patch = {}) => ({
  id: 'r' + n, rowNumber: n + 1, orderNumber: 'QA' + String(n).padStart(3, '0'), memberName: '商城名' + n,
  memberNote: '林溪', customerId: '5', customerName: '林溪', matchType: 'MEMBER_NOTE', matchReasons: ['会员备注匹配'],
  paidAmountFen: 100, status: 'READY', message: '', ...patch,
});

test('导入提交前核对整批跨页可导入行，拒绝空备注、姓名不一致和错误匹配依据', async () => {
  const batch = { ...preview, id: 'batch-p', total: 21, ready: 21, duplicate: 0, invalid: 0, unmatched: 0 };
  const all = Array.from({ length: 21 }, (_, i) => readyImportRow(i + 1));
  const pages = [];
  globalThis.fetch = async path => {
    const url = new URL(path, 'http://fixture');
    assert.equal(url.pathname, '/api/crm/mall-imports/batch-p/rows');
    assert.equal(url.searchParams.get('status'), 'READY');
    assert.equal(url.searchParams.get('size'), '20');
    const page = Number(url.searchParams.get('page'));
    pages.push(page);
    return reply({ items: page === 1 ? all.slice(0, 20) : all.slice(20), total: 21, page, size: 20 });
  };
  const audit = await crm.auditImportRows(batch);
  assert.deepEqual(pages, [1, 2]);
  assert.equal(audit.checked, 21);
  assert.deepEqual(audit.issues, []);
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/mall-imports/batch-p/commit');
    assert.deepEqual(JSON.parse(init.body), { version: 1 });
    return reply({ ...batch, status: 'COMMITTED', version: 2, imported: 21 });
  };
  assert.equal((await crm.commitImport(batch, audit)).imported, 21);

  const badBatch = { ...preview, id: 'batch-bad', total: 7, ready: 7, duplicate: 0, invalid: 0, unmatched: 0 };
  const badRows = [
    readyImportRow(1),
    readyImportRow(2, { memberNote: '' }),
    readyImportRow(3, { memberNote: ' 林溪 ' }),
    readyImportRow(4, { memberNote: '林溪', customerName: '周宁' }),
    readyImportRow(5, { matchType: 'MANUAL' }),
    readyImportRow(6, { memberNote: '   ' }),
    readyImportRow(7),
  ];
  delete badRows[6].memberNote;
  let commitCalls = 0;
  globalThis.fetch = async path => {
    if (String(path).includes('/commit')) { commitCalls++; throw new Error('异常批次不应提交'); }
    assert.equal(new URL(path, 'http://fixture').pathname, '/api/crm/mall-imports/batch-bad/rows');
    return reply({ items: badRows, total: 7, page: 1, size: 20 });
  };
  const badAudit = await crm.auditImportRows(badBatch);
  assert.equal(badAudit.checked, 7);
  assert.deepEqual(badAudit.issues.map(issue => issue.orderNumber), ['QA002', 'QA004', 'QA005', 'QA006', 'QA007']);
  const reasons = Object.fromEntries(badAudit.issues.map(issue => [issue.orderNumber, issue.reasons.join('；')]));
  assert.match(reasons.QA002, /会员备注为空/);
  assert.match(reasons.QA004, /不一致/);
  assert.match(reasons.QA005, /匹配依据不是会员备注匹配/);
  assert.match(reasons.QA006, /空白字符/);
  assert.match(reasons.QA007, /接口未返回会员备注/);
  await assert.rejects(crm.commitImport(badBatch, badAudit), /禁止导入/);
  await assert.rejects(crm.commitImport(badBatch), /禁止导入/);
  assert.equal(commitCalls, 0);
});

test('分页缺失、重复、越权或归属异常时无法确认完整批次并禁止提交', async () => {
  const batch = { ...preview, id: 'batch-q', total: 21, ready: 21, duplicate: 0, invalid: 0, unmatched: 0 };
  // 第 2 页读取失败时不得只凭第 1 页放行。
  globalThis.fetch = async path => {
    const page = Number(new URL(path, 'http://fixture').searchParams.get('page'));
    if (page === 1) return reply({ items: Array.from({ length: 20 }, (_, i) => readyImportRow(i + 1)), total: 21, page: 1, size: 20 });
    throw new Error('network');
  };
  await assert.rejects(crm.auditImportRows(batch), /无法确认完整批次/);

  // 批次统计与分页总数不一致。
  globalThis.fetch = async () => reply({ items: [readyImportRow(1)], total: 1, page: 1, size: 20 });
  await assert.rejects(crm.auditImportRows(batch), /无法确认完整批次/);

  // 跨页出现重复行编号。
  const duplicated = Array.from({ length: 21 }, (_, i) => readyImportRow(i + 1));
  duplicated[20] = readyImportRow(1, { rowNumber: 22 });
  globalThis.fetch = async path => {
    const page = Number(new URL(path, 'http://fixture').searchParams.get('page'));
    return reply({ items: page === 1 ? duplicated.slice(0, 20) : duplicated.slice(20), total: 21, page, size: 20 });
  };
  await assert.rejects(crm.auditImportRows(batch), /无法确认完整批次/);

  // 可导入行缺少明确客户归属时同样不能提交。
  globalThis.fetch = async () => reply({ items: [readyImportRow(1, { customerName: null })], total: 1, page: 1, size: 20 });
  await assert.rejects(crm.auditImportRows({ ...preview, total: 4, ready: 1 }), /无法确认完整批次/);

  // 历史已提交批次只读，不重新进入核对或提交。
  globalThis.fetch = async () => { throw new Error('只读历史不应请求行'); };
  await assert.rejects(crm.auditImportRows({ ...preview, status: 'COMMITTED', version: 2, imported: 1 }), /只读/);
});

test('用户名称返回 null、空串或全空格时与未返回一样隐藏，不用客户姓名补值', async () => {
  const variants = [
    { ...customer, userName: null },
    { ...customer, userName: '' },
    { ...customer, userName: '   ' },
    { ...customer },
  ];
  for (const row of variants) {
    globalThis.fetch = async () => list([row]);
    const item = (await directory.customers({}, 1)).items[0];
    assert.equal(item.name, row.name);
    assert.equal('userName' in item, false);
    assert.equal(item.userName, undefined);
  }
  globalThis.fetch = async () => list([{ ...customer, id: '5', name: '林溪', userName: '海风小铺' }]);
  const shown = (await directory.customers({}, 1)).items[0];
  assert.equal(shown.name, '林溪');
  assert.equal(shown.userName, '海风小铺');

  // 空用户名隐藏后编辑客户姓名时，不提交 userName，也不会把客户姓名当作用户名称。
  globalThis.fetch = async () => list([{ ...customer, id: '5', name: '客户甲', userName: null }]);
  const parsed = (await directory.customers({}, 1)).items[0];
  assert.equal('userName' in parsed, false);
  let sent = null;
  globalThis.fetch = async (path, init) => {
    assert.equal(path, '/api/crm/customers/5');
    assert.equal(init.method, 'PUT');
    sent = JSON.parse(init.body);
    return reply({ ...customer, id: '5', name: '客户乙', userName: null, memberExpiresAt: null });
  };
  const saved = await directory.saveCustomer({ name: ' 客户乙 ', memberExpiresAt: '' }, parsed);
  assert.equal(sent.name, '客户乙');
  assert.equal('userName' in sent, false);
  assert.equal(saved.name, '客户乙');
  assert.equal('userName' in saved, false);
});

test('导入预览与整批核对不一致时提示具体行并禁止提交', async () => {
  const batch = { ...preview, id: 'batch-v', total: 21, ready: 21, duplicate: 0, invalid: 0, unmatched: 0 };
  const checkedRows = Array.from({ length: 21 }, (_, i) => readyImportRow(i + 1));
  globalThis.fetch = async path => {
    const page = Number(new URL(path, 'http://fixture').searchParams.get('page'));
    return reply({ items: page === 1 ? checkedRows.slice(0, 20) : checkedRows.slice(20), total: 21, page, size: 20 });
  };
  const audit = await crm.auditImportRows(batch);
  assert.deepEqual(audit.issues, []);
  assert.equal(audit.rows.length, 21);
  assert.equal(audit.rows[0].orderNumber, 'QA001');

  // 核对快照被篡改或缺失时，提交入口同样拒绝。
  await assert.rejects(crm.commitImport(batch, { ...audit, rows: [] }), /完整批次/);
  await assert.rejects(crm.commitImport(batch, { ...audit, rows: audit.rows.slice(1) }), /完整批次/);

  // 两份数据一致时无冲突。
  assert.deepEqual(previewAuditConflicts(audit, checkedRows.slice(0, 20)), []);

  // 第 2 行 QA001：普通预览会员备注为周宁，按 READY 核对为林溪。必须指出该行不一致。
  const conflictRows = checkedRows.map(row => ({ ...row }));
  conflictRows[0].memberNote = '周宁';
  const conflicts = previewAuditConflicts(audit, conflictRows.slice(0, 20));
  assert.equal(conflicts.length, 1);
  assert.match(conflicts[0], /第 2 行（订单 QA001）/);
  assert.match(conflicts[0], /不一致/);
  assert.match(conflicts[0], /会员备注：预览「周宁」，核对「林溪」/);
  // 结构化冲突明细保留订单行标识、原表行号、订单编号与提示文本，供刷新后按原查询复核并持续展示。
  const conflictDetails = previewAuditConflictDetails(audit, conflictRows.slice(0, 20));
  assert.deepEqual(conflictDetails, [{ rowId: 'r1', rowNumber: 2, orderNumber: 'QA001', message: conflicts[0] }]);

  // 订单编号、关联客户、客户归属、匹配依据变化同样视为冲突；订单编号保留前导零按文本比较。
  const changed = checkedRows.map(row => ({ ...row }));
  changed[0] = { ...changed[0], orderNumber: 'QA0001', customerId: '6', customerName: '周宁', matchType: 'MANUAL' };
  const more = previewAuditConflicts(audit, changed.slice(0, 20));
  assert.match(more[0], /订单编号：预览「QA0001」，核对「QA001」/);
  assert.match(more[0], /关联客户：预览「周宁」，核对「林溪」/);
  assert.match(more[0], /客户归属：预览「6」，核对「5」/);
  assert.match(more[0], /匹配依据：预览「MANUAL」，核对「MEMBER_NOTE」/);
  const extra = previewAuditConflicts(audit, [{ ...readyImportRow(99, { id: 'r-extra', rowNumber: 99 }) }, { ...checkedRows[0], status: 'DUPLICATE' }]);
  assert.equal(extra.length, 2);
  assert.match(extra[0], /不在整批核对结果中/);
  assert.match(extra[1], /预览状态为「重复订单」/);

  // 已正确标记为 DUPLICATE 的跳过行（即使订单编号与可导入行相同）不影响正常订单提交。
  const skipBatch = { ...preview, id: 'batch-skip', total: 2, ready: 1, duplicate: 1, invalid: 0, unmatched: 0 };
  const dupSkip = { ...readyImportRow(1, { id: 'r-dup', rowNumber: 3, status: 'DUPLICATE', customerId: '', customerName: null, matchType: 'NONE' }) };
  globalThis.fetch = async path => {
    const url = new URL(path, 'http://fixture');
    assert.equal(url.searchParams.get('status'), 'READY');
    return reply({ items: [readyImportRow(1)], total: 1, page: 1, size: 20 });
  };
  const skipAudit = await crm.auditImportRows(skipBatch);
  assert.deepEqual(skipAudit.issues, []);
  assert.deepEqual(previewAuditConflicts(skipAudit, [readyImportRow(1), dupSkip]), []);
  let commits = 0;
  globalThis.fetch = async path => {
    commits++;
    assert.equal(path, '/api/crm/mall-imports/batch-skip/commit');
    return reply({ ...skipBatch, status: 'COMMITTED', version: 2, imported: 1 });
  };
  assert.equal((await crm.commitImport(skipBatch, skipAudit)).imported, 1);
  assert.equal(commits, 1);
});

test('整批核对按订单编号与原表行号检查跨页重复，拒绝不同内部编号的重复订单', async () => {
  const batch = { ...preview, id: 'batch-d', total: 21, ready: 21, duplicate: 0, invalid: 0, unmatched: 0 };
  const pageFor = rows => async path => {
    const url = new URL(path, 'http://fixture');
    assert.equal(url.searchParams.get('status'), 'READY');
    const page = Number(url.searchParams.get('page'));
    return reply({ items: page === 1 ? rows.slice(0, 20) : rows.slice(20), total: 21, page, size: 20 });
  };
  // 不同内部行 ID，但分页两端订单编号同为 QA001：指出两处行号。
  const sameOrder = Array.from({ length: 21 }, (_, i) => readyImportRow(i + 1));
  sameOrder[20] = readyImportRow(21, { id: 'r-other', orderNumber: 'QA001' });
  globalThis.fetch = pageFor(sameOrder);
  await assert.rejects(crm.auditImportRows(batch), error => {
    assert.match(error.message, /无法确认完整批次/);
    assert.match(error.message, /订单编号 QA001 重复出现在第 2 行与第 22 行/);
    return true;
  });
  // 不同内部编号和订单编号，但第 21 条与第 1 条都指向原表第 2 行。
  const sameRowNumber = Array.from({ length: 21 }, (_, i) => readyImportRow(i + 1));
  sameRowNumber[20] = readyImportRow(21, { id: 'r-other', rowNumber: 2, orderNumber: 'QA021' });
  globalThis.fetch = pageFor(sameRowNumber);
  await assert.rejects(crm.auditImportRows(batch), error => {
    assert.match(error.message, /无法确认完整批次/);
    assert.match(error.message, /订单 QA001 与订单 QA021 均指向原表第 2 行/);
    return true;
  });
  // 前导零按文本保留：001 与 01 是不同的订单编号，不误判为重复。
  const leadingZeros = [
    readyImportRow(1, { id: 'r-a', rowNumber: 2, orderNumber: '001' }),
    readyImportRow(2, { id: 'r-b', rowNumber: 3, orderNumber: '01' }),
  ];
  globalThis.fetch = async () => reply({ items: leadingZeros, total: 2, page: 1, size: 20 });
  const zeroAudit = await crm.auditImportRows({ ...preview, id: 'batch-z', total: 2, ready: 2, duplicate: 0, invalid: 0, unmatched: 0 });
  assert.deepEqual(zeroAudit.rows.map(row => row.orderNumber), ['001', '01']);
  // 同页不同内部编号但订单编号相同同样拦截。
  const samePage = [readyImportRow(1), readyImportRow(2, { id: 'r-next', orderNumber: 'QA001', rowNumber: 3 })];
  globalThis.fetch = async () => reply({ items: samePage, total: 2, page: 1, size: 20 });
  await assert.rejects(crm.auditImportRows({ ...preview, id: 'batch-s', total: 2, ready: 2, duplicate: 0, invalid: 0, unmatched: 0 }), /订单编号 QA001 重复出现在第 2 行与第 3 行/);
});
