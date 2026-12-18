import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { build } from 'esbuild';
import { resolve } from 'node:path';

await build({ stdin: { contents: "export * from './src/api/crm'; export * from './src/api/directory'; export { setTokens } from './src/api/http';", resolveDir: process.cwd() },
  bundle: true, platform: 'node', format: 'esm', outfile: resolve('dist/tests/crm-bundle.mjs'),
  define: { 'import.meta.env': '{"DEV":false,"VITE_API_BASE":"/api"}' } });
const { crm, directory, setTokens } = await import('../dist/tests/crm-bundle.mjs');
const memory = new Map();
globalThis.localStorage = { getItem: key => memory.get(key) ?? null, setItem(key, value) { memory.set(key, value); }, removeItem(key) { memory.delete(key); } };
globalThis.window = new EventTarget();
beforeEach(() => { memory.clear(); globalThis.fetch = async () => { throw new Error('测试不能联网'); }; });

const reply = (data, status = 200) => new Response(JSON.stringify({ data, code: status === 200 ? 0 : status, message: status === 409 ? '状态已变化' : 'ok' }), { status });
const preview = { id: 'batch-a', fileName: '模板.xlsx', status: 'PREVIEW', version: 1, total: 4, ready: 1, duplicate: 1, invalid: 1, unmatched: 1, imported: 0 };

test('财务保留金额分和真实零值，缺失或错月份不当作零营收', async () => {
  const report = { month: '2026-12', totalAmountFen: 0, orderCount: 0, byBusinessFen: {} };
  let result = report;
  globalThis.fetch = async path => { assert.equal(path, '/api/crm/revenue/summary?month=2026-12'); return reply(result); };
  assert.deepEqual(await crm.revenue('2026-12'), report);
  result = { ...report, totalAmountFen: null };
  await assert.rejects(crm.revenue('2026-12'), /营收/);
  result = { ...report, month: '2026-11' };
  await assert.rejects(crm.revenue('2026-12'), /营收/);
});

test('业务接口尚未部署或拒绝访问，页面客户端保留真实失败', async () => {
  globalThis.fetch = async () => reply(null, 404);
  await assert.rejects(directory.benefits('5'), /接口尚未部署/);
  globalThis.fetch = async () => reply(null, 403);
  await assert.rejects(crm.revenue('2026-12'), error => error.httpStatus === 403 && /无权访问/.test(error.message));
});

test('Excel 按 multipart 上传且保留鉴权，提交只认同一批次的服务端回执', async () => {
  setTokens('test-token');
  const file = new File(['fixture'], '模板.xlsx');
  let result = preview;
  globalThis.fetch = async (path, options) => {
    assert.equal(options.headers.Authorization, 'Bearer test-token');
    if (path === '/api/crm/mall-imports') {
      assert.equal(options.headers['Content-Type'], undefined);
      assert.equal(options.body.get('file').name, '模板.xlsx');
    } else {
      assert.equal(path, '/api/crm/mall-imports/batch-a/commit');
      assert.deepEqual(JSON.parse(options.body), { version: 1 });
    }
    return reply(result);
  };
  assert.deepEqual(await crm.previewImport(file), preview);
  await assert.rejects(crm.previewImport(new File(['fixture'], '模板.xls')), /xlsx/);
  await assert.rejects(crm.commitImport(preview), /导入/);
  result = { ...preview, status: 'COMMITTED', version: 2, imported: 1 };
  assert.equal((await crm.commitImport(preview)).imported, 1);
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
